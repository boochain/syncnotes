//! Real-time sync over `WebSocket /v1/sync`.

use std::time::Duration;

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
use crate::storage::ApplyOutcome;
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

    let mut access_token: Option<String> = None;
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

    // Periodic server-side WebSocket ping keeps connections alive through
    // reverse proxies (e.g. Nginx 60s proxy_read_timeout) and mobile NATs.
    let mut keepalive = tokio::time::interval(Duration::from_secs(30));
    keepalive.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    keepalive.tick().await;

    loop {
        // `(frame, already_opened)`: only the opener's payload was unsealed above.
        let incoming: Option<(String, bool)> = if let Some(p) = pending.take() {
            Some((p, true))
        } else {
            tokio::select! {
                incoming = stream.next() => {
                    match incoming {
                        Some(Ok(Message::Text(t))) => Some((t, false)),
                        Some(Ok(Message::Ping(p))) => {
                            if sink.send(Message::Pong(p)).await.is_err() {
                                break;
                            }
                            continue;
                        }
                        Some(Ok(Message::Pong(_))) => continue,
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
                        let valid = access_token
                            .as_deref()
                            .and_then(|t| state.db().lookup_access(t).ok().flatten())
                            .is_some();
                        if !valid {
                            let err = ServerMessage::HelloError {
                                message: "登录已过期，请重新登录".into(),
                            };
                            let _ = sink.send(sealed_frame(&err, &key)).await;
                            break;
                        }
                        if sink.send(sealed_frame(&msg, &key)).await.is_err() {
                            break;
                        }
                    }
                    continue;
                }
                _ = keepalive.tick() => {
                    if sink.send(Message::Ping(Vec::new())).await.is_err() {
                        break;
                    }
                    continue;
                }
            }
        };

        let Some((frame, already_opened)) = incoming else { break };
        let plain = if already_opened {
            frame.into_bytes()
        } else {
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

        let (replies, close_after) =
            match handle_message(&state, &mut access_token, &mut user_rx, msg).await {
                Ok(v) => v,
                Err(err) => (
                    vec![ServerMessage::Error {
                        message: err.body()["error"].as_str().unwrap_or("错误").to_string(),
                    }],
                    false,
                ),
            };
        for r in replies {
            if sink.send(sealed_frame(&r, &key)).await.is_err() {
                return;
            }
        }
        if close_after {
            break;
        }
    }
}

async fn recv_fanout(
    rx: &mut Option<tokio::sync::broadcast::Receiver<ServerMessage>>,
) -> Option<ServerMessage> {
    match rx.as_mut() {
        Some(rx) => match rx.recv().await {
            Ok(m) => Some(m),
            // Fan-out overflowed (a large batch elsewhere). Some items were
            // skipped, so ask the client to pull from its own cursor.
            Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => {
                Some(ServerMessage::Resync { cursor: None })
            }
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
    access_token: &mut Option<String>,
    user_rx: &mut Option<tokio::sync::broadcast::Receiver<ServerMessage>>,
    msg: ClientMessage,
) -> Result<(Vec<ServerMessage>, bool), ApiError> {
    match msg {
        ClientMessage::Hello {
            access_token: token,
            device_id: _,
        } => {
            let access = state
                .db()
                .lookup_access(&token)?
                .ok_or_else(|| ApiError::unauthorized("登录已过期，请重新登录"))?;
            let hello = ServerMessage::HelloOk {
                user_id: access.user_id.clone(),
                username: access.username.clone(),
                must_change_password: access.must_change_password,
            };
            *user_rx = Some(state.hub().subscribe(&access.user_id).await);
            *access_token = Some(token);
            Ok((vec![hello], false))
        }
        ClientMessage::Ping => Ok((vec![ServerMessage::Pong], false)),
        ClientMessage::Ack { .. } => Ok((vec![], false)),
        other => {
            let Some(tok) = access_token.as_deref() else {
                return Ok((
                    vec![ServerMessage::HelloError {
                        message: "请先完成 hello".into(),
                    }],
                    false,
                ));
            };
            let Some(access) = state.db().lookup_access(tok)? else {
                *access_token = None;
                *user_rx = None;
                return Ok((
                    vec![ServerMessage::HelloError {
                        message: "登录已过期，请重新登录".into(),
                    }],
                    true,
                ));
            };
            match other {
                ClientMessage::Pull { cursor } => {
                    Ok((pull(state, &access.user_id, cursor.as_deref())?, false))
                }
                ClientMessage::Push { changes } => {
                    Ok((push(state, &access.user_id, changes).await?, false))
                }
                _ => Ok((vec![], false)),
            }
        }
    }
}

fn pull(state: &AppState, user_id: &str, cursor: Option<&str>) -> Result<Vec<ServerMessage>, ApiError> {
    let after = revision_from_cursor(cursor).map_err(ApiError::bad)?;
    let (items, next_cursor) = state.db().items_after_with_cursor(user_id, after)?;
    let mut out: Vec<ServerMessage> = items
        .into_iter()
        .map(|item| ServerMessage::Apply { item })
        .collect();
    out.push(ServerMessage::PullComplete {
        cursor: next_cursor,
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
    match state.db().apply_change(user_id, change)? {
        ApplyOutcome::Applied(item) => Ok(ApplyResult::Applied(item)),
        ApplyOutcome::Idempotent(item) => Ok(ApplyResult::Idempotent(item)),
        ApplyOutcome::Conflict(item) => Ok(ApplyResult::Conflict(item)),
        ApplyOutcome::Missing => {
            // The item is gone from the server (a restore or import replaced
            // the account) while this device still had an edit queued.
            // Rejecting it failed the whole batch on every retry and wedged
            // the device's sync; keep the edit by re-creating the item.
            let mut again = change.clone();
            again.base_revision = 0;
            match state.db().apply_change(user_id, &again)? {
                ApplyOutcome::Applied(item) => Ok(ApplyResult::Applied(item)),
                ApplyOutcome::Idempotent(item) => Ok(ApplyResult::Idempotent(item)),
                ApplyOutcome::Conflict(item) => Ok(ApplyResult::Conflict(item)),
                ApplyOutcome::Missing => Err(ApiError::bad("条目不存在，请用 base_revision 0 创建")),
            }
        }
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

/// Apply an HTTP push. Returns the reply and the freshly applied items that
/// still need to be fanned out to the user's other WebSockets.
pub fn push_http(
    state: &AppState,
    user_id: &str,
    changes: Vec<Change>,
) -> Result<(Value, Vec<ServerMessage>), ApiError> {
    let mut out = Vec::new();
    let mut fanout = Vec::new();
    for change in changes {
        match apply_one(state, user_id, &change)? {
            ApplyResult::Applied(item) => {
                let msg = ServerMessage::Apply { item };
                fanout.push(msg.clone());
                out.push(msg);
            }
            ApplyResult::Idempotent(item) => out.push(ServerMessage::Apply { item }),
            ApplyResult::Conflict(server) => out.push(ServerMessage::Conflict {
                server,
                rejected: change,
            }),
        }
    }
    Ok((serde_json::to_value(out).unwrap(), fanout))
}
