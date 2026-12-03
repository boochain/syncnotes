//! Protocol types for syncnotes-9.
//!
//! These structs document the shape that M1 will implement. They are not a
//! compatibility layer for the v0.8 protocol.

use serde::{Deserialize, Serialize};

/// Wire identifier. Clients that only speak v0.8 protocol 3 must refuse this.
pub const PROTOCOL_NAME: &str = "syncnotes-9";

/// Revision of syncnotes-9 itself. Starts at 1; not related to v0.8's `protocol: 3`.
pub const PROTOCOL_VERSION: u32 = 1;

/// Server / cargo package version reported by `/health`.
pub const SERVER_VERSION: &str = env!("CARGO_PKG_VERSION");

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct HealthResponse {
    pub status: String,
    pub version: String,
    pub protocol: String,
    pub protocol_version: u32,
    pub trash_retention_days: u32,
}

impl HealthResponse {
    pub fn ok(trash_retention_days: u32) -> Self {
        Self {
            status: "ok".into(),
            version: SERVER_VERSION.into(),
            protocol: PROTOCOL_NAME.into(),
            protocol_version: PROTOCOL_VERSION,
            trash_retention_days,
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

/// Identity of a synced item. `type` is stored verbatim; unknown types must
/// round-trip and must never be rewritten as "unknown".
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ItemHeader {
    pub id: String,
    #[serde(rename = "type")]
    pub item_type: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub parent_id: Option<String>,
    pub revision: u64,
    pub lifecycle: Lifecycle,
}
