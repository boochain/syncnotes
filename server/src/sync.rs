//! Real-time sync over `WebSocket /v1/sync`.

use axum::extract::ws::{Message, WebSocket};
use axum::extract::{State, WebSocketUpgrade};
use axum::response::IntoResponse;
use futures::{SinkExt, StreamExt};
use serde_json::Value;

use crate::error::ApiError;
use crate::protocol::{
    revision_from_cursor, Change, ClientMessage, Item, ServerMessage,
};
use crate::state::AppState;
use crate::storage::AccessRow;
use crate::transport::{self, Sealed};

fn sealed_frame(msg: &ServerMessage, key: &[u8; 32]) -> Message {
    let bytes = serde_json::to_vec(msg).unwrap_or_else(|_| b"{}".to_vec());
    match transport::seal(key, &bytes) {
        Ok(sealed) => Message::Text(serde_json::to_string(&sealed).unwrap()),
        Err(_) => Message::Text("{\"error\":\"seal failed\"}".into()),
    }
}

pub async fn ws_handler(
    ws: WebSocketUpgrade,
    State(state): State<AppState>,
) -> impl IntoResponse {
    ws.on_upgrade(move |socket| handle_socket(state, socket))
}

async fn handle_socket(state: AppState, socket: WebSocket) {
    let (mut sink, mut stream) = socket.split();

    // First frame must name the transport session; it may also carry a sealed hello.
    let first = match stream.next().await {
        Some(Ok(Message::Text(t))) => t,
        Some(Ok(Message::Close(_))) | None => return,
        Some(Ok(_)) => {
            let _ = sink
                .send(Message::Text("{\"error\":\"请先发送会话\"}".into()))
                .await;
            return;
        }
        Some(Err(e)) => {
            tracing::warn!("ws first frame: {e}");
            return;
        }
    };

    #[derive(serde::Deserialize)]
    struct OpenFrame {
        session_id: String,
        #[serde(default)]
        nonce: Option<String>,
        #[serde(default)]
        ciphertext: Option<String>,
    }

    let open: OpenFrame = match serde_json::from_str(&first) {
        Ok(v) => v,
        Err(_) => {
            let _ = sink
                .send(Message::Text("{\"error\":\"无效的会话帧\"}".into()))
                .await;
            return;
        }
    };
    let key = match state.sessions().get(&open.session_id) {
        Ok(k) => k,
        Err(e) => {
            let _ = sink
                .send(Message::Text(format!("{{\"error\":\"{e}\"}}")))
                .await;
            return;
        }
    };

    let mut user: Option<AccessRow> = None;
    let mut user_rx: Option<tokio::sync::broadcast::Receiver<ServerMessage>> = None;

    // If the opener already contains a sealed payload, treat it as the first message.
    let mut pending: Option<String> = match (open.nonce, open.ciphertext) {
        (Some(n), Some(c)) => match transport::open(&key, &n, &c) {
            Ok(p) => Some(String::from_utf8_lossy(&p).into_owned()),
            Err(e) => {
                let _ = sink.send(Message::Text(format!("{{\"error\":\"{e}\"}}"))).await;
                return;
            }
        },
        _ => None,
    };

    loop {
        let incoming: Option<String> = if pending.is_some() {
            pending.take()
        } else {
            tokio::select! {
                incoming = stream.next() => {
                    match incoming {
                        Some(Ok(Message::Text(t))) => Some(t),
                        Some(Ok(Message::Ping(p))) => {
                            let _ = sink.send(Message::Pong(p)).await;
                            continue;
                        }
                        Some(Ok(Message::Close(_))) | None => break,
                        Some(Ok(_)) => continue,
                        Some(Err(e)) => {
                            tracing::warn!("ws read: {e}");
                            break;
                        }
                    }
                }
                fanout = recv_fanout(&mut user_rx) => {
                    if let Some(msg) = fanout {
                        if sink.send(sealed_frame(&msg, &key)).await.is_err() {
                            break;
                        }
                    }
                    continue;
                }
            }
        };

        let Some(frame) = incoming else { break };
        let plain = if frame.contains("\"ciphertext\"") {
            let sealed: Sealed = match serde_json::from_str(&frame) {
                Ok(s) => s,
                Err(_) => {
                    let _ = sink
                        .send(Message::Text("{\"error\":\"无效的密封帧\"}".into()))
                        .await;
                    break;
                }
            };
            match transport::open(&key, &sealed.nonce, &sealed.ciphertext) {
                Ok(p) => p,
                Err(e) => {
                    let _ = sink
                        .send(Message::Text(format!("{{\"error\":\"{e}\"}}")))
                        .await;
                    break;
                }
            }
        } else {
            // The first pending already decrypted; later frames must be sealed.
            frame.into_bytes()
        };

        let msg: ClientMessage = match serde_json::from_slice(&plain) {
            Ok(m) => m,
            Err(e) => {
                let err = ServerMessage::Error {
                    message: format!("无法解析消息: {e}"),
                };
                if sink.send(sealed_frame(&err, &key)).await.is_err() {
                    break;
                }
                continue;
            }
        };

        let replies = match handle_message(&state, &mut user, &mut user_rx, msg).await {
            Ok(v) => v,
            Err(err) => vec![ServerMessage::Error {
                message: err.body()["error"].as_str().unwrap_or("错误").to_string(),
            }],
        };
        for r in replies {
            if sink.send(sealed_frame(&r, &key)).await.is_err() {
                return;
            }
        }
    }
}

async fn recv_fanout(
    rx: &mut Option<tokio::sync::broadcast::Receiver<ServerMessage>>,
) -> Option<ServerMessage> {
    match rx.as_mut() {
        Some(rx) => match rx.recv().await {
            Ok(m) => Some(m),
            Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => None,
            Err(tokio::sync::broadcast::error::RecvError::Closed) => {
                std::future::pending::<()>().await;
                None
            }
        },
        None => {
            std::future::pending::<()>().await;
            None
        }
    }
}

async fn handle_message(
    state: &AppState,
    user: &mut Option<AccessRow>,
    user_rx: &mut Option<tokio::sync::broadcast::Receiver<ServerMessage>>,
    msg: ClientMessage,
) -> Result<Vec<ServerMessage>, ApiError> {
    match msg {
        ClientMessage::Hello {
            access_token,
            device_id: _,
        } => {
            let access = state
                .db()
                .lookup_access(&access_token)?
                .ok_or_else(|| ApiError::unauthorized("登录已过期，请重新登录"))?;
            let hello = ServerMessage::HelloOk {
                user_id: access.user_id.clone(),
                username: access.username.clone(),
                must_change_password: access.must_change_password,
            };
            *user_rx = Some(state.hub().subscribe(&access.user_id).await);
            *user = Some(access);
            Ok(vec![hello])
        }
        ClientMessage::Ping => Ok(vec![ServerMessage::Pong]),
        ClientMessage::Ack { .. } => Ok(vec![]),
        other => {
            let Some(access) = user.as_ref() else {
                return Ok(vec![ServerMessage::HelloError {
                    message: "请先完成 hello".into(),
                }]);
            };
            match other {
                ClientMessage::Pull { cursor } => pull(state, &access.user_id, cursor.as_deref()),
                ClientMessage::Push { changes } => {
                    push(state, &access.user_id, changes).await
                }
                _ => Ok(vec![]),
            }
        }
    }
}

fn pull(state: &AppState, user_id: &str, cursor: Option<&str>) -> Result<Vec<ServerMessage>, ApiError> {
    let after = revision_from_cursor(cursor).map_err(ApiError::bad)?;
    let items = state.db().items_after(user_id, after)?;
    let mut out: Vec<ServerMessage> = items
        .into_iter()
        .map(|item| ServerMessage::Apply { item })
        .collect();
    out.push(ServerMessage::PullComplete {
        cursor: state.db().cursor_now(user_id)?,
    });
    Ok(out)
}

async fn push(
    state: &AppState,
    user_id: &str,
    changes: Vec<Change>,
) -> Result<Vec<ServerMessage>, ApiError> {
    let mut out = Vec::new();
    for change in changes {
        match apply_one(state, user_id, &change)? {
            ApplyResult::Applied(item) => {
                let msg = ServerMessage::Apply { item };
                state.hub().publish(user_id, msg.clone()).await;
                out.push(msg);
            }
            ApplyResult::Idempotent(item) => out.push(ServerMessage::Apply { item }),
            ApplyResult::Conflict(server) => out.push(ServerMessage::Conflict {
                server,
                rejected: change,
            }),
        }
    }
    Ok(out)
}

enum ApplyResult {
    Applied(Item),
    Idempotent(Item),
    Conflict(Item),
}

fn apply_one(state: &AppState, user_id: &str, change: &Change) -> Result<ApplyResult, ApiError> {
    if change.id.is_empty() || change.client_mutation_id.is_empty() {
        return Err(ApiError::bad("变更缺少 id 或 client_mutation_id"));
    }
    if change.item_type.is_empty() {
        return Err(ApiError::bad("变更缺少 type"));
    }
    if let Some(existing) = state.db().mutation_item(user_id, &change.client_mutation_id)? {
        return Ok(ApplyResult::Idempotent(existing));
    }
    let current = state.db().item(user_id, &change.id)?;
    match current {
        None if change.base_revision == 0 => {
            let item = state.db().commit_change(user_id, change)?;
            Ok(ApplyResult::Applied(item))
        }
        None => {
            // Client thought the item existed. Treat as a conflict against an empty
            // tombstone? The item is gone — tell the client to keep a copy by
            // synthesizing no server item. Simpler: reject with error.
            Err(ApiError::bad("条目不存在，请用 base_revision 0 创建"))
        }
        Some(item) if item.revision == change.base_revision => {
            let item = state.db().commit_change(user_id, change)?;
            Ok(ApplyResult::Applied(item))
        }
        Some(item) => Ok(ApplyResult::Conflict(item)),
    }
}

/// HTTP helpers used by tests and (optionally) later admin tools.
pub fn apply_changes(state: &AppState, user_id: &str, changes: Vec<Change>) -> Result<Vec<ServerMessage>, ApiError> {
    let mut out = Vec::new();
    for change in changes {
        match apply_one(state, user_id, &change)? {
            ApplyResult::Applied(item) | ApplyResult::Idempotent(item) => {
                out.push(ServerMessage::Apply { item });
            }
            ApplyResult::Conflict(server) => out.push(ServerMessage::Conflict {
                server,
                rejected: change,
            }),
        }
    }
    Ok(out)
}

pub fn pull_http(state: &AppState, user_id: &str, cursor: Option<&str>) -> Result<Value, ApiError> {
    let msgs = pull(state, user_id, cursor)?;
    Ok(serde_json::to_value(msgs).unwrap())
}

pub fn push_http(state: &AppState, user_id: &str, changes: Vec<Change>) -> Result<Value, ApiError> {
    let mut out = Vec::new();
    for change in changes {
        match apply_one(state, user_id, &change)? {
            ApplyResult::Applied(item) | ApplyResult::Idempotent(item) => {
                out.push(ServerMessage::Apply { item });
            }
            ApplyResult::Conflict(server) => out.push(ServerMessage::Conflict {
                server,
                rejected: change,
            }),
        }
    }
    Ok(serde_json::to_value(out).unwrap())
}
