//! Offline / side-by-side admin and rescue commands.
//!
//! These open the same v0.9 data directory as the running server (WAL) and
//! can be used while the server is running. They never talk to a v0.8
//! database. After a restore, a `resync` signal is queued so a running
//! server can notify connected devices.

use std::path::PathBuf;

use clap::{Parser, Subcommand};

use crate::auth::hash_secret;
use crate::backup::{
    pack_user, read_zip_file, restore_user, suggested_filename, write_zip_file,
};
use crate::config::ServerConfig;
use crate::state::{default_data_dir, AppState};

#[derive(Parser, Debug)]
pub struct AdminArgs {
    /// Data directory (the v0.9 `syncnotes-9` dir, not a v0.8 `--db` path).
    #[arg(long, env = "SYNCNOTES_DATA", global = true)]
    pub data_dir: Option<PathBuf>,

    #[command(subcommand)]
    pub command: AdminCommand,
}

#[derive(Subcommand, Debug)]
pub enum AdminCommand {
    /// List usernames and ids
    ListUsers,
    /// Reset a user's password and require a change on next login
    ResetPassword {
        #[arg(long)]
        username: String,
        #[arg(long)]
        password: String,
        /// Force a password change after the next login (default true)
        #[arg(long, default_value_t = true, action = clap::ArgAction::Set)]
        must_change: bool,
    },
    /// Write a `syncnotes-backup-9` zip of one account
    Backup {
        #[arg(long)]
        username: String,
        #[arg(long, short = 'o')]
        output: PathBuf,
    },
    /// Same format as `backup`
    Export {
        #[arg(long)]
        username: String,
        #[arg(long, short = 'o')]
        output: PathBuf,
    },
    /// Restore a `syncnotes-backup-9` zip into an existing account
    Restore {
        #[arg(long)]
        username: String,
        #[arg(long, short = 'i')]
        input: PathBuf,
    },
    /// Opt-in import of a v0.8 `syncnotes-export` zip. Does not open a v0.8 data directory.
    ImportV08 {
        #[arg(long)]
        username: String,
        #[arg(long, short = 'i')]
        input: PathBuf,
    },
    /// Idempotently migrate all accounts, password hashes, items, and attachments from a v0.8 data directory.
    MigrateV08 {
        /// Path to the v0.8 data directory (or `syncnotes.db`). Omit to auto-discover sibling `/var/lib/syncnotes`.
        #[arg(long, short = 'f')]
        from: Option<PathBuf>,
    },
}

fn open_state(data_dir: Option<PathBuf>) -> Result<AppState, String> {
    let data_dir = data_dir.unwrap_or_else(default_data_dir);
    let config = ServerConfig {
        data_dir: Some(data_dir),
        auto_migrate_v08: false,
        ..ServerConfig::default()
    };
    AppState::open(config)
}

fn require_user(state: &AppState, username: &str) -> Result<crate::storage::User, String> {
    state
        .db()
        .user_by_username(username)
        .map_err(|e| e.to_string())?
        .ok_or_else(|| format!("找不到用户 {username}"))
}

pub fn run(args: AdminArgs) -> Result<(), String> {
    let state = open_state(args.data_dir)?;
    match args.command {
        AdminCommand::ListUsers => {
            let users = state.db().list_users().map_err(|e| e.to_string())?;
            if users.is_empty() {
                println!("（没有用户）");
                return Ok(());
            }
            println!("username\tid\tmust_change_password");
            for user in users {
                println!(
                    "{}\t{}\t{}",
                    user.username, user.id, user.must_change_password
                );
            }
            Ok(())
        }
        AdminCommand::ResetPassword {
            username,
            password,
            must_change,
        } => {
            if password.len() < 8 {
                return Err("密码至少 8 个字符".into());
            }
            let user = require_user(&state, &username)?;
            let hash = hash_secret(&password).map_err(|e| e.to_string())?;
            state
                .db()
                .set_password_and_recovery(&user.id, &hash, None, must_change)
                .map_err(|e| e.to_string())?;
            state
                .db()
                .revoke_user_sessions(&user.id)
                .map_err(|e| e.to_string())?;
            println!(
                "已重置 {username} 的密码{}",
                if must_change {
                    "，下次登录需要修改密码"
                } else {
                    ""
                }
            );
            Ok(())
        }
        AdminCommand::Backup { username, output } | AdminCommand::Export { username, output } => {
            let user = require_user(&state, &username)?;
            let pack = pack_user(state.db(), &state.inner.data_dir, &user, "admin")
                .map_err(|e| e.to_string())?;
            let path = if output.is_dir() {
                output.join(suggested_filename(&user.username))
            } else {
                output
            };
            write_zip_file(&path, &pack).map_err(|e| e.to_string())?;
            println!("已写出 {}（{} 条）", path.display(), pack.items.len());
            Ok(())
        }
        AdminCommand::Restore { username, input } => {
            let user = require_user(&state, &username)?;
            let pack = read_zip_file(&input).map_err(|e| e.to_string())?;
            let latest =
                restore_user(state.db(), &state.inner.data_dir, &user, &pack).map_err(|e| e.to_string())?;
            println!(
                "已恢复到 {username}（{} 条，游标 r:{latest}）。用户名和密码未改动。正在运行的服务器会向已连接设备广播 resync。",
                pack.items.len()
            );
            Ok(())
        }
        AdminCommand::ImportV08 { username, input } => {
            let user = require_user(&state, &username)?;
            let bytes = std::fs::read(&input).map_err(|e| format!("无法读取 {}: {e}", input.display()))?;
            let pack = crate::import_v08::convert_zip(&bytes).map_err(|e| e.to_string())?;
            let files = pack.files.len();
            let items = pack.items.len();
            let latest =
                restore_user(state.db(), &state.inner.data_dir, &user, &pack).map_err(|e| e.to_string())?;
            println!(
                "已从 v0.8 备份导入到 {username}（{items} 条，{files} 个附件，游标 r:{latest}）。没有打开 v0.8 数据目录，用户名和密码未改动。"
            );
            Ok(())
        }
        AdminCommand::MigrateV08 { from } => {
            let source = match from {
                Some(p) => p,
                None => crate::migrate_v08::discover_v08_dir(&state.inner.data_dir)
                    .ok_or_else(|| "未自动发现相邻的 v0.8 数据目录，请通过 --from 指定路径".to_string())?,
            };
            let sum = crate::migrate_v08::migrate_from_dir(state.db(), &state.inner.data_dir, &source)?;
            println!(
                "v0.8 数据迁移完成（来源 {}）：新迁移 {} 个账号（已存在跳过 {} 个），写入 {} 条数据，迁移 {} 个附件（缺失 {} 个）。原账号与密码可直接登录。",
                sum.source_dir.display(),
                sum.migrated_users,
                sum.skipped_users,
                sum.migrated_items,
                sum.migrated_blobs,
                sum.missing_blobs
            );
            Ok(())
        }
    }
}
