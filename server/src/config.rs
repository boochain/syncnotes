use std::path::PathBuf;

use axum::extract::FromRef;

/// Process configuration. Persistence and secrets arrive in later milestones.
#[derive(Debug, Clone)]
pub struct ServerConfig {
    pub bind: String,
    pub data_dir: Option<PathBuf>,
    pub allow_register: bool,
    pub trash_retention_days: u32,
    /// Advertise `_syncnotes._tcp` on the LAN. Never changes a firewall.
    pub mdns: bool,
    pub mdns_name: String,
    /// Explicit legacy v0.8 data directory (`syncnotes.db` + `files/` or `syncnotes-files/`).
    pub migrate_v08_dir: Option<PathBuf>,
    /// Automatically discover and migrate a sibling v0.8 data directory once (e.g. `/var/lib/syncnotes` alongside `/var/lib/syncnotes-9`).
    pub auto_migrate_v08: bool,
}

impl Default for ServerConfig {
    fn default() -> Self {
        Self {
            bind: "0.0.0.0:7700".into(),
            data_dir: None,
            allow_register: true,
            trash_retention_days: 30,
            mdns: true,
            mdns_name: "SyncNotes".into(),
            migrate_v08_dir: None,
            auto_migrate_v08: true,
        }
    }
}

impl FromRef<ServerConfig> for u32 {
    fn from_ref(input: &ServerConfig) -> Self {
        input.trash_retention_days
    }
}
