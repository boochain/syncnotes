use axum::http::StatusCode;
use serde_json::{json, Value};

/// An error that can be returned inside a sealed `/v1/call` response.
#[derive(Debug, thiserror::Error)]
pub enum ApiError {
    #[error("{1}")]
    Status(StatusCode, String),
}

impl ApiError {
    pub fn bad(msg: impl Into<String>) -> Self {
        Self::Status(StatusCode::BAD_REQUEST, msg.into())
    }
    pub fn unauthorized(msg: impl Into<String>) -> Self {
        Self::Status(StatusCode::UNAUTHORIZED, msg.into())
    }
    pub fn forbidden(msg: impl Into<String>) -> Self {
        Self::Status(StatusCode::FORBIDDEN, msg.into())
    }
    pub fn conflict(msg: impl Into<String>) -> Self {
        Self::Status(StatusCode::CONFLICT, msg.into())
    }
    pub fn too_many(msg: impl Into<String>) -> Self {
        Self::Status(StatusCode::TOO_MANY_REQUESTS, msg.into())
    }
    pub fn internal(msg: impl Into<String>) -> Self {
        Self::Status(StatusCode::INTERNAL_SERVER_ERROR, msg.into())
    }

    pub fn status(&self) -> StatusCode {
        match self {
            Self::Status(code, _) => *code,
        }
    }

    pub fn body(&self) -> Value {
        match self {
            Self::Status(_, msg) => json!({ "error": msg }),
        }
    }
}

impl From<rusqlite::Error> for ApiError {
    fn from(e: rusqlite::Error) -> Self {
        tracing::error!("database error: {e}");
        Self::internal("内部错误")
    }
}
