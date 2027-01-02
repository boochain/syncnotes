//! Public HTTP surface: `/health`, `/v1/open`, `/v1/call`.
//! Auth and sync paths live *inside* the sealed `/v1/call` envelope.

use axum::extract::ConnectInfo;
use axum::extract::State;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde_json::{json, Value};
use std::net::SocketAddr;

use crate::auth;
use crate::backup;
use crate::error::ApiError;
use crate::protocol::{Change, ServerMessage};
use crate::state::AppState;
use crate::sync;
use crate::transport::{self, CallEnvelope, CallResult, InnerRequest, InnerResponse, OpenRequest};

pub async fn open(
    State(state): State<AppState>,
    Json(req): Json<OpenRequest>,
) -> Response {
    match transport::open_session(state.identity(), state.sessions(), &req) {
        Ok(resp) => Json(resp).into_response(),
        Err(e) => (StatusCode::BAD_REQUEST, Json(json!({ "error": e.to_string() }))).into_response(),
    }
}

pub async fn call(
    State(state): State<AppState>,
    peer: Option<ConnectInfo<SocketAddr>>,
    Json(env): Json<CallEnvelope>,
) -> Response {
    let key = match state.sessions().get(&env.session_id) {
        Ok(k) => k,
        Err(e) => {
            return (StatusCode::UNAUTHORIZED, Json(json!({ "error": e.to_string() }))).into_response();
        }
    };
    let plain = match transport::open(&key, &env.nonce, &env.ciphertext) {
        Ok(p) => p,
        Err(e) => {
            return (StatusCode::BAD_REQUEST, Json(json!({ "error": e.to_string() }))).into_response();
        }
    };
    let req: InnerRequest = match serde_json::from_slice(&plain) {
        Ok(r) => r,
        Err(e) => {
            return (StatusCode::BAD_REQUEST, Json(json!({ "error": format!("无效的请求: {e}") }))).into_response();
        }
    };
    let ip = peer
        .map(|ConnectInfo(a)| a.ip().to_string())
        .unwrap_or_else(|| "unknown".into());
    let state_bg = state.clone();
    let (status, body, fanout) = match tokio::task::spawn_blocking(move || {
        let mut fanout: Vec<(String, ServerMessage)> = Vec::new();
        let (status, body) = dispatch(&state_bg, &req, &ip, &mut fanout);
        (status, body, fanout)
    })
    .await
    {
        Ok(res) => res,
        Err(e) => {
            return (
                StatusCode::INTERNAL_SERVER_ERROR,
                Json(json!({ "error": format!("内部错误: {e}") })),
            )
                .into_response();
        }
    };
    // Changes pushed over HTTP must reach this user's other open WebSockets,
    // exactly like a push over `/v1/sync` does.
    for (user_id, msg) in fanout {
        state.hub().publish(&user_id, msg).await;
    }
    let inner = InnerResponse {
        status: status.as_u16(),
        body,
    };
    let bytes = serde_json::to_vec(&inner).unwrap_or_else(|_| b"{}".to_vec());
    match transport::seal(&key, &bytes) {
        Ok(sealed) => Json(CallResult {
            nonce: sealed.nonce,
            ciphertext: sealed.ciphertext,
        })
        .into_response(),
        Err(e) => (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({ "error": e.to_string() })))
            .into_response(),
    }
}

fn dispatch(
    state: &AppState,
    req: &InnerRequest,
    ip: &str,
    fanout: &mut Vec<(String, ServerMessage)>,
) -> (StatusCode, Value) {
    let method = req.method.to_uppercase();
    let path = req.path.trim_end_matches('/').to_string();
    let result = match (method.as_str(), path.as_str()) {
        ("POST", "/v1/auth/register") => parse_then(&req.body, |b| auth::register(state, b, ip)),
        ("POST", "/v1/auth/login") => parse_then(&req.body, |b| auth::login(state, b, ip)),
        ("POST", "/v1/auth/refresh") => parse_then(&req.body, |b| auth::refresh(state, b)),
        ("POST", "/v1/auth/logout") => parse_then(&req.body, |b| {
            auth::logout(state, b, req.authorization.as_deref())
        }),
        ("POST", "/v1/auth/change-password") => parse_then(&req.body, |b| {
            auth::change_password(state, b, req.authorization.as_deref())
        }),
        ("POST", "/v1/auth/recover") => parse_then(&req.body, |b| auth::recover(state, b, ip)),
        ("POST", "/v1/auth/recovery-code") => parse_then(&req.body, |b| {
            auth::new_recovery_code(state, b, req.authorization.as_deref())
        }),
        ("POST", "/v1/sync/pull") => authenticated_pull(state, req),
        ("POST", "/v1/sync/push") => authenticated_push(state, req, fanout),
        ("GET", "/v1/backup") | ("POST", "/v1/backup") => backup::download(state, req.authorization.as_deref()),
        ("POST", "/v1/backup/restore") => backup::restore_http(state, req.authorization.as_deref(), req.body.clone()),
        ("POST", "/v1/backup/import-v08") => {
            crate::import_v08::import_http(state, req.authorization.as_deref(), req.body.clone())
        }
        _ => Err(ApiError::bad(format!("未知的接口 {method} {path}"))),
    };
    match result {
        Ok(body) => (StatusCode::OK, body),
        Err(e) => (e.status(), e.body()),
    }
}

fn parse_then<T, F>(body: &Value, f: F) -> Result<Value, ApiError>
where
    T: serde::de::DeserializeOwned,
    F: FnOnce(T) -> Result<Value, ApiError>,
{
    let parsed: T = serde_json::from_value(body.clone())
        .map_err(|e| ApiError::bad(format!("请求格式不正确: {e}")))?;
    f(parsed)
}

fn authenticated_pull(state: &AppState, req: &InnerRequest) -> Result<Value, ApiError> {
    let access = auth::require_user(state, req.authorization.as_deref())?;
    #[derive(serde::Deserialize)]
    struct Body {
        #[serde(default)]
        cursor: Option<String>,
    }
    let body: Body = serde_json::from_value(req.body.clone()).unwrap_or(Body { cursor: None });
    sync::pull_http(state, &access.user_id, body.cursor.as_deref())
}

fn authenticated_push(
    state: &AppState,
    req: &InnerRequest,
    fanout: &mut Vec<(String, ServerMessage)>,
) -> Result<Value, ApiError> {
    let access = auth::require_user(state, req.authorization.as_deref())?;
    #[derive(serde::Deserialize)]
    struct Body {
        changes: Vec<Change>,
    }
    let body: Body = serde_json::from_value(req.body.clone())
        .map_err(|e| ApiError::bad(format!("请求格式不正确: {e}")))?;
    let (value, applied) = sync::push_http(state, &access.user_id, body.changes)?;
    fanout.extend(applied.into_iter().map(|msg| (access.user_id.clone(), msg)));
    Ok(value)
}
