use axum::{extract::State, Json};

use crate::protocol::HealthResponse;
use crate::state::AppState;

/// `GET /health` is plaintext and carries no user content.
pub async fn health(State(state): State<AppState>) -> Json<HealthResponse> {
    Json(HealthResponse::ok(
        state.config().trash_retention_days,
        state.identity().info(),
    ))
}
