use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use http_body_util::BodyExt;
use rand::rngs::OsRng;
use serde_json::{json, Value};
use syncnotes_server::build_test_app;
use syncnotes_server::migrate_v08::write_v08_test_fixture;
use syncnotes_server::transport::{self, CallEnvelope, InnerRequest, InnerResponse, OpenRequest};
use tower::ServiceExt;
use x25519_dalek::{PublicKey, StaticSecret};

struct Session {
    session_id: String,
    key: [u8; 32],
}

async fn open_session_on(app: axum::Router, server_pub_b64: &str) -> (axum::Router, Session) {
    let client_secret = StaticSecret::random_from_rng(OsRng);
    let client_pub = PublicKey::from(&client_secret);
    let req = OpenRequest {
        client_eph_pub: B64.encode(*client_pub.as_bytes()),
    };
    let response = app
        .clone()
        .oneshot(
            axum::http::Request::builder()
                .method("POST")
                .uri("/v1/open")
                .header("content-type", "application/json")
                .body(axum::body::Body::from(serde_json::to_vec(&req).unwrap()))
                .unwrap(),
        )
        .await
        .unwrap();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let body: Value = serde_json::from_slice(&bytes).unwrap();
    let session_id = body["session_id"].as_str().unwrap().to_string();
    let server_eph = transport::decode_pub(body["server_eph_pub"].as_str().unwrap()).unwrap();
    let server_static = transport::decode_pub(server_pub_b64).unwrap();
    let key = transport::client_derive_key(&client_secret, &server_static, &server_eph, &session_id);
    (app, Session { session_id, key })
}

async fn call(
    app: &axum::Router,
    session: &Session,
    method: &str,
    path: &str,
    authorization: Option<&str>,
    body: Value,
) -> (u16, Value) {
    let inner = InnerRequest {
        method: method.into(),
        path: path.into(),
        authorization: authorization.map(str::to_string),
        body,
    };
    let sealed = transport::seal(&session.key, &serde_json::to_vec(&inner).unwrap()).unwrap();
    let env = CallEnvelope {
        session_id: session.session_id.clone(),
        nonce: sealed.nonce,
        ciphertext: sealed.ciphertext,
    };
    let response = app
        .clone()
        .oneshot(
            axum::http::Request::builder()
                .method("POST")
                .uri("/v1/call")
                .header("content-type", "application/json")
                .body(axum::body::Body::from(serde_json::to_vec(&env).unwrap()))
                .unwrap(),
        )
        .await
        .unwrap();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let env: Value = serde_json::from_slice(&bytes).unwrap();
    let plain = transport::open(
        &session.key,
        env["nonce"].as_str().unwrap(),
        env["ciphertext"].as_str().unwrap(),
    )
    .unwrap();
    let inner: InnerResponse = serde_json::from_slice(&plain).unwrap();
    (inner.status, inner.body)
}

#[tokio::test]
async fn startup_auto_migrates_sibling_v08_dir_preserving_login_recovery_and_blobs() {
    let root = tempfile::tempdir().unwrap();
    let v08_dir = root.path().join("syncnotes");
    let v09_dir = root.path().join("syncnotes-9");
    let v08_recovery = "ABCDE-FGHIJ-KLMNO-PQRST";
    write_v08_test_fixture(&v08_dir, "ben", "v08pw123", v08_recovery).unwrap();

    // Boot v0.9 on `syncnotes-9` without any explicit migration flags: sibling
    // `syncnotes` must be discovered and migrated automatically.
    let (app, state) = build_test_app(&v09_dir).unwrap();
    let (app, session) = open_session_on(app, &state.identity().public_b64()).await;

    // 1. Login with exact v0.8 username & password.
    let (status, login_body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/login",
        None,
        json!({
            "username": "ben",
            "password": "v08pw123",
            "device_id": "win-desk",
            "device_name": "Desktop"
        }),
    )
    .await;
    assert_eq!(status, 200, "{login_body}");
    let access = login_body["access_token"].as_str().unwrap().to_string();
    let auth = format!("Bearer {access}");

    // 2. Pull migrated user items.
    let (status, pull_body) = call(&app, &session, "POST", "/v1/sync/pull", Some(&auth), json!({})).await;
    assert_eq!(status, 200, "{pull_body}");
    let msgs = pull_body.as_array().unwrap();
    let items: Vec<&Value> = msgs
        .iter()
        .filter(|m| m["type"] == "apply")
        .map(|m| &m["item"])
        .collect();
    assert_eq!(items.len(), 3);
    assert!(items.iter().any(|i| i["id"] == "note-root" && i["payload"]["body"] == "来自 0.8.5 的内容"));
    assert!(items.iter().any(|i| i["id"] == "task-root" && i["type"] == "task"));
    assert!(items.iter().any(|i| i["id"] == "file-root" && i["payload"]["blob_id"] == "blob-hello-08"));

    // 3. Download migrated binary blob via `/v1/blobs/:id`.
    let seal = transport::seal_raw(
        &session.key,
        serde_json::to_vec(&json!({ "authorization": auth })).unwrap().as_slice(),
        b"GET /v1/blobs/blob-hello-08",
    )
    .unwrap();
    let dl_resp = app
        .clone()
        .oneshot(
            axum::http::Request::builder()
                .method("GET")
                .uri("/v1/blobs/blob-hello-08")
                .header("x-syncnotes-session", &session.session_id)
                .header("x-syncnotes-seal", B64.encode(seal))
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(dl_resp.status(), axum::http::StatusCode::OK);
    assert_eq!(dl_resp.headers().get("x-syncnotes-total").unwrap(), "12");

    // 4. Legacy 20-char v0.8 recovery code resets password seamlessly.
    let (rec_status, rec_body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/recover",
        None,
        json!({
            "username": "ben",
            "recovery_code": "abcde fghij-klmno-pqrst",
            "new_password": "upgraded-password-99",
            "device_id": "win-desk"
        }),
    )
    .await;
    assert_eq!(rec_status, 200, "{rec_body}");
}

#[tokio::test]
async fn updates_endpoint_lists_and_streams_packages_safely() {
    let dir = tempfile::tempdir().unwrap();
    let updates_dir = dir.path().join("updates");
    std::fs::create_dir_all(&updates_dir).unwrap();
    std::fs::write(
        updates_dir.join("SyncNotes-v0.9.9-android.apk"),
        b"fake-apk-payload",
    )
    .unwrap();

    let (app, _) = build_test_app(dir.path()).unwrap();
    let list_resp = app
        .clone()
        .oneshot(
            axum::http::Request::builder()
                .uri("/v1/updates")
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(list_resp.status(), axum::http::StatusCode::OK);
    let list_bytes = list_resp.into_body().collect().await.unwrap().to_bytes();
    let manifest: Value = serde_json::from_slice(&list_bytes).unwrap();
    let assets = manifest["assets"].as_array().unwrap();
    assert_eq!(assets.len(), 1);
    assert_eq!(assets[0]["platform"], "android");
    assert_eq!(assets[0]["size"], 16);

    let dl_resp = app
        .clone()
        .oneshot(
            axum::http::Request::builder()
                .uri("/v1/updates/SyncNotes-v0.9.9-android.apk")
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(dl_resp.status(), axum::http::StatusCode::OK);
    let dl_bytes = dl_resp.into_body().collect().await.unwrap().to_bytes();
    assert_eq!(&dl_bytes[..], b"fake-apk-payload");

    // Path traversal or unknown files are rejected.
    let bad_resp = app
        .oneshot(
            axum::http::Request::builder()
                .uri("/v1/updates/..%2Fsyncnotes.db")
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert!(bad_resp.status().is_client_error());
}
