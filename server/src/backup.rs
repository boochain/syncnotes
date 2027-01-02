//! Account backup and restore for the `syncnotes-backup-9` pack.
//!
//! This is not a v0.8 zip reader or writer. Attachment bytes live under
//! `files/{blob_id}` when the account has completed blobs. The optional
//! v0.8 importer is a separate module and is never used on startup.

use std::io::{Cursor, Read, Write};
use std::path::Path;

use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use zip::write::FileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

use crate::blobs;
use crate::error::ApiError;
use crate::protocol::{cursor_from_revision, Item, ServerMessage};
use crate::state::AppState;
use crate::storage::{Storage, User};
use crate::transport::now_ms;

pub const BACKUP_FORMAT: &str = "syncnotes-backup-9";
pub const BACKUP_FORMAT_VERSION: u32 = 1;
const PACK_DIR: &str = "syncnotes-backup-9";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct BackupManifest {
    pub format: String,
    pub format_version: u32,
    pub protocol: String,
    pub exported_at: i64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub user_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub username: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source: Option<String>,
    #[serde(default)]
    pub item_count: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
}

#[derive(Debug, Clone)]
pub struct BackupPack {
    pub manifest: BackupManifest,
    pub items: Vec<Item>,
    pub reads: Value,
    pub outbox: Value,
    /// Completed attachment bytes, keyed by `blob_id`.
    pub files: Vec<(String, Vec<u8>)>,
    pub files_note: String,
}

impl BackupPack {
    pub fn for_user(user: &User, items: Vec<Item>, source: &str) -> Self {
        let count = items.len() as u64;
        Self {
            manifest: BackupManifest {
                format: BACKUP_FORMAT.to_string(),
                format_version: BACKUP_FORMAT_VERSION,
                protocol: crate::protocol::PROTOCOL_NAME.to_string(),
                exported_at: now_ms(),
                user_id: Some(user.id.clone()),
                username: Some(user.username.clone()),
                source: Some(source.to_string()),
                item_count: count,
                note: None,
            },
            items,
            reads: json!([]),
            outbox: json!([]),
            files: Vec::new(),
            files_note: "files/{blob_id} 是附件原文（不加密）。文件名、MIME 与大小在 items.json。没有附件时这里只有本说明。\n".into(),
        }
    }
}

fn zip_err(e: impl std::fmt::Display) -> ApiError {
    ApiError::bad(format!("备份文件无法读写: {e}"))
}

fn io_err(e: impl std::fmt::Display) -> ApiError {
    ApiError::internal(format!("备份写入失败: {e}"))
}

fn start_file<W: Write + std::io::Seek>(
    zip: &mut ZipWriter<W>,
    name: &str,
    data: &[u8],
) -> Result<(), ApiError> {
    let options = FileOptions::default()
        .compression_method(CompressionMethod::Deflated)
        .unix_permissions(0o644);
    zip.start_file(name, options).map_err(zip_err)?;
    zip.write_all(data).map_err(io_err)?;
    Ok(())
}

pub fn encode_zip(pack: &BackupPack) -> Result<Vec<u8>, ApiError> {
    let mut cursor = Cursor::new(Vec::new());
    {
        let mut zip = ZipWriter::new(&mut cursor);
        let manifest = serde_json::to_vec_pretty(&pack.manifest)
            .map_err(|e| ApiError::internal(e.to_string()))?;
        let items =
            serde_json::to_vec_pretty(&pack.items).map_err(|e| ApiError::internal(e.to_string()))?;
        let reads =
            serde_json::to_vec_pretty(&pack.reads).map_err(|e| ApiError::internal(e.to_string()))?;
        let outbox = serde_json::to_vec_pretty(&pack.outbox)
            .map_err(|e| ApiError::internal(e.to_string()))?;
        start_file(&mut zip, &format!("{PACK_DIR}/manifest.json"), &manifest)?;
        start_file(&mut zip, &format!("{PACK_DIR}/items.json"), &items)?;
        start_file(&mut zip, &format!("{PACK_DIR}/reads.json"), &reads)?;
        start_file(&mut zip, &format!("{PACK_DIR}/outbox.json"), &outbox)?;
        start_file(
            &mut zip,
            &format!("{PACK_DIR}/files/README.txt"),
            pack.files_note.as_bytes(),
        )?;
        for (blob_id, bytes) in &pack.files {
            if !blobs::valid_id(blob_id) {
                continue;
            }
            start_file(&mut zip, &format!("{PACK_DIR}/files/{blob_id}"), bytes)?;
        }
        zip.finish().map_err(zip_err)?;
    }
    Ok(cursor.into_inner())
}

pub fn decode_zip(bytes: &[u8]) -> Result<BackupPack, ApiError> {
    let mut archive = ZipArchive::new(Cursor::new(bytes)).map_err(|_| {
        ApiError::bad("不是有效的备份压缩包（需要 syncnotes-backup-9）")
    })?;
    let names: Vec<String> = (0..archive.len())
        .filter_map(|i| archive.by_index(i).ok().map(|f| f.name().to_string()))
        .collect();
    let manifest_raw = names
        .iter()
        .find(|n| {
            let norm = n.replace('\\', "/");
            norm == "manifest.json" || norm.ends_with("/manifest.json")
        })
        .cloned()
        .ok_or_else(|| ApiError::bad("备份缺少 manifest.json"))?;
    let manifest_norm = manifest_raw.replace('\\', "/");
    let prefix = manifest_norm
        .strip_suffix("manifest.json")
        .unwrap_or("")
        .to_string();

    let manifest: BackupManifest = serde_json::from_slice(&read_entry(&mut archive, &manifest_raw)?)
        .map_err(|_| ApiError::bad("备份清单格式不正确"))?;
    if manifest.format != BACKUP_FORMAT {
        return Err(ApiError::bad(format!(
            "不支持的备份格式 {}（需要 {BACKUP_FORMAT}）",
            manifest.format
        )));
    }

    let find_norm = |target: &str| -> Option<String> {
        names
            .iter()
            .find(|n| n.replace('\\', "/") == target)
            .cloned()
    };
    let items_name = find_norm(&format!("{prefix}items.json"))
        .unwrap_or_else(|| format!("{prefix}items.json"));
    let items: Vec<Item> = serde_json::from_slice(&read_entry(&mut archive, &items_name)?)
        .map_err(|_| ApiError::bad("备份 items.json 格式不正确"))?;
    let reads_name = find_norm(&format!("{prefix}reads.json"))
        .unwrap_or_else(|| format!("{prefix}reads.json"));
    let outbox_name = find_norm(&format!("{prefix}outbox.json"))
        .unwrap_or_else(|| format!("{prefix}outbox.json"));
    let readme_name = find_norm(&format!("{prefix}files/README.txt"))
        .unwrap_or_else(|| format!("{prefix}files/README.txt"));
    let reads = read_json_or(&mut archive, &reads_name, json!([]))?;
    let outbox = read_json_or(&mut archive, &outbox_name, json!([]))?;
    let files_note = read_entry(&mut archive, &readme_name)
        .ok()
        .and_then(|b| String::from_utf8(b).ok())
        .unwrap_or_default();
    let mut files = Vec::new();
    for name in &names {
        let norm = name.replace('\\', "/");
        let Some(rest) = norm.strip_prefix(&format!("{prefix}files/")) else {
            continue;
        };
        if rest == "README.txt" || rest.contains('/') || !blobs::valid_id(rest) {
            continue;
        }
        if let Ok(bytes) = read_entry(&mut archive, name) {
            files.push((rest.to_string(), bytes));
        }
    }

    Ok(BackupPack {
        manifest,
        items,
        reads,
        outbox,
        files,
        files_note,
    })
}

const MAX_BACKUP_ENTRY_BYTES: u64 = 128 * 1024 * 1024;

fn read_entry<R: Read + std::io::Seek>(
    archive: &mut ZipArchive<R>,
    name: &str,
) -> Result<Vec<u8>, ApiError> {
    let file = archive
        .by_name(name)
        .map_err(|_| ApiError::bad(format!("备份缺少 {name}")))?;
    let mut buf = Vec::new();
    file.take(MAX_BACKUP_ENTRY_BYTES + 1)
        .read_to_end(&mut buf)
        .map_err(io_err)?;
    if buf.len() as u64 > MAX_BACKUP_ENTRY_BYTES {
        return Err(ApiError::bad(format!("备份内文件 {name} 超出安全大小上限")));
    }
    Ok(buf)
}

fn read_json_or<R: Read + std::io::Seek>(
    archive: &mut ZipArchive<R>,
    name: &str,
    fallback: Value,
) -> Result<Value, ApiError> {
    match read_entry(archive, name) {
        Ok(bytes) => Ok(serde_json::from_slice(&bytes).unwrap_or(fallback)),
        Err(_) => Ok(fallback),
    }
}

pub fn write_zip_file(path: &Path, pack: &BackupPack) -> Result<(), ApiError> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(io_err)?;
    }
    let bytes = encode_zip(pack)?;
    std::fs::write(path, bytes).map_err(io_err)
}

pub fn read_zip_file(path: &Path) -> Result<BackupPack, ApiError> {
    let bytes = std::fs::read(path).map_err(|_| ApiError::bad("无法读取备份文件"))?;
    decode_zip(&bytes)
}

pub fn pack_user(db: &Storage, data_dir: &Path, user: &User, source: &str) -> Result<BackupPack, ApiError> {
    let items = db.all_items(&user.id)?;
    let mut pack = BackupPack::for_user(user, items.clone(), source);
    let mut seen = std::collections::HashSet::new();
    for item in &items {
        for blob_id in blobs::blob_ids_in(&item.payload) {
            if !seen.insert(blob_id.clone()) {
                continue;
            }
            if let Some(bytes) = blobs::read_completed(data_dir, &user.id, &blob_id) {
                pack.files.push((blob_id, bytes));
            }
        }
    }
    if pack.files.is_empty() {
        pack.manifest.note = Some("本账号没有已完成的附件字节。".into());
    } else {
        pack.manifest.note = Some(format!("含 {} 个附件。", pack.files.len()));
    }
    Ok(pack)
}

pub fn suggested_filename(username: &str) -> String {
    format!("{BACKUP_FORMAT}-{username}.zip")
}

/// Write a safety copy of the current account, then replace items.
/// Password and user id are never taken from the backup.
pub fn restore_user(
    db: &Storage,
    data_dir: &Path,
    user: &User,
    pack: &BackupPack,
) -> Result<u64, ApiError> {
    let safety_dir = data_dir.join("safety");
    std::fs::create_dir_all(&safety_dir).map_err(io_err)?;
    let safety_name = format!(
        "pre-restore-{}-{}-{}.zip",
        user.username,
        user.id,
        now_ms()
    );
    let current = pack_user(db, data_dir, user, "pre-restore")?;
    write_zip_file(&safety_dir.join(safety_name), &current)?;
    for (blob_id, bytes) in &pack.files {
        let (filename, mime) = file_meta(&pack.items, blob_id);
        blobs::store_complete(db, data_dir, &user.id, blob_id, &filename, &mime, bytes)?;
    }
    let latest = db.replace_user_items(&user.id, &pack.items)?;
    db.enqueue_signal(&user.id, "resync")?;
    Ok(latest)
}

pub async fn announce_resync(state: &AppState, user_id: &str) {
    state
        .hub()
        .publish(
            user_id,
            ServerMessage::Resync {
                cursor: Some("r:0".into()),
            },
        )
        .await;
}

pub fn download(state: &AppState, authorization: Option<&str>) -> Result<Value, ApiError> {
    let access = crate::auth::require_user(state, authorization)?;
    let user = state
        .db()
        .user_by_id(&access.user_id)?
        .ok_or_else(|| ApiError::unauthorized("未登录"))?;
    let pack = pack_user(state.db(), &state.inner.data_dir, &user, "server")?;
    let bytes = encode_zip(&pack)?;
    Ok(json!({
        "format": BACKUP_FORMAT,
        "filename": suggested_filename(&user.username),
        "archive": B64.encode(bytes),
        "item_count": pack.items.len(),
    }))
}

pub fn restore_http(
    state: &AppState,
    authorization: Option<&str>,
    body: Value,
) -> Result<Value, ApiError> {
    let access = crate::auth::require_user(state, authorization)?;
    let user = state
        .db()
        .user_by_id(&access.user_id)?
        .ok_or_else(|| ApiError::unauthorized("未登录"))?;
    let archive = body
        .get("archive")
        .and_then(|v| v.as_str())
        .ok_or_else(|| ApiError::bad("请上传 syncnotes-backup-9 备份（archive）"))?;
    let bytes = B64
        .decode(archive.trim())
        .map_err(|_| ApiError::bad("备份内容不是有效的 Base64"))?;
    let pack = decode_zip(&bytes)?;
    let latest = restore_user(state.db(), &state.inner.data_dir, &user, &pack)?;
    // Best-effort in-process notify; admin CLI also writes a resync signal.
    if let Ok(handle) = tokio::runtime::Handle::try_current() {
        let state = state.clone();
        let user_id = user.id.clone();
        handle.spawn(async move {
            announce_resync(&state, &user_id).await;
        });
    }
    Ok(json!({
        "ok": true,
        "cursor": cursor_from_revision(latest),
        "item_count": pack.items.len(),
    }))
}

fn file_meta(items: &[Item], blob_id: &str) -> (String, String) {
    for item in items {
        if blobs::blob_id_of(&item.payload).as_deref() != Some(blob_id) {
            continue;
        }
        let filename = item
            .payload
            .get("filename")
            .or_else(|| item.payload.get("name"))
            .or_else(|| item.payload.get("title"))
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .unwrap_or(blob_id);
        let mime = item
            .payload
            .get("mime")
            .and_then(|v| v.as_str())
            .unwrap_or("application/octet-stream");
        return (filename.to_string(), mime.to_string());
    }
    (blob_id.to_string(), "application/octet-stream".into())
}

/// Auto-purge expired trash, drop attachment bytes that are no longer live,
/// and fan out queued `resync` signals.
pub async fn run_maintenance(state: &AppState) {
    let days = state.config().trash_retention_days;
    let now = now_ms();
    match state.db().purge_expired_trash(days, now) {
        Ok(purged) => {
            for (user_id, item) in purged {
                state
                    .hub()
                    .publish(user_id.as_str(), ServerMessage::Apply { item })
                    .await;
            }
        }
        Err(e) => tracing::warn!("自动清理回收站失败: {e}"),
    }
    if let Err(e) = blobs::reap(state, now) {
        tracing::warn!("清理附件字节失败: {e}");
    }
    if let Err(e) = state.db().prune_expired_tokens(now) {
        tracing::warn!("清理过期令牌失败: {e}");
    }
    match state.db().take_signals("resync") {
        Ok(users) => {
            for user_id in users {
                announce_resync(state, &user_id).await;
            }
        }
        Err(e) => tracing::warn!("读取同步信号失败: {e}"),
    }
}

pub fn spawn_maintenance(state: AppState) {
    tokio::spawn(async move {
        run_maintenance(&state).await;
        let mut tick = tokio::time::interval(std::time::Duration::from_secs(60));
        // The first tick completes immediately; we already ran once.
        tick.tick().await;
        loop {
            tick.tick().await;
            run_maintenance(&state).await;
        }
    });
}
