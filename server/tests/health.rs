use http_body_util::BodyExt;
use syncnotes_server::{build_test_app, protocol};
use tower::ServiceExt;

#[tokio::test]
async fn health_reports_syncnotes_9_and_not_v08_protocol() {
    let dir = tempfile::tempdir().unwrap();
    let (app, state) = build_test_app(dir.path()).unwrap();
    let response = app
        .oneshot(
            axum::http::Request::builder()
                .uri("/health")
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(response.status(), axum::http::StatusCode::OK);
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let body: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(body["status"], "ok");
    assert_eq!(body["protocol"], protocol::PROTOCOL_NAME);
    assert_eq!(body["protocol"], "syncnotes-9");
    assert_eq!(body["protocol_version"], 1);
    assert_eq!(body["version"], protocol::SERVER_VERSION);
    assert_eq!(body["trash_retention_days"], 30);
    assert_eq!(body["transport"]["name"], protocol::TRANSPORT_NAME);
    assert_eq!(body["transport"]["pub"], state.identity().public_b64());
    assert_eq!(body["transport"]["pin"], state.identity().pin());
    assert_eq!(body["transport"]["pin"].as_str().unwrap().len(), 64);
    // Guard against accidentally resurrecting the v0.8 health shape.
    assert!(body.get("features").is_none());
    assert!(body.get("seal_pub").is_none());
    assert_ne!(body["protocol"], 3);
}

#[tokio::test]
async fn health_uses_configured_retention() {
    let dir = tempfile::tempdir().unwrap();
    let config = syncnotes_server::config::ServerConfig {
        data_dir: Some(dir.path().to_path_buf()),
        trash_retention_days: 0,
        ..syncnotes_server::config::ServerConfig::default()
    };
    let state = syncnotes_server::state::AppState::open(config).unwrap();
    let app = syncnotes_server::build_router(state);
    let response = app
        .oneshot(
            axum::http::Request::builder()
                .uri("/health")
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let body: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(body["trash_retention_days"], 0);
}
