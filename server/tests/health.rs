use http_body_util::BodyExt;
use syncnotes_server::{build_router, config::ServerConfig, protocol};
use tower::ServiceExt;

#[tokio::test]
async fn health_reports_syncnotes_9_and_not_v08_protocol() {
    let app = build_router(ServerConfig {
        trash_retention_days: 30,
        ..ServerConfig::default()
    });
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
    // Guard against accidentally resurrecting the v0.8 health shape.
    assert!(body.get("features").is_none());
    assert!(body.get("seal_pub").is_none());
    assert_ne!(body["protocol"], 3);
}

#[tokio::test]
async fn health_uses_configured_retention() {
    let app = build_router(ServerConfig {
        trash_retention_days: 0,
        ..ServerConfig::default()
    });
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
