use axum::{extract::State, Json};

use crate::config::ServerConfig;
use crate::protocol::HealthResponse;

/// `GET /health` is plaintext and carries no user content.
pub async fn health(State(config): State<ServerConfig>) -> Json<HealthResponse> {
    Json(HealthResponse::ok(config.trash_retention_days))
}
