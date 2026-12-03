//! SyncNotes v0.9 server library.
//!
//! This is a new implementation of the syncnotes-9 protocol. It is not
//! compatible with the v0.8 protocol, wire format, or database.

pub mod auth;
pub mod backup;
pub mod blobs;
pub mod config;
pub mod health;
pub mod protocol;
pub mod storage;
pub mod sync;

use axum::{routing::get, Router};
use tower_http::cors::CorsLayer;

use crate::config::ServerConfig;

/// Build the HTTP/WebSocket router. Only `/health` is implemented in M0.
pub fn build_router(config: ServerConfig) -> Router {
    Router::new()
        .route("/health", get(health::health))
        .layer(CorsLayer::permissive())
        .with_state(config)
}
