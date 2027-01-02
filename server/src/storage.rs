//! SQLite persistence for the v0.9 data model.
//! A new schema; the v0.8 database is not opened or migrated here.

use std::collections::HashSet;
use std::path::Path;
use std::sync::Mutex;

use rusqlite::{params, Connection, OptionalExtension};

use crate::error::ApiError;
use crate::protocol::{cursor_from_revision, Change, Item, Lifecycle};
use crate::transport::{hash_token, now_ms};

pub struct Storage {
    conn: Mutex<Connection>,
}

/// Result of applying one change while holding the database lock.
#[derive(Debug)]
pub enum ApplyOutcome {
    Applied(Item),
    /// The same `client_mutation_id` was already committed.
    Idempotent(Item),
    /// `base_revision` does not match the row that exists now.
    Conflict(Item),
    /// The client named a revision but the id is not in this account.
    Missing,
}

#[derive(Debug, Clone)]
pub struct User {
    pub id: String,
    pub username: String,
    pub password_hash: String,
    pub recovery_hash: Option<String>,
    pub must_change_password: bool,
}

#[derive(Debug, Clone)]
pub struct AccessRow {
    pub user_id: String,
    pub device_id: String,
    pub username: String,
    pub must_change_password: bool,
}

impl Storage {
    pub fn open(path: &Path) -> Result<Self, rusqlite::Error> {
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        let conn = Connection::open(path)?;
        conn.busy_timeout(std::time::Duration::from_secs(5))?;
        conn.pragma_update(None, "journal_mode", "WAL")?;
        conn.pragma_update(None, "foreign_keys", "ON")?;
        conn.execute_batch(
            r#"
            CREATE TABLE IF NOT EXISTS users (
                id TEXT PRIMARY KEY,
                username TEXT NOT NULL COLLATE NOCASE UNIQUE,
                password_hash TEXT NOT NULL,
                recovery_hash TEXT,
                must_change_password INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS refresh_tokens (
                id TEXT PRIMARY KEY,
                user_id TEXT NOT NULL,
                device_id TEXT NOT NULL,
                device_name TEXT,
                token_hash TEXT NOT NULL UNIQUE,
                expires_at INTEGER NOT NULL,
                revoked INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS access_tokens (
                id TEXT PRIMARY KEY,
                user_id TEXT NOT NULL,
                device_id TEXT NOT NULL,
                token_hash TEXT NOT NULL UNIQUE,
                expires_at INTEGER NOT NULL,
                refresh_id TEXT,
                created_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS items (
                user_id TEXT NOT NULL,
                id TEXT NOT NULL,
                type TEXT NOT NULL,
                parent_id TEXT,
                revision INTEGER NOT NULL,
                lifecycle TEXT NOT NULL,
                payload TEXT NOT NULL,
                last_mutation_id TEXT,
                updated_at INTEGER NOT NULL,
                created_at INTEGER NOT NULL,
                PRIMARY KEY (user_id, id)
            );
            CREATE TABLE IF NOT EXISTS mutations (
                user_id TEXT NOT NULL,
                mutation_id TEXT NOT NULL,
                item_id TEXT NOT NULL,
                revision INTEGER NOT NULL,
                PRIMARY KEY (user_id, mutation_id)
            );
            CREATE TABLE IF NOT EXISTS revisions (
                user_id TEXT NOT NULL,
                revision INTEGER NOT NULL,
                item_id TEXT NOT NULL,
                PRIMARY KEY (user_id, revision)
            );
            CREATE TABLE IF NOT EXISTS user_seq (
                user_id TEXT PRIMARY KEY,
                latest_revision INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS pending_signals (
                user_id TEXT NOT NULL,
                kind TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                PRIMARY KEY (user_id, kind)
            );
            CREATE TABLE IF NOT EXISTS blobs (
                id TEXT PRIMARY KEY,
                user_id TEXT NOT NULL,
                filename TEXT NOT NULL,
                content_type TEXT NOT NULL,
                size INTEGER NOT NULL,
                chunk_size INTEGER NOT NULL,
                complete INTEGER NOT NULL DEFAULT 0,
                sha256 TEXT,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS blob_chunks (
                blob_id TEXT NOT NULL,
                idx INTEGER NOT NULL,
                size INTEGER NOT NULL,
                PRIMARY KEY (blob_id, idx)
            );
            CREATE INDEX IF NOT EXISTS blobs_by_user ON blobs(user_id);
            CREATE TABLE IF NOT EXISTS v08_migrations (
                v08_user_id TEXT PRIMARY KEY,
                v09_user_id TEXT NOT NULL,
                username TEXT NOT NULL,
                migrated_items INTEGER NOT NULL,
                migrated_blobs INTEGER NOT NULL,
                migrated_at INTEGER NOT NULL
            );
            "#,
        )?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    pub fn create_user(
        &self,
        id: &str,
        username: &str,
        password_hash: &str,
        recovery_hash: &str,
    ) -> Result<(), ApiError> {
        let now = now_ms();
        let conn = self.conn.lock().expect("db");
        match conn.execute(
            "INSERT INTO users (id, username, password_hash, recovery_hash, must_change_password, created_at)
             VALUES (?, ?, ?, ?, 0, ?)",
            params![id, username, password_hash, recovery_hash, now],
        ) {
            Ok(_) => Ok(()),
            Err(rusqlite::Error::SqliteFailure(e, _))
                if e.code == rusqlite::ErrorCode::ConstraintViolation =>
            {
                Err(ApiError::conflict("用户名已被使用"))
            }
            Err(e) => Err(e.into()),
        }
    }

    pub fn user_by_username(&self, username: &str) -> Result<Option<User>, ApiError> {
        let conn = self.conn.lock().expect("db");
        Ok(conn
            .query_row(
                "SELECT id, username, password_hash, recovery_hash, must_change_password
                 FROM users WHERE username = ? COLLATE NOCASE",
                params![username],
                |r| {
                    Ok(User {
                        id: r.get(0)?,
                        username: r.get(1)?,
                        password_hash: r.get(2)?,
                        recovery_hash: r.get(3)?,
                        must_change_password: r.get::<_, i64>(4)? != 0,
                    })
                },
            )
            .optional()?)
    }

    pub fn user_by_id(&self, id: &str) -> Result<Option<User>, ApiError> {
        let conn = self.conn.lock().expect("db");
        Ok(conn
            .query_row(
                "SELECT id, username, password_hash, recovery_hash, must_change_password
                 FROM users WHERE id = ?",
                params![id],
                |r| {
                    Ok(User {
                        id: r.get(0)?,
                        username: r.get(1)?,
                        password_hash: r.get(2)?,
                        recovery_hash: r.get(3)?,
                        must_change_password: r.get::<_, i64>(4)? != 0,
                    })
                },
            )
            .optional()?)
    }

    pub fn set_password_and_recovery(
        &self,
        user_id: &str,
        password_hash: &str,
        recovery_hash: Option<&str>,
        must_change: bool,
    ) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        if let Some(rh) = recovery_hash {
            conn.execute(
                "UPDATE users SET password_hash = ?, recovery_hash = ?, must_change_password = ? WHERE id = ?",
                params![password_hash, rh, must_change as i64, user_id],
            )?;
        } else {
            conn.execute(
                "UPDATE users SET password_hash = ?, must_change_password = ? WHERE id = ?",
                params![password_hash, must_change as i64, user_id],
            )?;
        }
        Ok(())
    }

    pub fn set_recovery_hash(&self, user_id: &str, recovery_hash: &str) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "UPDATE users SET recovery_hash = ? WHERE id = ?",
            params![recovery_hash, user_id],
        )?;
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    pub fn insert_tokens(
        &self,
        user_id: &str,
        device_id: &str,
        device_name: Option<&str>,
        access_token: &str,
        refresh_token: &str,
        access_ttl_secs: u64,
        refresh_ttl_secs: u64,
    ) -> Result<(), ApiError> {
        let now = now_ms();
        let access_exp = now + (access_ttl_secs as i64) * 1000;
        let refresh_exp = now + (refresh_ttl_secs as i64) * 1000;
        let refresh_id = uuid::Uuid::new_v4().to_string();
        let access_id = uuid::Uuid::new_v4().to_string();
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "INSERT INTO refresh_tokens (id, user_id, device_id, device_name, token_hash, expires_at, revoked, created_at)
             VALUES (?, ?, ?, ?, ?, ?, 0, ?)",
            params![
                refresh_id,
                user_id,
                device_id,
                device_name,
                hash_token(refresh_token),
                refresh_exp,
                now
            ],
        )?;
        conn.execute(
            "INSERT INTO access_tokens (id, user_id, device_id, token_hash, expires_at, refresh_id, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?)",
            params![
                access_id,
                user_id,
                device_id,
                hash_token(access_token),
                access_exp,
                refresh_id,
                now
            ],
        )?;
        Ok(())
    }

    pub fn lookup_access(&self, token: &str) -> Result<Option<AccessRow>, ApiError> {
        let now = now_ms();
        let conn = self.conn.lock().expect("db");
        Ok(conn
            .query_row(
                "SELECT a.user_id, a.device_id, u.username, u.must_change_password
                 FROM access_tokens a JOIN users u ON u.id = a.user_id
                 WHERE a.token_hash = ? AND a.expires_at > ?",
                params![hash_token(token), now],
                |r| {
                    Ok(AccessRow {
                        user_id: r.get(0)?,
                        device_id: r.get(1)?,
                        username: r.get(2)?,
                        must_change_password: r.get::<_, i64>(3)? != 0,
                    })
                },
            )
            .optional()?)
    }

    pub fn lookup_refresh(
        &self,
        token: &str,
    ) -> Result<Option<(String, String, String, bool)>, ApiError> {
        // user_id, device_id, username, must_change
        let now = now_ms();
        let conn = self.conn.lock().expect("db");
        Ok(conn
            .query_row(
                "SELECT r.user_id, r.device_id, u.username, u.must_change_password
                 FROM refresh_tokens r JOIN users u ON u.id = r.user_id
                 WHERE r.token_hash = ? AND r.revoked = 0 AND r.expires_at > ?",
                params![hash_token(token), now],
                |r| {
                    Ok((
                        r.get(0)?,
                        r.get(1)?,
                        r.get(2)?,
                        r.get::<_, i64>(3)? != 0,
                    ))
                },
            )
            .optional()?)
    }

    pub fn revoke_refresh(&self, token: &str) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        let h = hash_token(token);
        conn.execute(
            "DELETE FROM access_tokens WHERE refresh_id IN (SELECT id FROM refresh_tokens WHERE token_hash = ?)",
            params![h],
        )?;
        conn.execute(
            "UPDATE refresh_tokens SET revoked = 1 WHERE token_hash = ?",
            params![h],
        )?;
        Ok(())
    }

    pub fn revoke_access(&self, token: &str) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "DELETE FROM access_tokens WHERE token_hash = ?",
            params![hash_token(token)],
        )?;
        Ok(())
    }

    /// Atomically validate and revoke [old_refresh_token], then insert the new
    /// token pair in one transaction while preserving [device_name].
    pub fn rotate_refresh_atomic(
        &self,
        old_refresh_token: &str,
        expected_device_id: Option<&str>,
        new_access_token: &str,
        new_refresh_token: &str,
        access_ttl_secs: u64,
        refresh_ttl_secs: u64,
    ) -> Result<(String, String, String, bool), ApiError> {
        let now = now_ms();
        let old_hash = hash_token(old_refresh_token);
        let mut conn = self.conn.lock().expect("db");
        let tx = conn.transaction()?;
        let row: Option<(String, String, String, Option<String>, String, bool)> = tx
            .query_row(
                "SELECT r.id, r.user_id, r.device_id, r.device_name, u.username, u.must_change_password
                 FROM refresh_tokens r JOIN users u ON u.id = r.user_id
                 WHERE r.token_hash = ? AND r.revoked = 0 AND r.expires_at > ?",
                params![old_hash, now],
                |r| {
                    Ok((
                        r.get(0)?,
                        r.get(1)?,
                        r.get(2)?,
                        r.get(3)?,
                        r.get(4)?,
                        r.get::<_, i64>(5)? != 0,
                    ))
                },
            )
            .optional()?;
        let Some((old_refresh_id, user_id, device_id, device_name, username, must_change)) = row
        else {
            return Err(ApiError::unauthorized("刷新令牌无效或已过期"));
        };
        if let Some(expected) = expected_device_id {
            if expected != device_id {
                return Err(ApiError::unauthorized("刷新令牌与设备不匹配"));
            }
        }
        let changed = tx.execute(
            "UPDATE refresh_tokens SET revoked = 1 WHERE id = ? AND revoked = 0",
            params![old_refresh_id],
        )?;
        if changed != 1 {
            return Err(ApiError::unauthorized("刷新令牌无效或已过期"));
        }
        tx.execute(
            "DELETE FROM access_tokens WHERE refresh_id = ?",
            params![old_refresh_id],
        )?;
        let access_exp = now + (access_ttl_secs as i64) * 1000;
        let refresh_exp = now + (refresh_ttl_secs as i64) * 1000;
        let refresh_id = uuid::Uuid::new_v4().to_string();
        let access_id = uuid::Uuid::new_v4().to_string();
        tx.execute(
            "INSERT INTO refresh_tokens (id, user_id, device_id, device_name, token_hash, expires_at, revoked, created_at)
             VALUES (?, ?, ?, ?, ?, ?, 0, ?)",
            params![
                refresh_id,
                user_id,
                device_id,
                device_name,
                hash_token(new_refresh_token),
                refresh_exp,
                now
            ],
        )?;
        tx.execute(
            "INSERT INTO access_tokens (id, user_id, device_id, token_hash, expires_at, refresh_id, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?)",
            params![
                access_id,
                user_id,
                device_id,
                hash_token(new_access_token),
                access_exp,
                refresh_id,
                now
            ],
        )?;
        tx.commit()?;
        Ok((user_id, device_id, username, must_change))
    }

    pub fn prune_expired_tokens(&self, now_ms: i64) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "DELETE FROM access_tokens WHERE expires_at <= ?",
            params![now_ms],
        )?;
        conn.execute(
            "DELETE FROM refresh_tokens WHERE revoked = 1 OR expires_at <= ?",
            params![now_ms],
        )?;
        Ok(())
    }

    pub fn revoke_all_refresh(&self, user_id: &str) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ?",
            params![user_id],
        )?;
        conn.execute(
            "DELETE FROM access_tokens WHERE user_id = ?",
            params![user_id],
        )?;
        Ok(())
    }

    pub fn item(&self, user_id: &str, id: &str) -> Result<Option<Item>, ApiError> {
        let conn = self.conn.lock().expect("db");
        Ok(conn
            .query_row(
                "SELECT id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at
                 FROM items WHERE user_id = ? AND id = ?",
                params![user_id, id],
                row_to_item,
            )
            .optional()?)
    }

    pub fn mutation_item(&self, user_id: &str, mutation_id: &str) -> Result<Option<Item>, ApiError> {
        let conn = self.conn.lock().expect("db");
        let row: Option<(String, u64)> = conn
            .query_row(
                "SELECT item_id, revision FROM mutations WHERE user_id = ? AND mutation_id = ?",
                params![user_id, mutation_id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        let Some((item_id, _)) = row else {
            return Ok(None);
        };
        drop(conn);
        self.item(user_id, &item_id)
    }

    /// Apply [change] in one transaction: idempotency, the base-revision check,
    /// and the write share a single lock. Two overlapping pushes cannot both
    /// observe the same revision and then both commit.
    pub fn apply_change(&self, user_id: &str, change: &Change) -> Result<ApplyOutcome, ApiError> {
        if change.id.is_empty() || change.client_mutation_id.is_empty() {
            return Err(ApiError::bad("变更缺少 id 或 client_mutation_id"));
        }
        if change.item_type.is_empty() {
            return Err(ApiError::bad("变更缺少 type"));
        }
        let now = now_ms();
        let payload = serde_json::to_string(&change.payload).unwrap_or_else(|_| "{}".into());
        let conn = self.conn.lock().expect("db");
        let tx = conn.unchecked_transaction()?;

        let existing_mut: Option<String> = tx
            .query_row(
                "SELECT item_id FROM mutations WHERE user_id = ? AND mutation_id = ?",
                params![user_id, change.client_mutation_id],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(item_id) = existing_mut {
            let item = tx
                .query_row(
                    "SELECT id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at
                     FROM items WHERE user_id = ? AND id = ?",
                    params![user_id, item_id],
                    row_to_item,
                )
                .optional()?;
            drop(tx);
            return Ok(match item {
                Some(item) => ApplyOutcome::Idempotent(item),
                None => ApplyOutcome::Missing,
            });
        }

        let current = tx
            .query_row(
                "SELECT id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at
                 FROM items WHERE user_id = ? AND id = ?",
                params![user_id, change.id],
                row_to_item,
            )
            .optional()?;
        match &current {
            None if change.base_revision != 0 => {
                drop(tx);
                return Ok(ApplyOutcome::Missing);
            }
            Some(item) if item.revision != change.base_revision => {
                let item = item.clone();
                drop(tx);
                return Ok(ApplyOutcome::Conflict(item));
            }
            _ => {}
        }

        let created_at = current.as_ref().map(|c| c.created_at).unwrap_or(now);
        let latest: u64 = tx
            .query_row(
                "SELECT COALESCE(latest_revision, 0) FROM user_seq WHERE user_id = ?",
                params![user_id],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or(0);
        let revision = latest + 1;
        tx.execute(
            "INSERT INTO user_seq (user_id, latest_revision) VALUES (?, ?)
             ON CONFLICT(user_id) DO UPDATE SET latest_revision = excluded.latest_revision",
            params![user_id, revision],
        )?;
        tx.execute(
            "INSERT INTO items (user_id, id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT(user_id, id) DO UPDATE SET
                type = excluded.type,
                parent_id = excluded.parent_id,
                revision = excluded.revision,
                lifecycle = excluded.lifecycle,
                payload = excluded.payload,
                last_mutation_id = excluded.last_mutation_id,
                updated_at = excluded.updated_at",
            params![
                user_id,
                change.id,
                change.item_type,
                change.parent_id,
                revision,
                change.lifecycle.as_str(),
                payload,
                change.client_mutation_id,
                now,
                created_at
            ],
        )?;
        tx.execute(
            "INSERT INTO mutations (user_id, mutation_id, item_id, revision) VALUES (?, ?, ?, ?)",
            params![user_id, change.client_mutation_id, change.id, revision],
        )?;
        tx.execute(
            "INSERT INTO revisions (user_id, revision, item_id) VALUES (?, ?, ?)",
            params![user_id, revision, change.id],
        )?;
        tx.commit()?;
        Ok(ApplyOutcome::Applied(Item {
            id: change.id.clone(),
            item_type: change.item_type.clone(),
            parent_id: change.parent_id.clone(),
            revision,
            lifecycle: change.lifecycle,
            payload: change.payload.clone(),
            last_mutation_id: Some(change.client_mutation_id.clone()),
            updated_at: now,
            created_at,
        }))
    }

    /// Apply a change, returning the stored item. A stale base revision is an error.
    pub fn commit_change(&self, user_id: &str, change: &Change) -> Result<Item, ApiError> {
        match self.apply_change(user_id, change)? {
            ApplyOutcome::Applied(item) | ApplyOutcome::Idempotent(item) => Ok(item),
            ApplyOutcome::Conflict(_) => Err(ApiError::conflict("修订已过期")),
            ApplyOutcome::Missing => Err(ApiError::bad("条目不存在，请用 base_revision 0 创建")),
        }
    }

    pub fn latest_revision(&self, user_id: &str) -> Result<u64, ApiError> {
        let conn = self.conn.lock().expect("db");
        Ok(conn
            .query_row(
                "SELECT COALESCE(latest_revision, 0) FROM user_seq WHERE user_id = ?",
                params![user_id],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or(0))
    }

    pub fn items_after_with_cursor(
        &self,
        user_id: &str,
        after: u64,
    ) -> Result<(Vec<Item>, String), ApiError> {
        let conn = self.conn.lock().expect("db");
        let latest: u64 = conn
            .query_row(
                "SELECT COALESCE(latest_revision, 0) FROM user_seq WHERE user_id = ?",
                params![user_id],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or(0);
        let mut stmt = conn.prepare(
            "SELECT item_id FROM revisions WHERE user_id = ? AND revision > ? AND revision <= ? ORDER BY revision ASC",
        )?;
        let ids: Vec<String> = stmt
            .query_map(params![user_id, after, latest], |r| r.get(0))?
            .collect::<Result<Vec<_>, _>>()?;
        let mut seen = std::collections::HashSet::new();
        let mut items = Vec::new();
        let mut order: Vec<String> = Vec::new();
        for id in ids {
            if seen.insert(id.clone()) {
                order.push(id);
            }
        }
        for id in order {
            if let Some(item) = conn
                .query_row(
                    "SELECT id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at
                     FROM items WHERE user_id = ? AND id = ?",
                    params![user_id, id],
                    row_to_item,
                )
                .optional()?
            {
                items.push(item);
            }
        }
        Ok((items, cursor_from_revision(latest)))
    }

    pub fn items_after(&self, user_id: &str, after: u64) -> Result<Vec<Item>, ApiError> {
        Ok(self.items_after_with_cursor(user_id, after)?.0)
    }

    pub fn cursor_now(&self, user_id: &str) -> Result<String, ApiError> {
        Ok(cursor_from_revision(self.latest_revision(user_id)?))
    }

    pub fn list_users(&self) -> Result<Vec<User>, ApiError> {
        let conn = self.conn.lock().expect("db");
        let mut stmt = conn.prepare(
            "SELECT id, username, password_hash, recovery_hash, must_change_password
             FROM users ORDER BY username COLLATE NOCASE",
        )?;
        let rows = stmt
            .query_map([], |r| {
                Ok(User {
                    id: r.get(0)?,
                    username: r.get(1)?,
                    password_hash: r.get(2)?,
                    recovery_hash: r.get(3)?,
                    must_change_password: r.get::<_, i64>(4)? != 0,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    pub fn all_items(&self, user_id: &str) -> Result<Vec<Item>, ApiError> {
        let conn = self.conn.lock().expect("db");
        let mut stmt = conn.prepare(
            "SELECT id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at
             FROM items WHERE user_id = ? ORDER BY revision ASC",
        )?;
        let items = stmt
            .query_map(params![user_id], row_to_item)?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(items)
    }

    pub fn revoke_user_sessions(&self, user_id: &str) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "UPDATE refresh_tokens SET revoked = 1 WHERE user_id = ?",
            params![user_id],
        )?;
        conn.execute(
            "DELETE FROM access_tokens WHERE user_id = ?",
            params![user_id],
        )?;
        Ok(())
    }

    pub fn enqueue_signal(&self, user_id: &str, kind: &str) -> Result<(), ApiError> {
        let now = now_ms();
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "INSERT INTO pending_signals (user_id, kind, created_at) VALUES (?, ?, ?)
             ON CONFLICT(user_id, kind) DO UPDATE SET created_at = excluded.created_at",
            params![user_id, kind, now],
        )?;
        Ok(())
    }

    pub fn take_signals(&self, kind: &str) -> Result<Vec<String>, ApiError> {
        let conn = self.conn.lock().expect("db");
        let mut stmt = conn.prepare("SELECT user_id FROM pending_signals WHERE kind = ?")?;
        let ids: Vec<String> = stmt
            .query_map(params![kind], |r| r.get(0))?
            .collect::<Result<Vec<_>, _>>()?;
        conn.execute("DELETE FROM pending_signals WHERE kind = ?", params![kind])?;
        Ok(ids)
    }

    /// Replace the account's items with [items]. Missing ids become `purged`
    /// tombstones. Every written row receives a new revision so connected
    /// devices can catch up from their existing cursor.
    pub fn replace_user_items(&self, user_id: &str, items: &[Item]) -> Result<u64, ApiError> {
        let now = now_ms();
        let conn = self.conn.lock().expect("db");
        let tx = conn.unchecked_transaction()?;
        let existing: Vec<String> = {
            let mut stmt = tx.prepare("SELECT id FROM items WHERE user_id = ?")?;
            let ids = stmt
                .query_map(params![user_id], |r| r.get(0))?
                .collect::<Result<Vec<_>, _>>()?;
            ids
        };
        let mut incoming = std::collections::HashSet::new();
        for item in items {
            incoming.insert(item.id.clone());
        }
        let mut latest: u64 = tx
            .query_row(
                "SELECT COALESCE(latest_revision, 0) FROM user_seq WHERE user_id = ?",
                params![user_id],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or(0);

        let mut write = |id: &str,
                         item_type: &str,
                         parent_id: Option<&str>,
                         lifecycle: Lifecycle,
                         payload: &serde_json::Value,
                         created_at: i64|
         -> Result<(), ApiError> {
            latest += 1;
            let mutation_id = format!("restore:{}", uuid::Uuid::new_v4());
            let payload_s = serde_json::to_string(payload).unwrap_or_else(|_| "{}".into());
            tx.execute(
                "INSERT INTO items (user_id, id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                 ON CONFLICT(user_id, id) DO UPDATE SET
                    type = excluded.type,
                    parent_id = excluded.parent_id,
                    revision = excluded.revision,
                    lifecycle = excluded.lifecycle,
                    payload = excluded.payload,
                    last_mutation_id = excluded.last_mutation_id,
                    updated_at = excluded.updated_at",
                params![
                    user_id,
                    id,
                    item_type,
                    parent_id,
                    latest,
                    lifecycle.as_str(),
                    payload_s,
                    mutation_id,
                    now,
                    created_at
                ],
            )?;
            tx.execute(
                "INSERT INTO mutations (user_id, mutation_id, item_id, revision) VALUES (?, ?, ?, ?)",
                params![user_id, mutation_id, id, latest],
            )?;
            tx.execute(
                "INSERT INTO revisions (user_id, revision, item_id) VALUES (?, ?, ?)",
                params![user_id, latest, id],
            )?;
            Ok(())
        };

        for item in items {
            let created = if item.created_at > 0 { item.created_at } else { now };
            write(
                &item.id,
                &item.item_type,
                item.parent_id.as_deref(),
                item.lifecycle,
                &item.payload,
                created,
            )?;
        }
        for id in existing {
            if incoming.contains(&id) {
                continue;
            }
            let (item_type, parent_id, payload, created_at): (String, Option<String>, String, i64) = tx.query_row(
                "SELECT type, parent_id, payload, created_at FROM items WHERE user_id = ? AND id = ?",
                params![user_id, id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
            )?;
            let payload = serde_json::from_str(&payload).unwrap_or(serde_json::json!({}));
            write(&id, &item_type, parent_id.as_deref(), Lifecycle::Purged, &payload, created_at)?;
        }
        tx.execute(
            "INSERT INTO user_seq (user_id, latest_revision) VALUES (?, ?)
             ON CONFLICT(user_id) DO UPDATE SET latest_revision = excluded.latest_revision",
            params![user_id, latest],
        )?;
        tx.commit()?;
        Ok(latest)
    }

    pub fn is_v08_user_migrated(&self, v08_user_id: &str) -> Result<bool, ApiError> {
        let conn = self.conn.lock().expect("db");
        let found: Option<String> = conn
            .query_row(
                "SELECT v09_user_id FROM v08_migrations WHERE v08_user_id = ?",
                params![v08_user_id],
                |r| r.get(0),
            )
            .optional()?;
        Ok(found.is_some())
    }

    pub fn record_v08_migration(
        &self,
        v08_user_id: &str,
        v09_user_id: &str,
        username: &str,
        migrated_items: usize,
        migrated_blobs: usize,
    ) -> Result<(), ApiError> {
        let now = now_ms();
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "INSERT INTO v08_migrations (v08_user_id, v09_user_id, username, migrated_items, migrated_blobs, migrated_at)
             VALUES (?, ?, ?, ?, ?, ?)
             ON CONFLICT(v08_user_id) DO UPDATE SET
                v09_user_id = excluded.v09_user_id,
                username = excluded.username,
                migrated_items = excluded.migrated_items,
                migrated_blobs = excluded.migrated_blobs,
                migrated_at = excluded.migrated_at",
            params![
                v08_user_id,
                v09_user_id,
                username,
                migrated_items as i64,
                migrated_blobs as i64,
                now
            ],
        )?;
        Ok(())
    }

    pub fn insert_migrated_user(
        &self,
        id: &str,
        username: &str,
        password_hash: &str,
        recovery_hash: Option<&str>,
        must_change_password: bool,
        created_at: i64,
    ) -> Result<(), ApiError> {
        let created = if created_at > 0 { created_at } else { now_ms() };
        let conn = self.conn.lock().expect("db");
        match conn.execute(
            "INSERT INTO users (id, username, password_hash, recovery_hash, must_change_password, created_at)
             VALUES (?, ?, ?, ?, ?, ?)",
            params![
                id,
                username,
                password_hash,
                recovery_hash,
                if must_change_password { 1 } else { 0 },
                created
            ],
        ) {
            Ok(_) => Ok(()),
            Err(rusqlite::Error::SqliteFailure(e, _))
                if e.code == rusqlite::ErrorCode::ConstraintViolation =>
            {
                Err(ApiError::conflict("用户名已被使用"))
            }
            Err(e) => Err(e.into()),
        }
    }

    /// Merge migrated items into `user_id` without overwriting or purging any
    /// items already present in v0.9, while preserving original `created_at`
    /// and `updated_at` timestamps.
    pub fn merge_migrated_items(&self, user_id: &str, items: &[Item]) -> Result<(usize, u64), ApiError> {
        let now = now_ms();
        let conn = self.conn.lock().expect("db");
        let tx = conn.unchecked_transaction()?;
        let existing: HashSet<String> = {
            let mut stmt = tx.prepare("SELECT id FROM items WHERE user_id = ?")?;
            let ids = stmt
                .query_map(params![user_id], |r| r.get::<_, String>(0))?
                .collect::<Result<HashSet<_>, _>>()?;
            ids
        };
        let mut latest: u64 = tx
            .query_row(
                "SELECT COALESCE(latest_revision, 0) FROM user_seq WHERE user_id = ?",
                params![user_id],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or(0);
        let mut inserted = 0usize;
        for item in items {
            if existing.contains(&item.id) {
                continue;
            }
            latest += 1;
            let mutation_id = format!("v08:{}:{}", item.id, uuid::Uuid::new_v4());
            let payload_s = serde_json::to_string(&item.payload).unwrap_or_else(|_| "{}".into());
            let created = if item.created_at > 0 { item.created_at } else { now };
            let updated = if item.updated_at > 0 { item.updated_at } else { created };
            tx.execute(
                "INSERT INTO items (user_id, id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                params![
                    user_id,
                    item.id,
                    item.item_type,
                    item.parent_id.as_deref(),
                    latest,
                    item.lifecycle.as_str(),
                    payload_s,
                    mutation_id,
                    updated,
                    created,
                ],
            )?;
            tx.execute(
                "INSERT INTO mutations (user_id, mutation_id, item_id, revision) VALUES (?, ?, ?, ?)",
                params![user_id, mutation_id, item.id, latest],
            )?;
            tx.execute(
                "INSERT INTO revisions (user_id, revision, item_id) VALUES (?, ?, ?)",
                params![user_id, latest, item.id],
            )?;
            inserted += 1;
        }
        if inserted > 0 {
            tx.execute(
                "INSERT INTO user_seq (user_id, latest_revision) VALUES (?, ?)
                 ON CONFLICT(user_id) DO UPDATE SET latest_revision = excluded.latest_revision",
                params![user_id, latest],
            )?;
        }
        tx.commit()?;
        Ok((inserted, latest))
    }

    /// Turn expired trashed items (and still-trashed descendants) into `purged`
    /// tombstones. `retention_days == 0` means never auto-purge.
    pub fn purge_expired_trash(
        &self,
        retention_days: u32,
        now: i64,
    ) -> Result<Vec<(String, Item)>, ApiError> {
        if retention_days == 0 {
            return Ok(Vec::new());
        }
        let cutoff = now.saturating_sub((retention_days as i64).saturating_mul(86_400_000));
        let conn = self.conn.lock().expect("db");
        let mut stmt = conn.prepare(
            "SELECT user_id, id, type, parent_id, revision, lifecycle, payload, last_mutation_id, updated_at, created_at
             FROM items",
        )?;
        let all: Vec<(String, Item)> = stmt
            .query_map([], |r| {
                let user_id: String = r.get(0)?;
                let item = Item {
                    id: r.get(1)?,
                    item_type: r.get(2)?,
                    parent_id: r.get(3)?,
                    revision: r.get(4)?,
                    lifecycle: Lifecycle::parse(&r.get::<_, String>(5)?),
                    payload: serde_json::from_str(&r.get::<_, String>(6)?).unwrap_or(serde_json::json!({})),
                    last_mutation_id: r.get(7)?,
                    updated_at: r.get(8)?,
                    created_at: r.get(9)?,
                };
                Ok((user_id, item))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        drop(stmt);

        let mut by_parent: std::collections::HashMap<(String, Option<String>), Vec<String>> =
            std::collections::HashMap::new();
        let mut index: std::collections::HashMap<(String, String), Item> = std::collections::HashMap::new();
        for (user_id, item) in &all {
            by_parent
                .entry((user_id.clone(), item.parent_id.clone()))
                .or_default()
                .push(item.id.clone());
            index.insert((user_id.clone(), item.id.clone()), item.clone());
        }

        let mut targets: std::collections::BTreeSet<(String, String)> = std::collections::BTreeSet::new();
        for (user_id, item) in &all {
            if item.lifecycle == Lifecycle::Trashed && item.updated_at < cutoff {
                targets.insert((user_id.clone(), item.id.clone()));
            }
        }
        // Cascade still-trashed descendants so expired folders cannot leave live children.
        let mut stack: Vec<(String, String)> = targets.iter().cloned().collect();
        while let Some((user_id, id)) = stack.pop() {
            if let Some(children) = by_parent.get(&(user_id.clone(), Some(id.clone()))) {
                for child in children {
                    let Some(item) = index.get(&(user_id.clone(), child.clone())) else {
                        continue;
                    };
                    if item.lifecycle == Lifecycle::Trashed && targets.insert((user_id.clone(), child.clone())) {
                        stack.push((user_id.clone(), child.clone()));
                    }
                }
            }
        }
        drop(conn);

        let mut out = Vec::new();
        for (user_id, id) in targets {
            let Some(item) = index.get(&(user_id.clone(), id.clone())) else {
                continue;
            };
            let change = Change {
                id: item.id.clone(),
                item_type: item.item_type.clone(),
                parent_id: item.parent_id.clone(),
                base_revision: item.revision,
                client_mutation_id: format!("purge:{}", uuid::Uuid::new_v4()),
                client_time: Some(now),
                lifecycle: Lifecycle::Purged,
                payload: item.payload.clone(),
            };
            // Re-check the revision inside the write. A concurrent edit wins;
            // that row is no longer the expired trash snapshot we read.
            match self.apply_change(&user_id, &change)? {
                ApplyOutcome::Applied(committed) | ApplyOutcome::Idempotent(committed) => {
                    out.push((user_id, committed));
                }
                ApplyOutcome::Conflict(_) | ApplyOutcome::Missing => {}
            }
        }
        Ok(out)
    }
}

#[derive(Debug, Clone)]
pub struct BlobRow {
    pub id: String,
    pub user_id: String,
    pub filename: String,
    pub content_type: String,
    pub size: i64,
    pub chunk_size: i64,
    pub complete: bool,
    pub sha256: Option<String>,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Copy)]
pub struct BlobChunk {
    pub index: u32,
    pub size: i64,
}

/// Which accounts reference a blob id, and whether any of those items are still
/// live (not a purged tombstone).
#[derive(Debug, Default)]
pub struct BlobRefs {
    pub live: HashSet<(String, String)>,
    pub any: HashSet<(String, String)>,
}

impl Storage {
    pub fn insert_blob(&self, row: &BlobRow) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "INSERT INTO blobs (id, user_id, filename, content_type, size, chunk_size, complete, sha256, created_at, updated_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            params![
                row.id,
                row.user_id,
                row.filename,
                row.content_type,
                row.size,
                row.chunk_size,
                if row.complete { 1 } else { 0 },
                row.sha256,
                row.created_at,
                row.updated_at,
            ],
        )?;
        Ok(())
    }

    pub fn blob(&self, id: &str) -> Result<Option<BlobRow>, ApiError> {
        let conn = self.conn.lock().expect("db");
        let row = conn
            .query_row(
                "SELECT id, user_id, filename, content_type, size, chunk_size, complete, sha256, created_at, updated_at
                 FROM blobs WHERE id = ?",
                params![id],
                row_to_blob,
            )
            .optional()?;
        Ok(row)
    }

    pub fn touch_blob(&self, id: &str, updated_at: i64) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "UPDATE blobs SET updated_at = ? WHERE id = ?",
            params![updated_at, id],
        )?;
        Ok(())
    }

    pub fn put_chunk_record(&self, blob_id: &str, index: u32, size: i64, updated_at: i64) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "INSERT INTO blob_chunks (blob_id, idx, size) VALUES (?, ?, ?)
             ON CONFLICT(blob_id, idx) DO UPDATE SET size = excluded.size",
            params![blob_id, index, size],
        )?;
        conn.execute(
            "UPDATE blobs SET updated_at = ? WHERE id = ?",
            params![updated_at, blob_id],
        )?;
        Ok(())
    }

    pub fn blob_chunks(&self, blob_id: &str) -> Result<Vec<BlobChunk>, ApiError> {
        let conn = self.conn.lock().expect("db");
        let mut stmt = conn.prepare(
            "SELECT idx, size FROM blob_chunks WHERE blob_id = ? ORDER BY idx",
        )?;
        let rows = stmt
            .query_map(params![blob_id], |r| {
                Ok(BlobChunk {
                    index: r.get::<_, i64>(0)? as u32,
                    size: r.get(1)?,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    pub fn mark_blob_complete(&self, id: &str, sha256: &str, updated_at: i64) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute(
            "UPDATE blobs SET complete = 1, sha256 = ?, updated_at = ? WHERE id = ?",
            params![sha256, updated_at, id],
        )?;
        conn.execute("DELETE FROM blob_chunks WHERE blob_id = ?", params![id])?;
        Ok(())
    }

    pub fn delete_blob_record(&self, id: &str) -> Result<(), ApiError> {
        let conn = self.conn.lock().expect("db");
        conn.execute("DELETE FROM blob_chunks WHERE blob_id = ?", params![id])?;
        conn.execute("DELETE FROM blobs WHERE id = ?", params![id])?;
        Ok(())
    }

    pub fn list_blobs(&self) -> Result<Vec<BlobRow>, ApiError> {
        let conn = self.conn.lock().expect("db");
        let mut stmt = conn.prepare(
            "SELECT id, user_id, filename, content_type, size, chunk_size, complete, sha256, created_at, updated_at
             FROM blobs",
        )?;
        let rows = stmt.query_map([], row_to_blob)?.collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    /// Scan item payloads for `blob_id`. Live means the item is not `purged`.
    pub fn blob_refs(&self) -> Result<BlobRefs, ApiError> {
        let conn = self.conn.lock().expect("db");
        let mut stmt = conn.prepare("SELECT user_id, lifecycle, payload FROM items")?;
        let rows = stmt
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                ))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        let mut refs = BlobRefs::default();
        for (user_id, lifecycle, payload) in rows {
            let Ok(value) = serde_json::from_str::<serde_json::Value>(&payload) else {
                continue;
            };
            for blob_id in crate::blobs::blob_ids_in(&value) {
                let key = (user_id.clone(), blob_id);
                refs.any.insert(key.clone());
                if lifecycle != "purged" {
                    refs.live.insert(key);
                }
            }
        }
        Ok(refs)
    }
}

fn row_to_blob(r: &rusqlite::Row<'_>) -> rusqlite::Result<BlobRow> {
    let sha: Option<String> = r.get(7)?;
    Ok(BlobRow {
        id: r.get(0)?,
        user_id: r.get(1)?,
        filename: r.get(2)?,
        content_type: r.get(3)?,
        size: r.get(4)?,
        chunk_size: r.get(5)?,
        complete: r.get::<_, i64>(6)? != 0,
        sha256: sha.filter(|s| !s.is_empty()),
        created_at: r.get(8)?,
        updated_at: r.get(9)?,
    })
}


fn row_to_item(r: &rusqlite::Row<'_>) -> rusqlite::Result<Item> {
    let payload: String = r.get(5)?;
    let payload = serde_json::from_str(&payload).unwrap_or(serde_json::json!({}));
    let lifecycle: String = r.get(4)?;
    Ok(Item {
        id: r.get(0)?,
        item_type: r.get(1)?,
        parent_id: r.get(2)?,
        revision: r.get(3)?,
        lifecycle: Lifecycle::parse(&lifecycle),
        payload,
        last_mutation_id: r.get(6)?,
        updated_at: r.get(7)?,
        created_at: r.get(8)?,
    })
}
