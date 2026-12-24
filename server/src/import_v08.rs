//! Opt-in conversion of a v0.8 `syncnotes-export` zip into v0.9 items.
//!
//! This does not open a v0.8 data directory and is not called at startup.
//! New backups stay `syncnotes-backup-9` and are not written for 0.8.

use std::io::{Cursor, Read};

use serde_json::{json, Value};
use zip::ZipArchive;

use crate::auth;
use crate::backup::{self, restore_user, BackupPack};
use crate::blobs;
use crate::error::ApiError;
use crate::protocol::{Item, Lifecycle};
use crate::state::AppState;

const MAX_ENTRIES: usize = 100_000;

pub fn import_http(state: &AppState, authorization: Option<&str>, body: Value) -> Result<Value, ApiError> {
    let access = auth::require_user(state, authorization)?;
    let user = state
        .db()
        .user_by_id(&access.user_id)?
        .ok_or_else(|| ApiError::unauthorized("未登录"))?;
    let archive = body
        .get("archive")
        .and_then(|v| v.as_str())
        .ok_or_else(|| ApiError::bad("请上传 v0.8 备份 zip（archive）"))?;
    use base64::engine::general_purpose::STANDARD as B64;
    use base64::Engine;
    let bytes = B64
        .decode(archive.trim())
        .map_err(|_| ApiError::bad("备份内容不是有效的 Base64"))?;
    let pack = convert_zip(&bytes)?;
    let latest = restore_user(state.db(), &state.inner.data_dir, &user, &pack)?;
    if let Ok(handle) = tokio::runtime::Handle::try_current() {
        let state = state.clone();
        let user_id = user.id.clone();
        handle.spawn(async move {
            backup::announce_resync(&state, &user_id).await;
        });
    }
    Ok(json!({
        "ok": true,
        "cursor": crate::protocol::cursor_from_revision(latest),
        "item_count": pack.items.len(),
        "file_count": pack.files.len(),
    }))
}

pub fn convert_zip(bytes: &[u8]) -> Result<BackupPack, ApiError> {
    if bytes.starts_with(b"SQLite format 3") {
        return Err(ApiError::bad("这是数据库文件，不是 v0.8 备份 zip。v0.9 不会打开 v0.8 数据目录"));
    }
    let mut archive = ZipArchive::new(Cursor::new(bytes))
        .map_err(|_| ApiError::bad("不是有效的 zip（需要 v0.8 的 syncnotes-export）"))?;
    if archive.len() > MAX_ENTRIES {
        return Err(ApiError::bad("备份文件条目过多"));
    }
    let names: Vec<String> = (0..archive.len())
        .filter_map(|i| archive.by_index(i).ok().map(|f| f.name().to_string()))
        .collect();
    for name in &names {
        if name.split('/').any(|p| p == "..") {
            return Err(ApiError::bad("备份包含非法路径"));
        }
    }
    let manifest_name = names
        .iter()
        .find(|n| n.as_str() == "manifest.json" || n.ends_with("/manifest.json"))
        .cloned()
        .ok_or_else(|| ApiError::bad("备份缺少 manifest.json"))?;
    let manifest: Value = serde_json::from_slice(&read_named(&mut archive, &manifest_name)?)
        .map_err(|_| ApiError::bad("manifest.json 不是有效的 JSON"))?;
    let format = manifest.get("format").and_then(|v| v.as_str()).unwrap_or("");
    if format == backup::BACKUP_FORMAT {
        return Err(ApiError::bad("这是 v0.9 备份，请使用恢复而不是导入 0.8"));
    }
    if format != "syncnotes-export" && format != "syncnotes-backup" {
        return Err(ApiError::bad(format!(
            "无法识别的备份格式（需要 syncnotes-export，实际是 {format}）"
        )));
    }
    let blocks_name = names
        .iter()
        .find(|n| n.as_str() == "blocks.json" || n.ends_with("/blocks.json"))
        .cloned()
        .ok_or_else(|| ApiError::bad("备份缺少 blocks.json"))?;
    let blocks: Vec<Value> = serde_json::from_slice(&read_named(&mut archive, &blocks_name)?)
        .map_err(|_| ApiError::bad("blocks.json 不是有效的 JSON 数组"))?;

    let mut items = Vec::with_capacity(blocks.len());
    let mut file_ids: Vec<(String, String)> = Vec::new();
    let mut seen = std::collections::HashSet::new();
    for block in blocks {
        let id = block.get("id").and_then(|v| v.as_str()).unwrap_or("").to_string();
        if !blobs::valid_id(&id) {
            return Err(ApiError::bad(format!("块 id 非法: {id}")));
        }
        if !seen.insert(id.clone()) {
            return Err(ApiError::bad(format!("blocks.json 中有重复的块 id: {id}")));
        }
        let kind = block.get("kind").and_then(|v| v.as_str()).unwrap_or("");
        let kind = if kind.is_empty() { "note" } else { kind };
        let title = block.get("title").and_then(|v| v.as_str()).unwrap_or("");
        let mut payload = block.get("payload").cloned().unwrap_or_else(|| json!({}));
        if !payload.is_object() {
            payload = json!({});
        }
        if payload.get("title").and_then(|v| v.as_str()).unwrap_or("").is_empty() && !title.is_empty() {
            payload["title"] = json!(title);
        }
        let deleted = block.get("deleted").and_then(|v| v.as_bool()).unwrap_or(false);
        let deleted_at = block.get("deleted_at").filter(|v| !v.is_null());
        let lifecycle = if deleted {
            Lifecycle::Purged
        } else if deleted_at.is_some() {
            Lifecycle::Trashed
        } else {
            Lifecycle::Active
        };
        if kind == "file" {
            let fid = payload
                .get("file_id")
                .and_then(|v| v.as_str())
                .filter(|s| blobs::valid_id(s))
                .map(|s| s.to_string());
            if let Some(fid) = fid {
                let name = payload
                    .get("filename")
                    .or_else(|| payload.get("name"))
                    .and_then(|v| v.as_str())
                    .filter(|s| !s.is_empty())
                    .map(|s| s.to_string())
                    .unwrap_or_else(|| if title.is_empty() { fid.clone() } else { title.to_string() });
                payload["blob_id"] = json!(fid);
                payload["filename"] = json!(name);
                file_ids.push((fid, id.clone()));
            }
        }
        if let Some(mode) = block.get("viewed_mode") {
            payload.as_object_mut().unwrap().entry("viewed_mode".to_string()).or_insert(mode.clone());
        }
        if let Some(viewed) = block.get("viewed_global") {
            payload.as_object_mut().unwrap().entry("viewed_global".to_string()).or_insert(viewed.clone());
        }
        let parent = block
            .get("parent_id")
            .and_then(|v| v.as_str())
            .filter(|s| blobs::valid_id(s))
            .map(|s| s.to_string());
        let created_at = block.get("created_at").and_then(|v| v.as_i64()).unwrap_or(0);
        let updated_at = block.get("updated_at").and_then(|v| v.as_i64()).unwrap_or(created_at);
        items.push(Item {
            id,
            item_type: kind.to_string(),
            parent_id: parent,
            revision: 0,
            lifecycle,
            payload,
            last_mutation_id: None,
            updated_at,
            created_at,
        });
    }

    let mut files = Vec::new();
    let mut loaded = std::collections::HashSet::new();
    for (fid, block_id) in &file_ids {
        if !loaded.insert(fid.clone()) {
            continue;
        }
        let block = items.iter().find(|i| i.id == *block_id);
        let display = block
            .and_then(|i| i.payload.get("filename").and_then(|v| v.as_str()))
            .unwrap_or(fid);
        let entry = locate_file(&names, fid, display);
        let Some(entry) = entry else {
            continue;
        };
        let bytes = read_named(&mut archive, &entry)?;
        if bytes.len() as u64 > blobs::MAX_FILE_BYTES {
            return Err(ApiError::bad(format!("附件 {fid} 超过 4 GB 上限")));
        }
        files.push((fid.clone(), bytes));
    }

    let mut pack = BackupPack::for_user(
        &crate::storage::User {
            id: String::new(),
            username: manifest
                .get("username")
                .and_then(|v| v.as_str())
                .unwrap_or("import")
                .to_string(),
            password_hash: String::new(),
            recovery_hash: None,
            must_change_password: false,
        },
        items,
        "v08-import",
    );
    pack.manifest.user_id = None;
    pack.manifest.note = Some(format!(
        "由 v0.8 {format} 导入，已转换成 {}。不会写回 0.8 数据库。",
        backup::BACKUP_FORMAT
    ));
    pack.files = files;
    pack.files_note = "files/{blob_id} 来自 v0.8 备份中的附件。\n".into();
    Ok(pack)
}

fn file_tail_owned(name: &str) -> Option<String> {
    let norm = name.replace('\\', "/");
    let rest = norm
        .strip_prefix("files/")
        .map(str::to_string)
        .or_else(|| {
            norm.find("/files/")
                .map(|idx| norm[idx + "/files/".len()..].to_string())
        })?;
    if rest.is_empty() || rest.contains('/') {
        None
    } else {
        Some(rest)
    }
}

fn locate_file(names: &[String], fid: &str, display: &str) -> Option<String> {
    let short = &fid[..fid.len().min(8)];
    let exact = format!("{short}-{}", safe_name(display));
    let prefix = format!("{short}-");
    let mut prefix_hit = None;
    let mut direct_hit = None;
    let mut exact_hit = None;
    for name in names {
        let Some(tail) = file_tail_owned(name) else {
            continue;
        };
        if tail == exact {
            exact_hit = Some(name.clone());
        } else if tail == fid {
            direct_hit = Some(name.clone());
        } else if tail.starts_with(&prefix) && prefix_hit.is_none() {
            prefix_hit = Some(name.clone());
        }
    }
    exact_hit.or(direct_hit).or(prefix_hit)
}

fn safe_name(s: &str) -> String {
    let n: String = s
        .chars()
        .map(|c| match c {
            '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|' => '_',
            c if c.is_control() => '_',
            c => c,
        })
        .collect();
    let n = n.trim().trim_matches('.').chars().take(80).collect::<String>();
    if n.is_empty() {
        "untitled".into()
    } else {
        n
    }
}

fn read_named<R: Read + std::io::Seek>(archive: &mut ZipArchive<R>, name: &str) -> Result<Vec<u8>, ApiError> {
    if let Ok(bytes) = read_one(archive, name) {
        return Ok(bytes);
    }
    read_one(archive, name.trim_start_matches('/'))
        .map_err(|_| ApiError::bad(format!("备份缺少 {name}")))
}

fn read_one<R: Read + std::io::Seek>(archive: &mut ZipArchive<R>, name: &str) -> Result<Vec<u8>, ()> {
    let mut file = archive.by_name(name).map_err(|_| ())?;
    if file.enclosed_name().is_none() {
        return Err(());
    }
    let mut buf = Vec::new();
    file.read_to_end(&mut buf).map_err(|_| ())?;
    Ok(buf)
}

