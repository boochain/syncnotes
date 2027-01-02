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
pub mod import_v08;
pub mod mdns;
pub mod migrate_v08;
pub mod protocol;
pub mod rate_limit;
pub mod state;
pub mod storage;
pub mod sync;
pub mod transport;
pub mod updates;

use axum::extract::DefaultBodyLimit;
use axum::http::header::HeaderName;
use axum::{routing::{get, post, put}, Router};
use tower_http::cors::CorsLayer;

use crate::state::AppState;

/// Build the HTTP/WebSocket router.
pub fn build_router(state: AppState) -> Router {
    let blobs = Router::new()
        .route("/v1/blobs", post(blobs::create))
        .route("/v1/blobs/:id/chunks/:index", put(blobs::put_chunk))
        .route("/v1/blobs/:id/complete", post(blobs::complete))
        .route("/v1/blobs/:id", get(blobs::download))
        .layer(DefaultBodyLimit::max(blobs::MAX_REQUEST_BODY));
    let calls = Router::new()
        .route("/v1/call", post(http::call))
        .layer(DefaultBodyLimit::max(32 * 1024 * 1024));
    Router::new()
        .route("/health", get(health::health))
        .route("/v1/updates", get(updates::list))
        .route("/v1/updates/:filename", get(updates::download))
        .route("/v1/open", post(http::open))
        .route("/v1/sync", get(sync::ws_handler))
        .merge(calls)
        .merge(blobs)
        .layer(blob_cors())
        .with_state(state)
}

/// Permissive CORS, plus the blob response headers a browser client must read.
fn blob_cors() -> CorsLayer {
    CorsLayer::permissive().expose_headers([
        HeaderName::from_static("x-syncnotes-total"),
        HeaderName::from_static("x-syncnotes-start"),
        HeaderName::from_static("x-syncnotes-end"),
        HeaderName::from_static("accept-ranges"),
        HeaderName::from_static("content-range"),
    ])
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
