//! File-byte pipeline, backup attachments, recycle-bin cleanup, and v0.8 import.

use std::io::{Cursor, Write};

use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use http_body_util::BodyExt;
use rand::rngs::OsRng;
use serde_json::{json, Value};
use syncnotes_server::backup::{self, pack_user};
use syncnotes_server::blobs::{self, INCOMPLETE_TTL_MS};
use syncnotes_server::import_v08;
use syncnotes_server::protocol::{Change, Lifecycle};
use syncnotes_server::transport::{self, OpenRequest};
use syncnotes_server::build_test_app;
use tower::ServiceExt;
use x25519_dalek::{PublicKey, StaticSecret};
use zip::write::FileOptions;
use zip::ZipWriter;

struct Session {
    session_id: String,
    key: [u8; 32],
}

async fn open_session(app: axum::Router, server_pub_b64: &str) -> (axum::Router, Session) {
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
    (app, Session { session_id, key })
}

async fn register(app: &axum::Router, session: &Session) -> String {
    let inner = json!({
        "method": "POST",
        "path": "/v1/auth/register",
        "body": {
            "username": "ada",
            "password": "password1",
            "device_id": "dev-1",
            "device_name": "test"
        }
    });
    let sealed = transport::seal(&session.key, inner.to_string().as_bytes()).unwrap();
    let env = json!({
        "session_id": session.session_id,
        "nonce": sealed.nonce,
        "ciphertext": sealed.ciphertext,
    });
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
    let inner: Value = serde_json::from_slice(&plain).unwrap();
    assert_eq!(inner["status"], 200, "{inner}");
    inner["body"]["access_token"].as_str().unwrap().to_string()
}

fn seal_path(session: &Session, method: &str, path: &str, plain: &[u8]) -> Vec<u8> {
    let aad = format!("{method} {path}");
    transport::seal_raw(&session.key, plain, aad.as_bytes()).unwrap()
}

async fn blob_req(
    app: &axum::Router,
    session: &Session,
    method: &str,
    path: &str,
    plain: &[u8],
    extra: &[(&str, &str)],
) -> (axum::http::StatusCode, axum::http::HeaderMap, Vec<u8>) {
    let body = if method == "GET" {
        Vec::new()
    } else {
        seal_path(session, method, path, plain)
    };
    let mut builder = axum::http::Request::builder()
        .method(method)
        .uri(path)
        .header("x-syncnotes-session", &session.session_id);
    if method == "GET" {
        builder = builder.header(
            "x-syncnotes-seal",
            B64.encode(seal_path(session, "GET", path, plain)),
        );
    }
    for (k, v) in extra {
        builder = builder.header(*k, *v);
    }
    let response = app
        .clone()
        .oneshot(builder.body(axum::body::Body::from(body)).unwrap())
        .await
        .unwrap();
    let status = response.status();
    let headers = response.headers().clone();
    let bytes = response.into_body().collect().await.unwrap().to_bytes().to_vec();
    (status, headers, bytes)
}

fn open_json(session: &Session, method: &str, path: &str, body: &[u8]) -> Value {
    let aad = format!("{method} {path}");
    let plain = transport::open_raw(&session.key, body, aad.as_bytes()).unwrap();
    serde_json::from_slice(&plain).unwrap()
}

fn open_frames(session: &Session, body: &[u8], prefix: &str) -> Vec<u8> {
    let mut i = 0;
    let mut out = Vec::new();
    let mut frame = 0u32;
    while i + 4 <= body.len() {
        let len = u32::from_le_bytes(body[i..i + 4].try_into().unwrap()) as usize;
        i += 4;
        let sealed = &body[i..i + len];
        i += len;
        let aad = format!("{prefix} frame {frame}");
        out.extend(transport::open_raw(&session.key, sealed, aad.as_bytes()).unwrap());
        frame += 1;
    }
    assert_eq!(i, body.len(), "trailing frame bytes");
    out
}

fn chunk_plain(token: &str, bytes: &[u8]) -> Vec<u8> {
    let header = serde_json::to_vec(&json!({ "authorization": format!("Bearer {token}") })).unwrap();
    let mut out = Vec::new();
    out.extend_from_slice(b"SN9C");
    out.extend_from_slice(&(header.len() as u32).to_le_bytes());
    out.extend_from_slice(&header);
    out.extend_from_slice(bytes);
    out
}

#[tokio::test]
async fn upload_is_resumable_and_download_honors_range() {
    let dir = tempfile::tempdir().unwrap();
    let (app, state) = build_test_app(dir.path()).unwrap();
    let pub_b64 = state.identity().public_b64();
    let (app, session) = open_session(app, &pub_b64).await;
    let token = register(&app, &session).await;
    let auth = format!("Bearer {token}");

    let too_big = json!({
        "authorization": auth,
        "size": blobs::MAX_FILE_BYTES + 1,
        "filename": "big.bin",
        "content_type": "application/octet-stream",
    });
    let (status, _, body) = blob_req(
        &app,
        &session,
        "POST",
        "/v1/blobs",
        too_big.to_string().as_bytes(),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::BAD_REQUEST, "{}", String::from_utf8_lossy(&body));

    let create = json!({
        "authorization": auth,
        "size": 11,
        "filename": "hello.txt",
        "content_type": "text/plain",
        "id": "blob-hello",
    });
    let (status, _, body) = blob_req(
        &app,
        &session,
        "POST",
        "/v1/blobs",
        create.to_string().as_bytes(),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK);
    let created = open_json(&session, "POST", "/v1/blobs", &body);
    assert_eq!(created["id"], "blob-hello");
    assert_eq!(created["chunk_size"], blobs::CHUNK_SIZE);
    assert_eq!(created["complete"], false);

    // Creating the same id again resumes instead of rejecting.
    let (status, _, body) = blob_req(
        &app,
        &session,
        "POST",
        "/v1/blobs",
        create.to_string().as_bytes(),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK);
    assert_eq!(open_json(&session, "POST", "/v1/blobs", &body)["id"], "blob-hello");

    let (status, _, body) = blob_req(
        &app,
        &session,
        "POST",
        "/v1/blobs/blob-hello/complete",
        json!({"authorization": auth}).to_string().as_bytes(),
        &[],
    )
    .await;
    assert_eq!(
        status,
        axum::http::StatusCode::BAD_REQUEST,
        "complete before chunks: {} {}",
        status,
        String::from_utf8_lossy(&body)
    );

    let path = "/v1/blobs/blob-hello/chunks/0";
    let (status, _, body) = blob_req(
        &app,
        &session,
        "PUT",
        path,
        &chunk_plain(&token, b"hello world"),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{}", String::from_utf8_lossy(&body));
    assert_eq!(open_json(&session, "PUT", path, &body)["index"], 0);

    // Same chunk again is a resume, not an error.
    let (status, _, _) = blob_req(
        &app,
        &session,
        "PUT",
        path,
        &chunk_plain(&token, b"hello world"),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK);

    // Re-creating after a dropped connection reports which chunks already landed.
    let (status, _, body) = blob_req(
        &app,
        &session,
        "POST",
        "/v1/blobs",
        create.to_string().as_bytes(),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK);
    let resumed = open_json(&session, "POST", "/v1/blobs", &body);
    assert_eq!(resumed["chunks"], json!([0]));
    assert_eq!(resumed["complete"], false);

    let complete_path = "/v1/blobs/blob-hello/complete";
    let (status, _, body) = blob_req(
        &app,
        &session,
        "POST",
        complete_path,
        json!({"authorization": auth}).to_string().as_bytes(),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{}", String::from_utf8_lossy(&body));
    let done = open_json(&session, "POST", complete_path, &body);
    assert_eq!(done["complete"], true);
    assert_eq!(done["size"], 11);
    assert!(done["sha256"].as_str().unwrap().len() == 64);

    // A retry after the `complete` reply was lost must not fail forever.
    let (status, _, body) = blob_req(
        &app,
        &session,
        "POST",
        "/v1/blobs",
        create.to_string().as_bytes(),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK, "{}", String::from_utf8_lossy(&body));
    let again = open_json(&session, "POST", "/v1/blobs", &body);
    assert_eq!(again["complete"], true);
    assert_eq!(again["sha256"], done["sha256"]);

    let get_path = "/v1/blobs/blob-hello";
    let (status, headers, body) = blob_req(
        &app,
        &session,
        "GET",
        get_path,
        json!({"authorization": auth}).to_string().as_bytes(),
        &[],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::OK);
    assert_eq!(headers["x-syncnotes-total"], "11");
    let prefix = format!("GET {get_path} 0-10");
    assert_eq!(open_frames(&session, &body, &prefix), b"hello world");

    let (status, headers, body) = blob_req(
        &app,
        &session,
        "GET",
        get_path,
        json!({"authorization": auth}).to_string().as_bytes(),
        &[("range", "bytes=0-4")],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::PARTIAL_CONTENT);
    assert_eq!(headers["content-range"], "bytes 0-4/11");
    let prefix = format!("GET {get_path} 0-4");
    assert_eq!(open_frames(&session, &body, &prefix), b"hello");

    let (status, _, _) = blob_req(
        &app,
        &session,
        "GET",
        get_path,
        json!({"authorization": auth}).to_string().as_bytes(),
        &[("range", "bytes=99-100")],
    )
    .await;
    assert_eq!(status, axum::http::StatusCode::RANGE_NOT_SATISFIABLE);

    // Bytes do not ride the WebSocket path, and a cleartext token is not enough.
    let response = app
        .clone()
        .oneshot(
            axum::http::Request::builder()
                .method("GET")
                .uri(get_path)
                .header("authorization", &auth)
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(response.status(), axum::http::StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn idle_uploads_and_purged_items_lose_their_bytes() {
    let dir = tempfile::tempdir().unwrap();
    let (app, state) = build_test_app(dir.path()).unwrap();
    let pub_b64 = state.identity().public_b64();
    let (app, session) = open_session(app, &pub_b64).await;
    let token = register(&app, &session).await;
    let auth = format!("Bearer {token}");
    let user = state.db().user_by_username("ada").unwrap().unwrap();

    let create = json!({
        "authorization": auth,
        "size": 4,
        "filename": "partial.bin",
        "content_type": "application/octet-stream",
        "id": "blob-partial",
    });
    let (status, _, _) = blob_req(&app, &session, "POST", "/v1/blobs", create.to_string().as_bytes(), &[])
        .await;
    assert_eq!(status, axum::http::StatusCode::OK);
    state.db().touch_blob("blob-partial", 1).unwrap();
    let removed = blobs::reap(&state, 1 + INCOMPLETE_TTL_MS + 1).unwrap();
    assert!(removed >= 1);
    assert!(state.db().blob("blob-partial").unwrap().is_none());
    assert!(!dir.path().join("blobs").join(&user.id).join("blob-partial").exists());

    blobs::store_complete(
        state.db(),
        dir.path(),
        &user.id,
        "blob-kept",
        "kept.txt",
        "text/plain",
        b"keep-me",
    )
    .unwrap();
    blobs::store_complete(
        state.db(),
        dir.path(),
        &user.id,
        "blob-gone",
        "gone.txt",
        "text/plain",
        b"drop-me",
    )
    .unwrap();
    state
        .db()
        .commit_change(
            &user.id,
            &Change {
                id: "file-kept".into(),
                item_type: "file".into(),
                parent_id: None,
                base_revision: 0,
                client_mutation_id: "m-kept".into(),
                client_time: None,
                lifecycle: Lifecycle::Active,
                payload: json!({"filename": "kept.txt", "blob_id": "blob-kept", "size": 7}),
            },
        )
        .unwrap();
    state
        .db()
        .commit_change(
            &user.id,
            &Change {
                id: "file-gone".into(),
                item_type: "file".into(),
                parent_id: None,
                base_revision: 0,
                client_mutation_id: "m-gone".into(),
                client_time: None,
                lifecycle: Lifecycle::Trashed,
                payload: json!({"filename": "gone.txt", "blob_id": "blob-gone", "size": 7}),
            },
        )
        .unwrap();
    let trashed_at = state
        .db()
        .all_items(&user.id)
        .unwrap()
        .into_iter()
        .find(|i| i.id == "file-gone")
        .unwrap()
        .updated_at;
    let purged = state.db().purge_expired_trash(1, trashed_at + 2 * 86_400_000).unwrap();
    assert!(purged.iter().any(|(_, i)| i.id == "file-gone"));
    blobs::reap(&state, trashed_at).unwrap();
    assert!(blobs::read_completed(dir.path(), &user.id, "blob-kept").unwrap() == b"keep-me");
    assert!(blobs::read_completed(dir.path(), &user.id, "blob-gone").is_none());

    let pack = pack_user(state.db(), dir.path(), &user, "server").unwrap();
    assert_eq!(pack.files.len(), 1);
    assert_eq!(pack.files[0].0, "blob-kept");
    assert_eq!(pack.files[0].1, b"keep-me");
    let again = backup::decode_zip(&backup::encode_zip(&pack).unwrap()).unwrap();
    assert_eq!(again.files.len(), 1);
    assert_eq!(again.files[0].1, b"keep-me");
}

#[test]
fn v08_zip_import_is_opt_in_and_does_not_open_a_database() {
    let dir = tempfile::tempdir().unwrap();
    let (_app, state) = build_test_app(dir.path()).unwrap();
    state.db().create_user("user-1", "ada", "hash", "rec").unwrap();
    let user = state.db().user_by_username("ada").unwrap().unwrap();

    let err = import_v08::convert_zip(b"SQLite format 3\0").unwrap_err();
    assert!(err.to_string().contains("数据目录"), "{err}");

    let mut cursor = Cursor::new(Vec::new());
    {
        let mut zip = ZipWriter::new(&mut cursor);
        let opts = FileOptions::default();
        zip.start_file("manifest.json", opts).unwrap();
        zip.write_all(br#"{"format":"syncnotes-export","version":1,"username":"ada"}"#)
            .unwrap();
        let blocks = json!([
            {"id":"note-1","kind":"note","title":"旧笔记","payload":{"text":"hello"},"deleted":false,"created_at":1,"updated_at":2},
            {"id":"file-1","kind":"file","title":"a.txt","payload":{"file_id":"abcd1234abcd","name":"a.txt","size":5},"deleted_at":9,"created_at":1,"updated_at":2},
            {"id":"gone-1","kind":"message","title":"墓碑","payload":{},"deleted":true,"created_at":1,"updated_at":2}
        ]);
        zip.start_file("blocks.json", opts).unwrap();
        zip.write_all(&serde_json::to_vec(&blocks).unwrap()).unwrap();
        zip.start_file("files/abcd1234-a.txt", opts).unwrap();
        zip.write_all(b"hello").unwrap();
        zip.finish().unwrap();
    }
    let pack = import_v08::convert_zip(&cursor.into_inner()).unwrap();
    assert_eq!(pack.manifest.format, backup::BACKUP_FORMAT);
    assert_eq!(pack.files.len(), 1);
    assert_eq!(pack.files[0].0, "abcd1234abcd");
    let note = pack.items.iter().find(|i| i.id == "note-1").unwrap();
    assert_eq!(note.item_type, "note");
    assert_eq!(note.lifecycle, Lifecycle::Active);
    assert_eq!(note.payload["text"], "hello");
    let file = pack.items.iter().find(|i| i.id == "file-1").unwrap();
    assert_eq!(file.lifecycle, Lifecycle::Trashed);
    assert_eq!(file.payload["blob_id"], "abcd1234abcd");
    let gone = pack.items.iter().find(|i| i.id == "gone-1").unwrap();
    assert_eq!(gone.lifecycle, Lifecycle::Purged);

    backup::restore_user(state.db(), dir.path(), &user, &pack).unwrap();
    let stored = blobs::read_completed(dir.path(), &user.id, "abcd1234abcd").unwrap();
    assert_eq!(stored, b"hello");
    let items = state.db().all_items(&user.id).unwrap();
    assert!(items.iter().any(|i| i.id == "note-1" && i.payload["title"] == "旧笔记"));

    // A v0.9 pack is not accepted by the importer.
    let v9 = backup::encode_zip(&pack_user(state.db(), dir.path(), &user, "server").unwrap()).unwrap();
    let err = import_v08::convert_zip(&v9).unwrap_err();
    assert!(err.to_string().contains("v0.9"), "{err}");
}

#[test]
fn mdns_advertises_syncnotes_9_without_a_firewall_change() {
    assert_eq!(syncnotes_server::mdns::SERVICE_TYPE, "_syncnotes._tcp.local.");
    let info = mdns_sd::ServiceInfo::new(
        syncnotes_server::mdns::SERVICE_TYPE,
        "SyncNotes",
        "SyncNotes.local.",
        "",
        7700,
        &[("path", "/health"), ("proto", "syncnotes-9")][..],
    )
    .expect("service info");
    assert_eq!(info.get_port(), 7700);
    assert!(info.get_fullname().contains("_syncnotes._tcp"));
    let props = info.get_properties();
    let proto = props.iter().find(|p| p.key() == "proto").map(|p| p.val_str());
    assert_eq!(proto, Some("syncnotes-9"));
    let script = include_str!("../../scripts/syncnotes-server.sh");
    assert!(!script.contains("5353"), "installer must not open the mDNS port");
    assert!(script.contains("绝不自动修改防火墙"));
    assert!(script.contains("默认从不修改防火墙"));
}
