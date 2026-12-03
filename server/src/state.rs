use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use tokio::sync::{broadcast, Mutex};

use crate::config::ServerConfig;
use crate::protocol::ServerMessage;
use crate::rate_limit::RateLimiter;
use crate::storage::Storage;
use crate::transport::{SessionStore, TransportIdentity};

/// Live connections for a user, used to fan out `apply` / `conflict`.
#[derive(Clone, Default)]
pub struct SyncHub {
    inner: Arc<Mutex<HashMap<String, broadcast::Sender<ServerMessage>>>>,
}

impl SyncHub {
    pub async fn subscribe(&self, user_id: &str) -> broadcast::Receiver<ServerMessage> {
        let mut map = self.inner.lock().await;
        if let Some(tx) = map.get(user_id) {
            return tx.subscribe();
        }
        let (tx, rx) = broadcast::channel(64);
        map.insert(user_id.to_string(), tx);
        rx
    }

    pub async fn publish(&self, user_id: &str, msg: ServerMessage) {
        let map = self.inner.lock().await;
        if let Some(tx) = map.get(user_id) {
            let _ = tx.send(msg);
        }
    }
}

pub struct AppStateInner {
    pub config: ServerConfig,
    pub data_dir: PathBuf,
    pub identity: TransportIdentity,
    pub sessions: SessionStore,
    pub db: Storage,
    pub login_limit: RateLimiter,
    pub hub: SyncHub,
}

#[derive(Clone)]
pub struct AppState {
    pub inner: Arc<AppStateInner>,
}

impl AppState {
    pub fn open(config: ServerConfig) -> Result<Self, String> {
        let data_dir = config
            .data_dir
            .clone()
            .unwrap_or_else(default_data_dir);
        std::fs::create_dir_all(&data_dir)
            .map_err(|e| format!("无法创建数据目录 {}: {e}", data_dir.display()))?;
        let identity = TransportIdentity::load_or_create(&data_dir.join("transport.key"))
            .map_err(|e| format!("无法加载传输密钥: {e}"))?;
        let db = Storage::open(&data_dir.join("syncnotes.db"))
            .map_err(|e| format!("无法打开数据库: {e}"))?;
        Ok(Self {
            inner: Arc::new(AppStateInner {
                config,
                data_dir,
                identity,
                sessions: SessionStore::new(),
                db,
                login_limit: RateLimiter::login(),
                hub: SyncHub::default(),
            }),
        })
    }

    pub fn config(&self) -> &ServerConfig {
        &self.inner.config
    }

    pub fn identity(&self) -> &TransportIdentity {
        &self.inner.identity
    }

    pub fn sessions(&self) -> &SessionStore {
        &self.inner.sessions
    }

    pub fn db(&self) -> &Storage {
        &self.inner.db
    }

    pub fn login_limit(&self) -> &RateLimiter {
        &self.inner.login_limit
    }

    pub fn hub(&self) -> &SyncHub {
        &self.inner.hub
    }
}

/// A directory that will not accidentally open a v0.8 `syncnotes.db`.
pub fn default_data_dir() -> PathBuf {
    if let Some(custom) = std::env::var_os("SYNCNOTES_DATA") {
        return PathBuf::from(custom);
    }
    if let Some(xdg) = std::env::var_os("XDG_DATA_HOME") {
        return Path::new(&xdg).join("syncnotes-9");
    }
    if let Some(home) = std::env::var_os("HOME") {
        return Path::new(&home).join(".local/share/syncnotes-9");
    }
    if let Some(profile) = std::env::var_os("ProgramData") {
        return Path::new(&profile).join("SyncNotes9");
    }
    PathBuf::from("syncnotes-9-data")
}
