//! Automatic, read-only, idempotent migration of a legacy v0.8 data directory
//! (`syncnotes.db` + `files/` or `syncnotes-files/`) into v0.9 storage.
//!
//! - Preserves user accounts, usernames, Argon2 password hashes, recovery code
//!   hashes, and `must_change_password` flags so users sign in seamlessly with
//!   their existing v0.8 credentials.
//! - Converts v0.8 blocks (messages, notes, pages, rich child blocks, tasks,
//!   calendar events, folders, files, and trashed items) into v0.9 items while
//!   preserving original `created_at` and `updated_at` timestamps.
//! - Streams binary attachments into v0.9 `blobs/` without modifying the legacy
//!   v0.8 database or files on disk.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::time::Duration;

use rusqlite::{Connection, OpenFlags};
use serde_json::{json, Value};
use uuid::Uuid;

use crate::blobs;
use crate::protocol::{Item, Lifecycle};
use crate::storage::Storage;

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct V08MigrationSummary {
    pub source_dir: PathBuf,
    pub migrated_users: usize,
    pub skipped_users: usize,
    pub migrated_items: usize,
    pub migrated_blobs: usize,
    pub missing_blobs: usize,
}

#[derive(Debug)]
struct V08UserRow {
    id: String,
    username: String,
    password_hash: String,
    recovery_hash: Option<String>,
    must_change_password: bool,
    created_at: i64,
}

#[derive(Debug)]
struct V08BlockRow {
    id: String,
    kind: String,
    title: String,
    payload_raw: String,
    parent_id: Option<String>,
    viewed_mode: String,
    viewed_global: bool,
    created_at: i64,
    updated_at: i64,
    deleted: bool,
    deleted_at: Option<i64>,
    seq: i64,
}

/// Automatically discover a legacy v0.8 directory adjacent to `v09_data_dir`:
/// - `<v09_data_dir>/v08-legacy`
/// - `/var/lib/syncnotes` alongside `/var/lib/syncnotes-9`
/// - `~/.local/share/syncnotes` alongside `~/.local/share/syncnotes-9`
/// - `%ProgramData%\SyncNotes` alongside `%ProgramData%\SyncNotes9`
/// - `syncnotes-data` alongside `syncnotes-9-data`
pub fn discover_v08_dir(v09_data_dir: &Path) -> Option<PathBuf> {
    let mut candidates = vec![v09_data_dir.join("v08-legacy")];

    if let (Some(parent), Some(name)) = (
        v09_data_dir.parent(),
        v09_data_dir.file_name().and_then(|n| n.to_str()),
    ) {
        if let Some(stem) = name.strip_suffix("-9-data") {
            candidates.push(parent.join(format!("{stem}-data")));
        } else if let Some(stem) = name.strip_suffix("-9") {
            if !stem.is_empty() {
                candidates.push(parent.join(stem));
            }
        } else if let Some(stem) = name.strip_suffix('9') {
            if !stem.is_empty() {
                candidates.push(parent.join(stem));
            }
        }
    }

    let v09_canon = std::fs::canonicalize(v09_data_dir).ok();
    for dir in candidates {
        if !dir.join("syncnotes.db").is_file() {
            continue;
        }
        if let (Some(a), Ok(b)) = (&v09_canon, std::fs::canonicalize(&dir)) {
            if a == &b {
                continue;
            }
        }
        return Some(dir);
    }
    None
}

pub fn migrate_from_dir(
    db: &Storage,
    v09_data_dir: &Path,
    v08_dir: &Path,
) -> Result<V08MigrationSummary, String> {
    let db_path = if v08_dir.is_file() {
        v08_dir.to_path_buf()
    } else {
        v08_dir.join("syncnotes.db")
    };
    let root_dir = if v08_dir.is_file() {
        v08_dir
            .parent()
            .unwrap_or_else(|| Path::new("."))
            .to_path_buf()
    } else {
        v08_dir.to_path_buf()
    };

    if !db_path.is_file() {
        return Err(format!("找不到 v0.8 数据库: {}", db_path.display()));
    }

    let conn = Connection::open_with_flags(
        &db_path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )
    .map_err(|e| format!("无法只读打开 v0.8 数据库 {}: {e}", db_path.display()))?;
    let _ = conn.busy_timeout(Duration::from_secs(5));

    let tables = list_tables(&conn).map_err(|e| format!("读取数据库表结构失败: {e}"))?;
    if tables.contains("revisions") || !tables.contains("users") || !tables.contains("blocks") {
        return Err(format!(
            "{} 不是 v0.8 数据库（缺少 blocks/users 或已是 v0.9 库）",
            db_path.display()
        ));
    }

    let users = load_v08_users(&conn).map_err(|e| format!("读取 v0.8 用户表失败: {e}"))?;
    let has_deleted_at = table_columns(&conn, "blocks")
        .map(|cols| cols.contains("deleted_at"))
        .unwrap_or(false);

    let mut summary = V08MigrationSummary {
        source_dir: root_dir.clone(),
        ..V08MigrationSummary::default()
    };

    for u in users {
        if db
            .is_v08_user_migrated(&u.id)
            .map_err(|e| e.to_string())?
        {
            summary.skipped_users += 1;
            continue;
        }

        let username = u.username.trim();
        if username.is_empty() {
            summary.skipped_users += 1;
            continue;
        }

        let v09_user_id = match db.user_by_username(username).map_err(|e| e.to_string())? {
            Some(existing) => existing.id,
            None => {
                let candidate_id = if blobs::valid_id(&u.id) && db.user_by_id(&u.id).map_err(|e| e.to_string())?.is_none() {
                    u.id.clone()
                } else {
                    Uuid::new_v4().to_string()
                };
                db.insert_migrated_user(
                    &candidate_id,
                    username,
                    &u.password_hash,
                    u.recovery_hash.as_deref(),
                    u.must_change_password,
                    u.created_at,
                )
                .map_err(|e| format!("迁移账号 {username} 失败: {e}"))?;
                candidate_id
            }
        };

        let raw_blocks = load_v08_blocks(&conn, &u.id, has_deleted_at)
            .map_err(|e| format!("读取用户 {username} 的 v0.8 数据块失败: {e}"))?;
        let (items, file_refs) = convert_v08_blocks(raw_blocks);

        let user_files_dirs = candidate_user_file_dirs(&root_dir, &u.id);
        let mut migrated_blobs = 0usize;
        let mut seen_blobs = HashSet::new();
        for (fid, filename, mime) in file_refs {
            if !seen_blobs.insert(fid.clone()) {
                continue;
            }
            if let Some(src_file) = locate_v08_blob(&user_files_dirs, &fid) {
                match blobs::store_complete_from_file(
                    db,
                    v09_data_dir,
                    &v09_user_id,
                    &fid,
                    &filename,
                    &mime,
                    &src_file,
                ) {
                    Ok(_) => migrated_blobs += 1,
                    Err(e) => {
                        tracing::warn!("迁移附件 {fid} ({filename}) 失败: {e}");
                        summary.missing_blobs += 1;
                    }
                }
            } else {
                summary.missing_blobs += 1;
            }
        }

        let (inserted, _) = db
            .merge_migrated_items(&v09_user_id, &items)
            .map_err(|e| format!("写入用户 {username} 的迁移条目失败: {e}"))?;
        db.record_v08_migration(&u.id, &v09_user_id, username, inserted, migrated_blobs)
            .map_err(|e| e.to_string())?;
        if inserted > 0 {
            let _ = db.enqueue_signal(&v09_user_id, "resync");
        }
        summary.migrated_users += 1;
        summary.migrated_items += inserted;
        summary.migrated_blobs += migrated_blobs;
    }

    Ok(summary)
}

fn list_tables(conn: &Connection) -> rusqlite::Result<HashSet<String>> {
    let mut stmt = conn.prepare("SELECT name FROM sqlite_master WHERE type = 'table'")?;
    let rows = stmt
        .query_map([], |r| r.get::<_, String>(0))?
        .collect::<rusqlite::Result<HashSet<_>>>()?;
    Ok(rows)
}

fn table_columns(conn: &Connection, table: &str) -> rusqlite::Result<HashSet<String>> {
    let sql = format!("PRAGMA table_info({table})");
    let mut stmt = conn.prepare(&sql)?;
    let cols = stmt
        .query_map([], |r| r.get::<_, String>(1))?
        .collect::<rusqlite::Result<HashSet<_>>>()?;
    Ok(cols)
}

fn load_v08_users(conn: &Connection) -> rusqlite::Result<Vec<V08UserRow>> {
    let cols = table_columns(conn, "users")?;
    let rec_expr = if cols.contains("recovery_hash") {
        "recovery_hash"
    } else {
        "NULL"
    };
    let must_expr = if cols.contains("must_change_password") {
        "COALESCE(must_change_password, 0)"
    } else {
        "0"
    };
    let created_expr = if cols.contains("created_at") {
        "COALESCE(created_at, 0)"
    } else {
        "0"
    };
    let sql = format!(
        "SELECT id, username, password_hash, {rec_expr}, {must_expr}, {created_expr}
         FROM users ORDER BY created_at ASC, username ASC"
    );
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt
        .query_map([], |r| {
            let rec: Option<String> = r.get(3)?;
            Ok(V08UserRow {
                id: r.get(0)?,
                username: r.get(1)?,
                password_hash: r.get(2)?,
                recovery_hash: rec.filter(|s| !s.is_empty()),
                must_change_password: r.get::<_, i64>(4)? != 0,
                created_at: r.get(5)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

fn load_v08_blocks(
    conn: &Connection,
    user_id: &str,
    has_deleted_at: bool,
) -> rusqlite::Result<Vec<V08BlockRow>> {
    let del_at_expr = if has_deleted_at { "deleted_at" } else { "NULL" };
    let sql = format!(
        "SELECT id, kind, title, payload, parent_id, viewed_mode, viewed_global,
                created_at, updated_at, deleted, {del_at_expr}, seq
         FROM blocks WHERE user_id = ?1 ORDER BY seq ASC"
    );
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt
        .query_map([user_id], |r| {
            Ok(V08BlockRow {
                id: r.get(0)?,
                kind: r.get(1)?,
                title: r.get(2)?,
                payload_raw: r.get(3)?,
                parent_id: r.get(4)?,
                viewed_mode: r.get(5)?,
                viewed_global: r.get::<_, i64>(6)? != 0,
                created_at: r.get(7)?,
                updated_at: r.get(8)?,
                deleted: r.get::<_, i64>(9)? != 0,
                deleted_at: r.get(10)?,
                seq: r.get(11)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(rows)
}

fn is_rich_block_subtype(raw: &str) -> bool {
    matches!(
        raw,
        "paragraph"
            | "p"
            | "h1"
            | "h2"
            | "h3"
            | "heading1"
            | "heading2"
            | "heading3"
            | "bullet"
            | "bulleted_list"
            | "numbered"
            | "numbered_list"
            | "todo"
            | "toggle"
            | "quote"
            | "callout"
            | "code"
            | "divider"
            | "image"
            | "child_page"
    )
}

fn normalize_block_subtype(raw: &str) -> &str {
    match raw {
        "p" => "paragraph",
        "h1" => "heading1",
        "h2" => "heading2",
        "h3" => "heading3",
        "bullet" => "bulleted_list",
        "numbered" => "numbered_list",
        other => other,
    }
}

fn convert_v08_blocks(rows: Vec<V08BlockRow>) -> (Vec<Item>, Vec<(String, String, String)>) {
    // Pass 1: collect ids of pages/notes and child blocks so nested rich blocks under a note
    // become v0.9 `block` items seamlessly.
    let mut page_or_block_ids = HashSet::new();
    for row in &rows {
        if row.deleted || !blobs::valid_id(&row.id) {
            continue;
        }
        let kind = if row.kind.trim().is_empty() {
            "note"
        } else {
            row.kind.trim()
        };
        if kind == "note" || kind == "page" || kind == "block" {
            page_or_block_ids.insert(row.id.clone());
        }
    }

    let mut items = Vec::with_capacity(rows.len());
    let mut file_refs: Vec<(String, String, String)> = Vec::new();
    let mut seen = HashSet::new();

    for (idx, row) in rows.into_iter().enumerate() {
        if row.deleted || !blobs::valid_id(&row.id) || !seen.insert(row.id.clone()) {
            continue;
        }
        let lifecycle = if row.deleted_at.is_some() {
            Lifecycle::Trashed
        } else {
            Lifecycle::Active
        };
        let mut payload: Value = serde_json::from_str(&row.payload_raw).unwrap_or_else(|_| json!({}));
        if !payload.is_object() {
            payload = json!({});
        }
        let parent_id = row
            .parent_id
            .filter(|s| blobs::valid_id(s));

        let raw_kind = if row.kind.trim().is_empty() {
            "note"
        } else {
            row.kind.trim()
        };
        let payload_sub = payload
            .get("block_type")
            .or_else(|| payload.get("type"))
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();

        let is_child_editor_block = raw_kind == "block"
            || (parent_id
                .as_ref()
                .is_some_and(|pid| page_or_block_ids.contains(pid))
                && !payload_sub.is_empty()
                && is_rich_block_subtype(&payload_sub));

        let is_legacy_calendar = raw_kind == "unknown"
            && (payload.get("start_date").is_some()
                || payload.get("billing").is_some()
                || matches!(
                    payload.get("role").and_then(|v| v.as_str()),
                    Some("event" | "subscription" | "important" | "countdown")
                ));

        let item_type = if is_child_editor_block {
            "block".to_string()
        } else if is_legacy_calendar {
            "calendar".to_string()
        } else {
            raw_kind.to_string()
        };

        if payload.get("completed") == Some(&json!(true)) && payload.get("done").is_none() {
            payload["done"] = json!(true);
        }
        if let Some(sx) = payload.get("sticky_x").cloned() {
            if payload.get("canvas_x").is_none() {
                payload["canvas_x"] = sx;
            }
        }
        if let Some(sy) = payload.get("sticky_y").cloned() {
            if payload.get("canvas_y").is_none() {
                payload["canvas_y"] = sy;
            }
        }

        if item_type == "block" {
            let norm = if payload_sub.is_empty() {
                "paragraph".to_string()
            } else {
                normalize_block_subtype(&payload_sub).to_string()
            };
            payload["block_type"] = json!(norm);
            if payload.get("language").is_none() {
                if let Some(lang) = payload.get("lang").and_then(|v| v.as_str()).map(str::to_string) {
                    if !lang.is_empty() {
                        payload["language"] = json!(lang);
                    }
                }
            }
            if payload.get("emoji").is_none() {
                if let Some(icon) = payload.get("icon").and_then(|v| v.as_str()).map(str::to_string) {
                    if !icon.is_empty() {
                        payload["emoji"] = json!(icon);
                    }
                }
            }
            if payload.get("order").is_none() {
                let ord = if row.seq > 0 {
                    row.seq.saturating_mul(1000)
                } else {
                    ((idx as i64) + 1) * 1000
                };
                payload["order"] = json!(ord);
            }
            if payload.get("text").and_then(|v| v.as_str()).unwrap_or("").is_empty() && !row.title.is_empty() {
                payload["text"] = json!(row.title);
            }
        } else {
            if payload.get("title").and_then(|v| v.as_str()).unwrap_or("").is_empty() && !row.title.is_empty() {
                payload["title"] = json!(row.title);
            }
            if let Some(md) = payload.get("markdown").and_then(|v| v.as_str()).map(str::to_string) {
                if !md.is_empty() {
                    if payload.get("body").and_then(|v| v.as_str()).unwrap_or("").is_empty() {
                        payload["body"] = json!(md);
                    }
                    if payload.get("text").and_then(|v| v.as_str()).unwrap_or("").is_empty() {
                        payload["text"] = json!(md);
                    }
                }
            }
        }

        // Map v0.8 `file_id` (on file items or image blocks) to v0.9 `blob_id`.
        let fid = payload
            .get("file_id")
            .or_else(|| payload.get("blob_id"))
            .and_then(|v| v.as_str())
            .filter(|s| blobs::valid_id(s))
            .map(str::to_string);
        if let Some(fid) = fid {
            let filename = payload
                .get("filename")
                .or_else(|| payload.get("name"))
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .unwrap_or_else(|| {
                    if row.title.is_empty() {
                        fid.clone()
                    } else {
                        row.title.clone()
                    }
                });
            let mime = payload
                .get("mime")
                .or_else(|| payload.get("content_type"))
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .unwrap_or("application/octet-stream")
                .to_string();
            payload["blob_id"] = json!(fid);
            payload["filename"] = json!(filename);
            file_refs.push((fid, filename, mime));
        }

        if let Some(obj) = payload.as_object_mut() {
            if !row.viewed_mode.is_empty() {
                obj.entry("viewed_mode".to_string())
                    .or_insert_with(|| json!(row.viewed_mode));
            }
            obj.entry("viewed_global".to_string())
                .or_insert_with(|| json!(row.viewed_global));
        }

        let created_at = row.created_at;
        let updated_at = if row.updated_at > 0 {
            row.updated_at
        } else {
            created_at
        };
        items.push(Item {
            id: row.id,
            item_type,
            parent_id,
            revision: 0,
            lifecycle,
            payload,
            last_mutation_id: None,
            updated_at,
            created_at,
        });
    }

    (items, file_refs)
}

fn candidate_user_file_dirs(root_dir: &Path, v08_user_id: &str) -> Vec<PathBuf> {
    vec![
        root_dir.join("files").join(v08_user_id),
        root_dir.join("syncnotes-files").join(v08_user_id),
        root_dir.join(v08_user_id),
    ]
}

fn locate_v08_blob(dirs: &[PathBuf], fid: &str) -> Option<PathBuf> {
    for dir in dirs {
        let candidate = dir.join(fid);
        if candidate.is_file() {
            return Some(candidate);
        }
    }
    None
}

/// Helper used by integration tests (`server/tests/`) to build a real v0.8 SQLite
/// directory (`syncnotes.db` + `files/<uid>/<fid>`) without duplicating `rusqlite`
/// in `[dev-dependencies]`.
#[doc(hidden)]
pub fn write_v08_test_fixture(
    v08_dir: &Path,
    username: &str,
    password: &str,
    recovery_code: &str,
) -> Result<(), String> {
    std::fs::create_dir_all(v08_dir).map_err(|e| e.to_string())?;
    let conn = Connection::open(v08_dir.join("syncnotes.db")).map_err(|e| e.to_string())?;
    conn.execute_batch(
        r#"
        CREATE TABLE users (
            id TEXT PRIMARY KEY,
            username TEXT NOT NULL UNIQUE,
            password_hash TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            recovery_hash TEXT,
            must_change_password INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE blocks (
            id TEXT NOT NULL,
            user_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            title TEXT NOT NULL,
            payload TEXT NOT NULL,
            parent_id TEXT,
            viewed_mode TEXT NOT NULL,
            viewed_global INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            created_by TEXT NOT NULL,
            deleted INTEGER NOT NULL DEFAULT 0,
            deleted_at INTEGER,
            deleted_by TEXT,
            seq INTEGER NOT NULL,
            PRIMARY KEY (user_id, id)
        );
        "#,
    )
    .map_err(|e| e.to_string())?;

    let uid = format!("v08-{username}");
    let pw_hash = crate::auth::hash_secret(password).map_err(|e| e.to_string())?;
    let rec_hash = crate::auth::hash_secret(&crate::auth::normalize_recovery_v08(recovery_code))
        .map_err(|e| e.to_string())?;

    conn.execute(
        "INSERT INTO users (id, username, password_hash, created_at, recovery_hash, must_change_password)
         VALUES (?1, ?2, ?3, 1700000000000, ?4, 0)",
        rusqlite::params![uid, username, pw_hash, rec_hash],
    )
    .map_err(|e| e.to_string())?;

    conn.execute(
        "INSERT INTO blocks VALUES ('note-root', ?1, 'note', '旧版迁移笔记', '{\"markdown\":\"来自 0.8.5 的内容\"}', NULL, 'global', 1, 1700000001000, 1700000002000, 'dev0', 0, NULL, NULL, 1)",
        rusqlite::params![uid],
    )
    .map_err(|e| e.to_string())?;
    conn.execute(
        "INSERT INTO blocks VALUES ('task-root', ?1, 'task', '迁移任务', '{\"title\":\"迁移任务\",\"importance\":\"high\"}', NULL, 'per_device', 0, 1700000003000, 1700000004000, 'dev0', 0, NULL, NULL, 2)",
        rusqlite::params![uid],
    )
    .map_err(|e| e.to_string())?;
    conn.execute(
        "INSERT INTO blocks VALUES ('file-root', ?1, 'file', 'hello.txt', '{\"file_id\":\"blob-hello-08\",\"name\":\"hello.txt\",\"size\":12,\"mime\":\"text/plain\"}', NULL, 'per_device', 0, 1700000005000, 1700000006000, 'dev0', 0, NULL, NULL, 3)",
        rusqlite::params![uid],
    )
    .map_err(|e| e.to_string())?;

    let user_files = v08_dir.join("files").join(&uid);
    std::fs::create_dir_all(&user_files).map_err(|e| e.to_string())?;
    std::fs::write(user_files.join("blob-hello-08"), b"hello-from-8").map_err(|e| e.to_string())?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::auth;

    #[test]
    fn migrates_v08_accounts_passwords_blocks_and_files_idempotently() {
        let tmp = tempfile::tempdir().unwrap();
        let v08_dir = tmp.path().join("syncnotes");
        let v09_dir = tmp.path().join("syncnotes-9");
        std::fs::create_dir_all(&v08_dir).unwrap();
        std::fs::create_dir_all(&v09_dir).unwrap();

        // Build a realistic v0.8 SQLite database + attachment file.
        let v08_db = Connection::open(v08_dir.join("syncnotes.db")).unwrap();
        v08_db
            .execute_batch(
                r#"
                CREATE TABLE users (
                    id TEXT PRIMARY KEY,
                    username TEXT NOT NULL UNIQUE,
                    password_hash TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    recovery_hash TEXT,
                    must_change_password INTEGER NOT NULL DEFAULT 0
                );
                CREATE TABLE blocks (
                    id TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    title TEXT NOT NULL,
                    payload TEXT NOT NULL,
                    parent_id TEXT,
                    viewed_mode TEXT NOT NULL,
                    viewed_global INTEGER NOT NULL DEFAULT 0,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL,
                    created_by TEXT NOT NULL,
                    deleted INTEGER NOT NULL DEFAULT 0,
                    deleted_at INTEGER,
                    deleted_by TEXT,
                    seq INTEGER NOT NULL,
                    PRIMARY KEY (user_id, id)
                );
                "#,
            )
            .unwrap();

        let pw_hash = auth::hash_secret("v08-pass").unwrap();
        let v08_recovery = "ABCDE-FGHIJ-KLMNO-PQRST";
        let rec_hash = auth::hash_secret(&auth::normalize_recovery_v08(v08_recovery)).unwrap();

        v08_db
            .execute(
                "INSERT INTO users (id, username, password_hash, created_at, recovery_hash, must_change_password)
                 VALUES (?1, ?2, ?3, ?4, ?5, 0)",
                rusqlite::params!["uid-ben", "ben", pw_hash, 1_700_000_000_000i64, rec_hash],
            )
            .unwrap();

        // Root note + rich child block + file block + trashed message + purged tombstone.
        v08_db
            .execute(
                "INSERT INTO blocks VALUES (?1, 'uid-ben', 'note', '架构笔记', ?2, NULL, 'global', 1, 1000, 2000, 'd1', 0, NULL, NULL, 1)",
                rusqlite::params!["note-1", r#"{"icon":"📐","markdown":"第一段正文"}"#],
            )
            .unwrap();
        v08_db
            .execute(
                "INSERT INTO blocks VALUES (?1, 'uid-ben', 'note', '', ?2, 'note-1', 'per_device', 0, 1100, 2100, 'd1', 0, NULL, NULL, 2)",
                rusqlite::params!["blk-1", r#"{"type":"numbered","text":"步骤一","order":1000}"#],
            )
            .unwrap();
        v08_db
            .execute(
                "INSERT INTO blocks VALUES (?1, 'uid-ben', 'file', 'design.pdf', ?2, NULL, 'per_device', 0, 1200, 2200, 'd1', 0, NULL, NULL, 3)",
                rusqlite::params!["file-item-1", r#"{"file_id":"blob-pdf-1","name":"design.pdf","size":11,"mime":"application/pdf"}"#],
            )
            .unwrap();
        v08_db
            .execute(
                "INSERT INTO blocks VALUES (?1, 'uid-ben', 'message', '', ?2, NULL, 'per_device', 0, 1300, 2300, 'd1', 0, 2300, 'd1', 4)",
                rusqlite::params!["msg-trash", r#"{"text":"旧回收站消息"}"#],
            )
            .unwrap();
        v08_db
            .execute(
                "INSERT INTO blocks VALUES (?1, 'uid-ben', 'message', '', '{}', NULL, 'per_device', 0, 1400, 2400, 'd1', 1, 2400, 'd1', 5)",
                rusqlite::params!["msg-purged"],
            )
            .unwrap();
        drop(v08_db);

        let user_files = v08_dir.join("files").join("uid-ben");
        std::fs::create_dir_all(&user_files).unwrap();
        std::fs::write(user_files.join("blob-pdf-1"), b"%PDF-1.7-ok").unwrap();

        assert_eq!(discover_v08_dir(&v09_dir), Some(v08_dir.clone()));

        let db = Storage::open(&v09_dir.join("syncnotes.db")).unwrap();
        let sum = migrate_from_dir(&db, &v09_dir, &v08_dir).unwrap();
        assert_eq!(sum.migrated_users, 1);
        assert_eq!(sum.migrated_items, 4);
        assert_eq!(sum.migrated_blobs, 1);
        assert_eq!(sum.missing_blobs, 0);

        let user = db.user_by_username("ben").unwrap().unwrap();
        assert_eq!(user.id, "uid-ben");
        assert!(auth::verify_secret("v08-pass", &user.password_hash));

        let items = db.all_items("uid-ben").unwrap();
        assert_eq!(items.len(), 4);
        let blk = items.iter().find(|i| i.id == "blk-1").unwrap();
        assert_eq!(blk.item_type, "block");
        assert_eq!(blk.payload["block_type"], "numbered_list");
        let trashed = items.iter().find(|i| i.id == "msg-trash").unwrap();
        assert_eq!(trashed.lifecycle, Lifecycle::Trashed);
        assert_eq!(
            blobs::read_completed(&v09_dir, "uid-ben", "blob-pdf-1").unwrap(),
            b"%PDF-1.7-ok"
        );

        // Second run is a clean no-op.
        let sum2 = migrate_from_dir(&db, &v09_dir, &v08_dir).unwrap();
        assert_eq!(sum2.migrated_users, 0);
        assert_eq!(sum2.skipped_users, 1);
        assert_eq!(db.all_items("uid-ben").unwrap().len(), 4);
    }
}
