use std::path::PathBuf;

use axum::extract::FromRef;

/// Process configuration. Persistence and secrets arrive in later milestones.
#[derive(Debug, Clone)]
pub struct ServerConfig {
    pub bind: String,
    pub data_dir: Option<PathBuf>,
    pub allow_register: bool,
    pub trash_retention_days: u32,
}

impl Default for ServerConfig {
    fn default() -> Self {
        Self {
            bind: "0.0.0.0:7700".into(),
            data_dir: None,
            allow_register: true,
            trash_retention_days: 30,
        }
    }
}

impl FromRef<ServerConfig> for u32 {
    fn from_ref(input: &ServerConfig) -> Self {
        input.trash_retention_days
    }
}
