use std::net::SocketAddr;

use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use http_body_util::BodyExt;
use rand::rngs::OsRng;
use serde_json::{json, Value};
use syncnotes_server::protocol::ACCESS_TTL_SECS;
use syncnotes_server::transport::{self, CallEnvelope, InnerRequest, InnerResponse, OpenRequest};
use syncnotes_server::{build_router, build_test_app};
use tokio::net::TcpListener;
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
    assert_eq!(response.status(), axum::http::StatusCode::OK);
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let body: Value = serde_json::from_slice(&bytes).unwrap();
    let session_id = body["session_id"].as_str().unwrap().to_string();
    let server_eph = transport::decode_pub(body["server_eph_pub"].as_str().unwrap()).unwrap();
    let server_static = transport::decode_pub(server_pub_b64).unwrap();
    let key = transport::client_derive_key(&client_secret, &server_static, &server_eph, &session_id);
    let opened = transport::open(
        &key,
        body["nonce"].as_str().unwrap(),
        body["ciphertext"].as_str().unwrap(),
    )
    .expect("open confirmation must decrypt — wrong pin or derivation");
    let ok: Value = serde_json::from_slice(&opened).unwrap();
    assert_eq!(ok["ok"], true);
    (app, Session { session_id, key })
}

async fn call(app: &axum::Router, session: &Session, method: &str, path: &str, authorization: Option<&str>, body: Value) -> (u16, Value) {
    let inner = InnerRequest {
        method: method.into(),
        path: path.into(),
        authorization: authorization.map(|s| s.to_string()),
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
    assert_eq!(response.status(), axum::http::StatusCode::OK, "outer HTTP should be 200 when the session is valid");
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

fn bearer(token: &str) -> Option<String> {
    Some(format!("Bearer {token}"))
}

#[tokio::test]
async fn register_login_refresh_and_recovery() {
    let dir = tempfile::tempdir().unwrap();
    let (app, state) = build_test_app(dir.path()).unwrap();
    let pub_b64 = state.identity().public_b64();
    let (app, session) = open_session_on(app, &pub_b64).await;

    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/register",
        None,
        json!({
            "username": "bill",
            "password": "correct-horse",
            "device_id": "dev-1",
            "device_name": "test"
        }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body["username"], "bill");
    let recovery = body["recovery_code"].as_str().unwrap().to_string();
    assert!(recovery.contains('-'), "recovery code is shown in groups: {recovery}");
    let access = body["access_token"].as_str().unwrap().to_string();
    let refresh = body["refresh_token"].as_str().unwrap().to_string();
    assert_eq!(body["access_expires_in"], ACCESS_TTL_SECS);

    // Duplicate username
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/register",
        None,
        json!({
            "username": "Bill",
            "password": "correct-horse",
            "device_id": "dev-2"
        }),
    )
    .await;
    assert_eq!(status, 409, "{body}");

    // Login
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/login",
        None,
        json!({
            "username": "bill",
            "password": "correct-horse",
            "device_id": "dev-1"
        }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert!(body["recovery_code"].is_null());

    // Wrong password
    let (status, _) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/login",
        None,
        json!({
            "username": "bill",
            "password": "wrong-password",
            "device_id": "dev-1"
        }),
    )
    .await;
    assert_eq!(status, 401);

    // Refresh rotates the token
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/refresh",
        None,
        json!({ "refresh_token": refresh, "device_id": "dev-1" }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    let refresh2 = body["refresh_token"].as_str().unwrap().to_string();
    assert_ne!(refresh2, refresh);
    let (status, _) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/refresh",
        None,
        json!({ "refresh_token": refresh, "device_id": "dev-1" }),
    )
    .await;
    assert_eq!(status, 401, "old refresh token must be revoked");

    // Recover with a code that has no hyphens
    let compact = recovery.replace('-', "");
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/recover",
        None,
        json!({
            "username": "bill",
            "recovery_code": compact,
            "new_password": "new-password-1",
            "device_id": "dev-1"
        }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    let new_recovery = body["recovery_code"].as_str().unwrap().to_string();
    assert_ne!(new_recovery, recovery);
    let access2 = body["access_token"].as_str().unwrap().to_string();
    // old refresh is dead after recover
    let (status, _) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/refresh",
        None,
        json!({ "refresh_token": refresh2, "device_id": "dev-1" }),
    )
    .await;
    assert_eq!(status, 401);

    // old password no longer works
    let (status, _) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/login",
        None,
        json!({
            "username": "bill",
            "password": "correct-horse",
            "device_id": "dev-1"
        }),
    )
    .await;
    assert_eq!(status, 401);

    // Change password (needs current password)
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/change-password",
        bearer(&access2).as_deref(),
        json!({ "old_password": "new-password-1", "new_password": "even-newer-pw" }),
    )
    .await;
    assert_eq!(status, 200, "{body}");

    // Rotate recovery code, requires password
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/recovery-code",
        bearer(body["access_token"].as_str().unwrap()).as_deref(),
        json!({ "password": "even-newer-pw" }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert!(body["recovery_code"].as_str().unwrap().contains('-'));

    // access token from before recover should no longer work
    let (status, _) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/recovery-code",
        bearer(&access).as_deref(),
        json!({ "password": "even-newer-pw" }),
    )
    .await;
    assert_eq!(status, 401);
}

#[tokio::test]
async fn sync_push_pull_idempotent_and_conflict() {
    let dir = tempfile::tempdir().unwrap();
    let (app, state) = build_test_app(dir.path()).unwrap();
    let pub_b64 = state.identity().public_b64();
    let (app, session) = open_session_on(app, &pub_b64).await;
    let (_, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/register",
        None,
        json!({ "username": "ada", "password": "password1", "device_id": "d1" }),
    )
    .await;
    let token = body["access_token"].as_str().unwrap().to_string();
    let auth = bearer(&token);

    let change = json!({
        "id": "11111111-1111-1111-1111-111111111111",
        "type": "message",
        "base_revision": 0,
        "client_mutation_id": "mut-a",
        "lifecycle": "active",
        "payload": { "text": "hello", "extra": "keep-me" }
    });
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        auth.as_deref(),
        json!({ "changes": [change] }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body[0]["type"], "apply");
    assert_eq!(body[0]["item"]["revision"], 1);
    assert_eq!(body[0]["item"]["type"], "message");
    assert_eq!(body[0]["item"]["payload"]["extra"], "keep-me");

    // Idempotent replay
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        auth.as_deref(),
        json!({ "changes": [change] }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body[0]["type"], "apply");
    assert_eq!(body[0]["item"]["revision"], 1);

    // Second device / stale base → conflict
    let stale = json!({
        "id": "11111111-1111-1111-1111-111111111111",
        "type": "message",
        "base_revision": 0,
        "client_mutation_id": "mut-b",
        "lifecycle": "active",
        "payload": { "text": "stale write" }
    });
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        auth.as_deref(),
        json!({ "changes": [stale] }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body[0]["type"], "conflict");
    assert_eq!(body[0]["server"]["revision"], 1);
    assert_eq!(body[0]["server"]["payload"]["text"], "hello");
    assert_eq!(body[0]["rejected"]["client_mutation_id"], "mut-b");

    // Update from revision 1
    let update = json!({
        "id": "11111111-1111-1111-1111-111111111111",
        "type": "message",
        "base_revision": 1,
        "client_mutation_id": "mut-c",
        "lifecycle": "active",
        "payload": { "text": "hello world", "extra": "keep-me" }
    });
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        auth.as_deref(),
        json!({ "changes": [update] }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body[0]["item"]["revision"], 2);

    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/pull",
        auth.as_deref(),
        json!({ "cursor": null }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    // last message is pull_complete
    let last = body.as_array().unwrap().last().unwrap();
    assert_eq!(last["type"], "pull_complete");
    assert_eq!(last["cursor"], "r:2");
    let apply = body.as_array().unwrap().iter().find(|m| m["type"] == "apply").unwrap();
    assert_eq!(apply["item"]["payload"]["text"], "hello world");
    assert_eq!(apply["item"]["payload"]["extra"], "keep-me");

    // Unknown type is stored verbatim
    let weird = json!({
        "id": "22222222-2222-2222-2222-222222222222",
        "type": "future_widget",
        "base_revision": 0,
        "client_mutation_id": "mut-d",
        "lifecycle": "active",
        "payload": { "n": 1 }
    });
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        auth.as_deref(),
        json!({ "changes": [weird] }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body[0]["item"]["type"], "future_widget");

    // Two edits of the same base in one batch: the first commits, the second
    // conflicts. The revision check runs inside the write, so the second sees
    // the revision the first just stored.
    let both = json!({
        "changes": [
            {
                "id": "33333333-3333-3333-3333-333333333333",
                "type": "note",
                "base_revision": 0,
                "client_mutation_id": "mut-e1",
                "lifecycle": "active",
                "payload": { "title": "一", "custom": true }
            },
            {
                "id": "33333333-3333-3333-3333-333333333333",
                "type": "note",
                "base_revision": 0,
                "client_mutation_id": "mut-e2",
                "lifecycle": "active",
                "payload": { "title": "二", "custom": true }
            }
        ]
    });
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        auth.as_deref(),
        both,
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body[0]["type"], "apply");
    assert_eq!(body[0]["item"]["payload"]["title"], "一");
    assert_eq!(body[0]["item"]["payload"]["custom"], true);
    assert_eq!(body[1]["type"], "conflict");
    assert_eq!(body[1]["rejected"]["client_mutation_id"], "mut-e2");
    assert_eq!(body[1]["server"]["payload"]["title"], "一");
}

#[tokio::test]
async fn plaintext_auth_routes_are_not_exposed() {
    let dir = tempfile::tempdir().unwrap();
    let (app, _) = build_test_app(dir.path()).unwrap();
    let response = app
        .oneshot(
            axum::http::Request::builder()
                .method("POST")
                .uri("/v1/auth/login")
                .header("content-type", "application/json")
                .body(axum::body::Body::from(r#"{"username":"x","password":"yyyyyyyy","device_id":"d"}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(response.status(), axum::http::StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn websocket_hello_push_and_pull() {
    let dir = tempfile::tempdir().unwrap();
    let (router, state) = build_test_app(dir.path()).unwrap();
    let pub_b64 = state.identity().public_b64();
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        axum::serve(listener, router.into_make_service_with_connect_info::<SocketAddr>())
            .await
            .unwrap();
    });

    // Use a second router clone? We spawned the original router. Need session on the same state.
    // Rebuild a client against the listening server using HTTP.
    let app = build_router(state.clone());
    let (app, session) = open_session_on(app, &pub_b64).await;
    let (_, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/register",
        None,
        json!({ "username": "wsuser", "password": "password1", "device_id": "d1" }),
    )
    .await;
    let token = body["access_token"].as_str().unwrap().to_string();

    let url = format!("ws://{addr}/v1/sync");
    let (mut ws, _) = tokio_tungstenite::connect_async(&url).await.expect("ws connect");
    use futures::{SinkExt, StreamExt};
    use tokio_tungstenite::tungstenite::Message;

    let hello = json!({ "type": "hello", "access_token": token, "device_id": "d1" });
    let sealed = transport::seal(&session.key, &serde_json::to_vec(&hello).unwrap()).unwrap();
    let opener = json!({
        "session_id": session.session_id,
        "nonce": sealed.nonce,
        "ciphertext": sealed.ciphertext,
    });
    ws.send(Message::Text(opener.to_string())).await.unwrap();
    let reply = ws.next().await.unwrap().unwrap();
    let Message::Text(text) = reply else { panic!("expected text") };
    let env: Value = serde_json::from_str(&text).unwrap();
    let plain = transport::open(&session.key, env["nonce"].as_str().unwrap(), env["ciphertext"].as_str().unwrap()).unwrap();
    let msg: Value = serde_json::from_slice(&plain).unwrap();
    assert_eq!(msg["type"], "hello_ok");
    assert_eq!(msg["username"], "wsuser");

    let push = json!({
        "type": "push",
        "changes": [{
            "id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            "type": "message",
            "base_revision": 0,
            "client_mutation_id": "ws-1",
            "lifecycle": "active",
            "payload": { "text": "from-ws" }
        }]
    });
    let sealed = transport::seal(&session.key, &serde_json::to_vec(&push).unwrap()).unwrap();
    ws.send(Message::Text(serde_json::to_string(&sealed).unwrap())).await.unwrap();
    let reply = ws.next().await.unwrap().unwrap();
    let Message::Text(text) = reply else { panic!("expected text") };
    let env: Value = serde_json::from_str(&text).unwrap();
    let plain = transport::open(&session.key, env["nonce"].as_str().unwrap(), env["ciphertext"].as_str().unwrap()).unwrap();
    let msg: Value = serde_json::from_slice(&plain).unwrap();
    assert_eq!(msg["type"], "apply");
    assert_eq!(msg["item"]["payload"]["text"], "from-ws");
}

#[tokio::test]
async fn http_push_fans_out_to_websocket_and_plain_frames_are_refused() {
    use futures::{SinkExt, StreamExt};
    use tokio_tungstenite::tungstenite::Message;

    let dir = tempfile::tempdir().unwrap();
    let (router, state) = build_test_app(dir.path()).unwrap();
    let pub_b64 = state.identity().public_b64();
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        axum::serve(listener, router.into_make_service_with_connect_info::<SocketAddr>())
            .await
            .unwrap();
    });
    let app = build_router(state.clone());
    let (app, session) = open_session_on(app, &pub_b64).await;
    let (_, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/register",
        None,
        json!({ "username": "fanout", "password": "password1", "device_id": "d1" }),
    )
    .await;
    let token = body["access_token"].as_str().unwrap().to_string();

    let open_frame = |text: &str| -> Value {
        let env: Value = serde_json::from_str(text).unwrap();
        let plain = transport::open(
            &session.key,
            env["nonce"].as_str().unwrap(),
            env["ciphertext"].as_str().unwrap(),
        )
        .unwrap();
        serde_json::from_slice(&plain).unwrap()
    };

    let url = format!("ws://{addr}/v1/sync");
    let (mut ws, _) = tokio_tungstenite::connect_async(&url).await.expect("ws connect");
    let hello = json!({ "type": "hello", "access_token": token, "device_id": "d2" });
    let sealed = transport::seal(&session.key, &serde_json::to_vec(&hello).unwrap()).unwrap();
    let opener = json!({
        "session_id": session.session_id,
        "nonce": sealed.nonce,
        "ciphertext": sealed.ciphertext,
    });
    ws.send(Message::Text(opener.to_string())).await.unwrap();
    let Message::Text(text) = ws.next().await.unwrap().unwrap() else { panic!("expected text") };
    assert_eq!(open_frame(&text)["type"], "hello_ok");

    // Another device pushes over sealed HTTP; this socket must hear it live.
    let (status, _) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        Some(&format!("Bearer {token}")),
        json!({ "changes": [{
            "id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
            "type": "message",
            "base_revision": 0,
            "client_mutation_id": "http-1",
            "lifecycle": "active",
            "payload": { "text": "from-http" }
        }]}),
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK);
    let next = tokio::time::timeout(std::time::Duration::from_secs(5), ws.next())
        .await
        .expect("fan-out within 5s")
        .unwrap()
        .unwrap();
    let Message::Text(text) = next else { panic!("expected text") };
    let msg = open_frame(&text);
    assert_eq!(msg["type"], "apply");
    assert_eq!(msg["item"]["payload"]["text"], "from-http");

    // After the opener every frame must be sealed; a cleartext push is refused.
    let plain_push = json!({ "type": "pull", "cursor": "r:0" });
    ws.send(Message::Text(plain_push.to_string())).await.unwrap();
    let reply = ws.next().await.unwrap().unwrap();
    let Message::Text(text) = reply else { panic!("expected text") };
    assert!(text.contains("error"), "plain frame must be rejected, got {text}");
}

#[tokio::test]
async fn an_edit_to_an_item_the_server_lost_is_kept_not_fatal() {
    let dir = tempfile::tempdir().unwrap();
    let (app, state) = build_test_app(dir.path()).unwrap();
    let pub_b64 = state.identity().public_b64();
    let (app, session) = open_session_on(app, &pub_b64).await;
    let (_, body) = call(
        &app,
        &session,
        "POST",
        "/v1/auth/register",
        None,
        json!({ "username": "lost", "password": "password1", "device_id": "d1" }),
    )
    .await;
    let auth = format!("Bearer {}", body["access_token"].as_str().unwrap());
    // A queued edit (base_revision 7) for an id a restore removed, plus a normal create.
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        Some(&auth),
        json!({ "changes": [
            {
                "id": "cccccccc-cccc-cccc-cccc-cccccccccccc",
                "type": "message",
                "base_revision": 7,
                "client_mutation_id": "lost-1",
                "lifecycle": "active",
                "payload": { "text": "edited offline" }
            },
            {
                "id": "dddddddd-dddd-dddd-dddd-dddddddddddd",
                "type": "message",
                "base_revision": 0,
                "client_mutation_id": "new-1",
                "lifecycle": "active",
                "payload": { "text": "fresh" }
            }
        ]}),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    let list = body.as_array().unwrap();
    assert_eq!(list.len(), 2);
    assert_eq!(list[0]["type"], "apply");
    assert_eq!(list[0]["item"]["payload"]["text"], "edited offline");
    assert_eq!(list[1]["type"], "apply");
}
