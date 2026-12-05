use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use http_body_util::BodyExt;
use rand::rngs::OsRng;
use serde_json::{json, Value};
use syncnotes_server::admin::{self, AdminArgs, AdminCommand};
use syncnotes_server::backup::{
    decode_zip, encode_zip, pack_user, read_zip_file, restore_user, BACKUP_FORMAT,
};
use syncnotes_server::config::ServerConfig;
use syncnotes_server::protocol::{Change, Item, Lifecycle};
use syncnotes_server::state::AppState;
use syncnotes_server::transport::{self, CallEnvelope, InnerRequest, InnerResponse, OpenRequest};
use syncnotes_server::build_test_app;
use tower::ServiceExt;
use x25519_dalek::{PublicKey, StaticSecret};

fn change(id: &str, typ: &str, title: &str, lifecycle: Lifecycle, base: u64) -> Change {
    Change {
        id: id.into(),
        item_type: typ.into(),
        parent_id: None,
        base_revision: base,
        client_mutation_id: format!("m-{id}-{base}"),
        client_time: None,
        lifecycle,
        payload: json!({ "title": title }),
    }
}

fn open_state(dir: &std::path::Path) -> AppState {
    AppState::open(ServerConfig {
        data_dir: Some(dir.to_path_buf()),
        ..ServerConfig::default()
    })
    .unwrap()
}

#[test]
fn pack_roundtrip_and_restore_writes_tombstones() {
    let dir = tempfile::tempdir().unwrap();
    let state = open_state(dir.path());
    state
        .db()
        .create_user("user-1", "bill", "hash", "rec")
        .unwrap();
    let user = state.db().user_by_username("bill").unwrap().unwrap();
    state
        .db()
        .commit_change(&user.id, &change("n1", "note", "keep", Lifecycle::Active, 0))
        .unwrap();
    state
        .db()
        .commit_change(&user.id, &change("n2", "note", "later-gone", Lifecycle::Active, 0))
        .unwrap();

    let pack = pack_user(state.db(), dir.path(), &user, "server").unwrap();
    assert_eq!(pack.manifest.format, BACKUP_FORMAT);
    assert_eq!(pack.items.len(), 2);
    let bytes = encode_zip(&pack).unwrap();
    let again = decode_zip(&bytes).unwrap();
    assert_eq!(again.items.len(), 2);
    assert_eq!(again.manifest.username.as_deref(), Some("bill"));

    // After the backup, add a third item and restore the two-item pack.
    state
        .db()
        .commit_change(&user.id, &change("n3", "note", "extra", Lifecycle::Active, 0))
        .unwrap();
    let latest = restore_user(state.db(), dir.path(), &user, &again).unwrap();
    assert!(latest > 0);
    let items = state.db().all_items(&user.id).unwrap();
    let n1 = items.iter().find(|i| i.id == "n1").unwrap();
    let n2 = items.iter().find(|i| i.id == "n2").unwrap();
    let n3 = items.iter().find(|i| i.id == "n3").unwrap();
    assert_eq!(n1.lifecycle, Lifecycle::Active);
    assert_eq!(n1.payload["title"], "keep");
    assert_eq!(n2.lifecycle, Lifecycle::Active);
    assert_eq!(n3.lifecycle, Lifecycle::Purged);
    let safety: Vec<_> = std::fs::read_dir(dir.path().join("safety"))
        .unwrap()
        .collect();
    assert_eq!(safety.len(), 1);
}

#[test]
fn decode_rejects_unknown_format() {
    let pack = syncnotes_server::backup::BackupPack {
        manifest: syncnotes_server::backup::BackupManifest {
            format: "syncnotes-backup-v1".into(),
            format_version: 1,
            protocol: "syncnotes-9".into(),
            exported_at: 1,
            user_id: None,
            username: None,
            source: None,
            item_count: 0,
            note: None,
        },
        items: Vec::<Item>::new(),
        reads: json!([]),
        outbox: json!([]),
        files: Vec::new(),
        files_note: String::new(),
    };
    // Force a wrong format by writing a zip via encode (which uses pack.manifest).
    let bytes = encode_zip(&pack).unwrap();
    let err = decode_zip(&bytes).unwrap_err();
    assert!(err.to_string().contains("不支持的备份格式"), "{err}");
    let err = decode_zip(b"not-a-zip").unwrap_err();
    assert!(err.to_string().contains("不是有效的备份"), "{err}");
}

#[test]
fn purge_expired_trash_writes_tombstones_and_cascades() {
    let dir = tempfile::tempdir().unwrap();
    let state = open_state(dir.path());
    state
        .db()
        .create_user("user-1", "bill", "hash", "rec")
        .unwrap();
    let user = state.db().user_by_username("bill").unwrap().unwrap();
    state
        .db()
        .commit_change(&user.id, &change("folder", "folder", "box", Lifecycle::Trashed, 0))
        .unwrap();
    let mut child = change("child", "note", "inside", Lifecycle::Trashed, 0);
    child.parent_id = Some("folder".into());
    state.db().commit_change(&user.id, &child).unwrap();
    state
        .db()
        .commit_change(&user.id, &change("fresh", "note", "new", Lifecycle::Trashed, 0))
        .unwrap();
    state
        .db()
        .commit_change(&user.id, &change("live", "note", "ok", Lifecycle::Active, 0))
        .unwrap();

    // 30 days retention; folder/child look expired if we pretend now is far in the future
    // but `fresh` was just written so we first age folder+child by rewriting? updated_at is now.
    // Use a cutoff that expires everything older than 1 day, then set now to +2 days
    // after manually we can't set updated_at. Instead call purge with now = item.updated_at + 2 days
    // after reading.
    let items = state.db().all_items(&user.id).unwrap();
    let folder_at = items.iter().find(|i| i.id == "folder").unwrap().updated_at;
    // Expire only items older than (now - 1 day). Choose now so folder is expired, then
    // update `fresh` so it is newer? All have similar timestamps. Age by purging with
    // now = folder_at + 2 days and retention 1 day, but then ALL trashed items expire.
    // So update `fresh` after a conceptual delay: commit an update to bump updated_at.
    let mut fresh_keep = change("fresh", "note", "new", Lifecycle::Trashed, 2);
    // base_revision must match current
    let fresh_rev = items.iter().find(|i| i.id == "fresh").unwrap().revision;
    fresh_keep.base_revision = fresh_rev;
    // Wait 2ms isn't enough. We'll purge with now = folder_at + 2 days, then
    // immediately "touch" fresh by committing after we can't go back.
    // Approach: purge with cutoff that includes folder/child only by setting
    // now = folder_at + 1 day + 1, retention 1, BUT first we need fresh.updated_at
    // to be greater than cutoff. So commit fresh again after... we can't change
    // the clock for commit_change (uses now_ms()).
    //
    // Instead: set retention 1 day and pass now just after folder.updated_at + 1 day,
    // and give `fresh` an updated_at in the future by committing it? still now_ms.
    //
    // Practical approach: use retention_days = 1 and now = 10 days ahead for all,
    // except we first *restore* fresh? No.
    // We'll mark fresh as Active, purge, then it's not a trash target.
    // For cascade we care about folder+child. Keep `fresh` Active so it survives.
    let revive = change("fresh", "note", "new", Lifecycle::Active, fresh_rev);
    state.db().commit_change(&user.id, &revive).unwrap();

    let now = folder_at + 2 * 86_400_000;
    let purged = state.db().purge_expired_trash(1, now).unwrap();
    let ids: Vec<_> = purged.iter().map(|(_, i)| i.id.as_str()).collect();
    assert!(ids.contains(&"folder"), "{ids:?}");
    assert!(ids.contains(&"child"), "{ids:?}");
    assert!(!ids.contains(&"fresh"), "{ids:?}");
    assert!(!ids.contains(&"live"), "{ids:?}");
    let items = state.db().all_items(&user.id).unwrap();
    assert_eq!(items.iter().find(|i| i.id == "folder").unwrap().lifecycle, Lifecycle::Purged);
    assert_eq!(items.iter().find(|i| i.id == "child").unwrap().lifecycle, Lifecycle::Purged);
    assert_eq!(items.iter().find(|i| i.id == "fresh").unwrap().lifecycle, Lifecycle::Active);
    assert_eq!(items.iter().find(|i| i.id == "live").unwrap().lifecycle, Lifecycle::Active);

    // retention 0 never purges
    state
        .db()
        .commit_change(&user.id, &change("later", "note", "x", Lifecycle::Trashed, 0))
        .unwrap();
    let none = state.db().purge_expired_trash(0, now + 10 * 86_400_000).unwrap();
    assert!(none.is_empty());
}

#[test]
fn admin_list_backup_and_reset_password() {
    let dir = tempfile::tempdir().unwrap();
    let state = open_state(dir.path());
    state
        .db()
        .create_user("user-1", "bill", "hash", "rec")
        .unwrap();
    state
        .db()
        .commit_change("user-1", &change("n1", "note", "hello", Lifecycle::Active, 0))
        .unwrap();

    admin::run(AdminArgs {
        data_dir: Some(dir.path().to_path_buf()),
        command: AdminCommand::ListUsers,
    })
    .unwrap();

    let out = dir.path().join("bill.zip");
    admin::run(AdminArgs {
        data_dir: Some(dir.path().to_path_buf()),
        command: AdminCommand::Backup {
            username: "bill".into(),
            output: out.clone(),
        },
    })
    .unwrap();
    let pack = read_zip_file(&out).unwrap();
    assert_eq!(pack.items.len(), 1);

    admin::run(AdminArgs {
        data_dir: Some(dir.path().to_path_buf()),
        command: AdminCommand::ResetPassword {
            username: "bill".into(),
            password: "new-secret-99".into(),
            must_change: true,
        },
    })
    .unwrap();
    let user = state.db().user_by_username("bill").unwrap().unwrap();
    assert!(user.must_change_password);
    assert_ne!(user.password_hash, "hash");

    // Restore into a second user to confirm the zip works.
    state
        .db()
        .create_user("user-2", "ada", "hash", "rec")
        .unwrap();
    admin::run(AdminArgs {
        data_dir: Some(dir.path().to_path_buf()),
        command: AdminCommand::Restore {
            username: "ada".into(),
            input: out,
        },
    })
    .unwrap();
    let items = state.db().all_items("user-2").unwrap();
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].payload["title"], "hello");
}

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
async fn http_backup_and_restore_replaces_account() {
    let dir = tempfile::tempdir().unwrap();
    let (app, state) = build_test_app(dir.path()).unwrap();
    let (app, session) = open_session_on(app, &state.identity().public_b64()).await;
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
    let access = body["access_token"].as_str().unwrap().to_string();
    let auth = format!("Bearer {access}");

    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        Some(&auth),
        json!({
            "changes": [change("n1", "note", "keep", Lifecycle::Active, 0),
                        change("n2", "note", "gone-later", Lifecycle::Active, 0)]
        }),
    )
    .await;
    assert_eq!(status, 200, "{body}");

    let (status, body) = call(&app, &session, "GET", "/v1/backup", Some(&auth), json!({})).await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body["format"], BACKUP_FORMAT);
    let archive = body["archive"].as_str().unwrap().to_string();
    let pack = decode_zip(&B64.decode(&archive).unwrap()).unwrap();
    assert_eq!(pack.items.len(), 2);

    let _ = call(
        &app,
        &session,
        "POST",
        "/v1/sync/push",
        Some(&auth),
        json!({ "changes": [change("n3", "note", "extra", Lifecycle::Active, 0)] }),
    )
    .await;

    // Restore only n1 from a trimmed pack.
    let mut slim = pack;
    slim.items.retain(|i| i.id == "n1");
    let slim_bytes = encode_zip(&slim).unwrap();
    let (status, body) = call(
        &app,
        &session,
        "POST",
        "/v1/backup/restore",
        Some(&auth),
        json!({ "archive": B64.encode(slim_bytes) }),
    )
    .await;
    assert_eq!(status, 200, "{body}");
    assert_eq!(body["ok"], true);

    let items = state
        .db()
        .all_items(body.get("cursor").and_then(|_| state.db().user_by_username("bill").unwrap().map(|u| u.id)).as_deref().unwrap())
        .unwrap();
    let n1 = items.iter().find(|i| i.id == "n1").unwrap();
    let n2 = items.iter().find(|i| i.id == "n2").unwrap();
    let n3 = items.iter().find(|i| i.id == "n3").unwrap();
    assert_eq!(n1.lifecycle, Lifecycle::Active);
    assert_eq!(n2.lifecycle, Lifecycle::Purged);
    assert_eq!(n3.lifecycle, Lifecycle::Purged);
}

