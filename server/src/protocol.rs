//! Protocol types for syncnotes-9.
//!
//! This is not a compatibility layer for the v0.8 protocol.

use serde::{Deserialize, Serialize};
use serde_json::Value;

/// Wire identifier. Clients that only speak v0.8 protocol 3 must refuse this.
pub const PROTOCOL_NAME: &str = "syncnotes-9";

/// Revision of syncnotes-9 itself. Starts at 1; not related to v0.8's `protocol: 3`.
pub const PROTOCOL_VERSION: u32 = 1;

/// Server / cargo package version reported by `/health`.
pub const SERVER_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Name of the application-layer transport. Not `syncnotes-seal-v1`.
pub const TRANSPORT_NAME: &str = "syncnotes-9-transport";

pub const ACCESS_TTL_SECS: u64 = 15 * 60;
pub const REFRESH_TTL_SECS: u64 = 30 * 24 * 60 * 60;
pub const SESSION_TTL_SECS: u64 = 12 * 60 * 60;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct TransportInfo {
    pub name: String,
    /// X25519 static public key, standard base64. Not a secret.
    #[serde(rename = "pub")]
    pub pub_key: String,
    /// SHA-256 of the raw public key, lowercase hex. Clients pin this.
    pub pin: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct HealthResponse {
    pub status: String,
    pub version: String,
    pub protocol: String,
    pub protocol_version: u32,
    pub trash_retention_days: u32,
    pub transport: TransportInfo,
}

impl HealthResponse {
    pub fn ok(trash_retention_days: u32, transport: TransportInfo) -> Self {
        Self {
            status: "ok".into(),
            version: SERVER_VERSION.into(),
            protocol: PROTOCOL_NAME.into(),
            protocol_version: PROTOCOL_VERSION,
            trash_retention_days,
            transport,
        }
    }
}

/// Lifecycle of a synced item. An explicit enum, not a triple-meaning timestamp.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Lifecycle {
    Active,
    Trashed,
    Purged,
}

impl Lifecycle {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Active => "active",
            Self::Trashed => "trashed",
            Self::Purged => "purged",
        }
    }

    pub fn parse(s: &str) -> Self {
        match s {
            "trashed" => Self::Trashed,
            "purged" => Self::Purged,
            _ => Self::Active,
        }
    }
}

/// A committed item snapshot (`apply` payload).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Item {
    pub id: String,
    #[serde(rename = "type")]
    pub item_type: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub parent_id: Option<String>,
    pub revision: u64,
    pub lifecycle: Lifecycle,
    pub payload: Value,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub last_mutation_id: Option<String>,
    pub updated_at: i64,
    pub created_at: i64,
}

/// A client-proposed change in a `push`.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Change {
    pub id: String,
    #[serde(rename = "type")]
    pub item_type: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub parent_id: Option<String>,
    /// The revision this change is based on. `0` means "this id does not exist yet".
    pub base_revision: u64,
    pub client_mutation_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub client_time: Option<i64>,
    pub lifecycle: Lifecycle,
    pub payload: Value,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientMessage {
    Hello {
        access_token: String,
        device_id: String,
    },
    Push {
        changes: Vec<Change>,
    },
    Pull {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        cursor: Option<String>,
    },
    Ack {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        revision: Option<u64>,
    },
    Ping,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ServerMessage {
    HelloOk {
        user_id: String,
        username: String,
        must_change_password: bool,
    },
    HelloError {
        message: String,
    },
    Apply {
        item: Item,
    },
    Conflict {
        server: Item,
        rejected: Change,
    },
    PullComplete {
        cursor: String,
    },
    Resync {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        cursor: Option<String>,
    },
    Error {
        message: String,
    },
    Pong,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AuthResponse {
    pub user_id: String,
    pub username: String,
    pub access_token: String,
    pub access_expires_in: u64,
    pub refresh_token: String,
    pub refresh_expires_in: u64,
    pub must_change_password: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub recovery_code: Option<String>,
}

/// Encode a revision as an opaque cursor. The format may change later.
pub fn cursor_from_revision(rev: u64) -> String {
    format!("r:{rev}")
}

pub fn revision_from_cursor(cursor: Option<&str>) -> Result<u64, String> {
    match cursor {
        None => Ok(0),
        Some("") => Ok(0),
        Some(s) => match s.strip_prefix("r:") {
            Some(rest) => rest
                .parse::<u64>()
                .map_err(|_| "无效的同步游标".into()),
            None => Err("无效的同步游标".into()),
        },
    }
}
