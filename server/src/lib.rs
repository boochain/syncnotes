//! SyncNotes v0.9 server library.
//!
//! This is a new implementation of the syncnotes-9 protocol. It is not
//! compatible with the v0.8 protocol, wire format, or database.

pub mod admin;
pub mod auth;
pub mod backup;
pub mod blobs;
pub mod config;
pub mod error;
pub mod health;
pub mod http;
pub mod protocol;
pub mod rate_limit;
pub mod state;
pub mod storage;
pub mod sync;
pub mod transport;

use axum::{routing::{get, post}, Router};
use tower_http::cors::CorsLayer;

use crate::state::AppState;

/// Build the HTTP/WebSocket router.
pub fn build_router(state: AppState) -> Router {
    Router::new()
        .route("/health", get(health::health))
        .route("/v1/open", post(http::open))
        .route("/v1/call", post(http::call))
        .route("/v1/sync", get(sync::ws_handler))
        .layer(CorsLayer::permissive())
        .with_state(state)
}

/// Convenience for tests: open a state in `data_dir` and build the router.
pub fn build_test_app(data_dir: &std::path::Path) -> Result<(Router, AppState), String> {
    let config = config::ServerConfig {
        data_dir: Some(data_dir.to_path_buf()),
        ..config::ServerConfig::default()
    };
    let state = AppState::open(config)?;
    let router = build_router(state.clone());
    Ok((router, state))
}
