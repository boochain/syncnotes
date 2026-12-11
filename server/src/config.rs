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
        }
    }
}

impl FromRef<ServerConfig> for u32 {
    fn from_ref(input: &ServerConfig) -> Self {
        input.trash_retention_days
    }
}
