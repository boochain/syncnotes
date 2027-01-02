//! Self-hosted client hot-update manifest and binary streaming (`/v1/updates`).
//!
//! When an operator places client packages (`SyncNotes-vX.Y.Z-android.apk`,
//! `SyncNotes-vX.Y.Z-windows-x64.zip`, `SyncNotes-vX.Y.Z-linux-x64.tar.gz`, etc.)
//! inside `<data_dir>/updates/`, clients connected to this server can discover
//! and download verified updates directly at LAN / domestic mirror speed, with
//! automatic fallback to GitHub Releases when `<data_dir>/updates/` is empty.

use std::fs::{self, File};
use std::io::Read;
use std::path::{Path, PathBuf};

use axum::body::Body;
use axum::extract::{Path as AxPath, State};
use axum::http::{header, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::Serialize;
use serde_json::json;
use sha2::{Digest, Sha256};
use tokio::sync::mpsc;
use tokio_stream::wrappers::ReceiverStream;

use crate::protocol::{PROTOCOL_NAME, SERVER_VERSION};
use crate::state::AppState;

#[derive(Debug, Clone, Serialize)]
pub struct UpdateAsset {
    pub name: String,
    pub platform: String,
    pub size: u64,
    pub sha256: String,
    pub path: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct UpdatesManifest {
    pub server_version: String,
    pub protocol: String,
    pub assets: Vec<UpdateAsset>,
}

fn updates_dir(data_dir: &Path) -> PathBuf {
    data_dir.join("updates")
}

fn valid_asset_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 160
        && !name.starts_with('.')
        && !name.contains("..")
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-' | '+'))
}

fn platform_for(name: &str) -> Option<&'static str> {
    let lower = name.to_ascii_lowercase();
    if lower.contains("server") || lower.contains("-web-") || lower.contains("web.zip") {
        return None;
    }
    if lower.ends_with(".apk") {
        Some("android")
    } else if lower.contains("windows") && (lower.ends_with(".zip") || lower.ends_with(".exe") || lower.ends_with(".msi")) {
        Some("windows")
    } else if lower.contains("linux") && (lower.ends_with(".tar.gz") || lower.ends_with(".appimage") || lower.ends_with(".deb")) {
        Some("linux")
    } else if lower.contains("macos") && (lower.ends_with(".dmg") || lower.ends_with(".zip")) {
        Some("macos")
    } else {
        None
    }
}

fn sha256_of_file(path: &Path) -> std::io::Result<String> {
    let sidecar = PathBuf::from(format!("{}.sha256", path.display()));
    if let Ok(raw) = fs::read_to_string(&sidecar) {
        if let Some(first) = raw.split_whitespace().next() {
            if first.len() == 64 && first.chars().all(|c| c.is_ascii_hexdigit()) {
                return Ok(first.to_ascii_lowercase());
            }
        }
    }
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex::encode(hasher.finalize()))
}

pub async fn list(State(state): State<AppState>) -> Json<UpdatesManifest> {
    let dir = updates_dir(&state.inner.data_dir);
    let assets = tokio::task::spawn_blocking(move || scan_assets(&dir))
        .await
        .unwrap_or_default();
    Json(UpdatesManifest {
        server_version: SERVER_VERSION.to_string(),
        protocol: PROTOCOL_NAME.to_string(),
        assets,
    })
}

fn scan_assets(dir: &Path) -> Vec<UpdateAsset> {
    let Ok(entries) = fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for entry in entries.flatten() {
        let Ok(name) = entry.file_name().into_string() else {
            continue;
        };
        if !valid_asset_name(&name) {
            continue;
        }
        let Some(platform) = platform_for(&name) else {
            continue;
        };
        let path = entry.path();
        let Ok(meta) = fs::metadata(&path) else {
            continue;
        };
        if !meta.is_file() || meta.len() == 0 {
            continue;
        }
        let Ok(sha256) = sha256_of_file(&path) else {
            continue;
        };
        out.push(UpdateAsset {
            path: format!("/v1/updates/{name}"),
            name,
            platform: platform.to_string(),
            size: meta.len(),
            sha256,
        });
    }
    out.sort_by(|a, b| a.name.cmp(&b.name));
    out
}

pub async fn download(
    State(state): State<AppState>,
    AxPath(filename): AxPath<String>,
) -> Response {
    if !valid_asset_name(&filename) || platform_for(&filename).is_none() {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "无效的更新包文件名" })),
        )
            .into_response();
    }
    let path = updates_dir(&state.inner.data_dir).join(&filename);
    let Ok(meta) = fs::metadata(&path) else {
        return (
            StatusCode::NOT_FOUND,
            Json(json!({ "error": "服务器上没有此更新包" })),
        )
            .into_response();
    };
    if !meta.is_file() {
        return (
            StatusCode::NOT_FOUND,
            Json(json!({ "error": "服务器上没有此更新包" })),
        )
            .into_response();
    }
    let content_type = if filename.to_ascii_lowercase().ends_with(".apk") {
        "application/vnd.android.package-archive"
    } else {
        "application/octet-stream"
    };
    let (tx, rx) = mpsc::channel::<Result<axum::body::Bytes, std::io::Error>>(8);
    tokio::task::spawn_blocking(move || {
        let mut file = match File::open(&path) {
            Ok(f) => f,
            Err(e) => {
                let _ = tx.blocking_send(Err(e));
                return;
            }
        };
        let mut buf = vec![0u8; 64 * 1024];
        loop {
            match file.read(&mut buf) {
                Ok(0) => break,
                Ok(n) => {
                    if tx
                        .blocking_send(Ok(axum::body::Bytes::copy_from_slice(&buf[..n])))
                        .is_err()
                    {
                        break;
                    }
                }
                Err(e) => {
                    let _ = tx.blocking_send(Err(e));
                    break;
                }
            }
        }
    });
    Response::builder()
        .status(StatusCode::OK)
        .header(header::CONTENT_TYPE, content_type)
        .header(header::CONTENT_LENGTH, meta.len().to_string())
        .body(Body::from_stream(ReceiverStream::new(rx)))
        .unwrap_or_else(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())
}
