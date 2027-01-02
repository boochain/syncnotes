//! Chunked blob upload and ranged download (`/v1/blobs`).
//!
//! File bytes do not travel on the WebSocket and are not base64'd inside
//! `/v1/call`. Each request is sealed with the `syncnotes-9-transport` session
//! key (ChaCha20-Poly1305). The access token sits inside that seal, so a LAN
//! `http://` hop does not see tokens or file bytes in the clear.
//!
//! Wire:
//! - Header `X-SyncNotes-Session` selects the session.
//! - `POST` / `PUT` body is `12-byte nonce || ciphertext`. AAD is
//!   `"{METHOD} {path}"` (for example `PUT /v1/blobs/{id}/chunks/0`).
//! - `POST /v1/blobs` and `POST .../complete` plaintext is JSON, including
//!   `authorization`.
//! - `PUT .../chunks/{index}` plaintext is `SN9C || u32le header_len ||
//!   header JSON || raw chunk`.
//! - `GET` carries the sealed JSON `{"authorization":"Bearer …"}` in
//!   `X-SyncNotes-Seal` (standard base64 of `nonce || ciphertext`), AAD
//!   `GET {path}`. The body is a sequence of frames:
//!   `u32le sealed_len || nonce || ciphertext`, AAD
//!   `GET {path} {start}-{end} frame {i}` where `start`/`end` are inclusive
//!   plaintext offsets. Response headers `X-SyncNotes-Total`,
//!   `X-SyncNotes-Start` and `X-SyncNotes-End` repeat those offsets.
//!
//! Incomplete uploads are deleted after [`INCOMPLETE_TTL_MS`] of inactivity.
//! A purged item's bytes are removed once nothing live still references the
//! blob.

use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

use axum::body::Body;
use axum::extract::{Path as AxPath, State};
use axum::http::{HeaderMap, StatusCode, Uri};
use axum::response::{IntoResponse, Response};
use axum::Json;
use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use tokio::sync::mpsc;
use tokio_stream::wrappers::ReceiverStream;

use crate::auth;
use crate::error::ApiError;
use crate::state::AppState;
use crate::storage::{BlobRow, Storage};
use crate::transport::{self, now_ms};

pub const CHUNK_SIZE: u64 = 4 * 1024 * 1024;
pub const MAX_FILE_BYTES: u64 = 4 * 1024 * 1024 * 1024;
pub const INCOMPLETE_TTL_MS: i64 = 24 * 60 * 60 * 1000;
/// Orphan completed blobs (uploaded, never attached to an item) live this long.
pub const ORPHAN_TTL_MS: i64 = 24 * 60 * 60 * 1000;
pub const MAX_REQUEST_BODY: usize = (CHUNK_SIZE as usize) + 64 * 1024;
const DOWNLOAD_FRAME: usize = 1024 * 1024;
const CHUNK_MAGIC: &[u8] = b"SN9C";
const MAX_HEADER: usize = 8 * 1024;

pub fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 80
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

fn blob_root(data_dir: &Path, user_id: &str, blob_id: &str) -> PathBuf {
    data_dir.join("blobs").join(user_id).join(blob_id)
}

fn chunk_file(dir: &Path, index: u32) -> PathBuf {
    dir.join("chunks").join(index.to_string())
}

fn data_file(dir: &Path) -> PathBuf {
    dir.join("data")
}

fn aad(method: &str, path: &str) -> String {
    format!("{method} {path}")
}

fn json_error(err: ApiError) -> Response {
    (err.status(), Json(err.body())).into_response()
}

fn session_key(state: &AppState, headers: &HeaderMap) -> Result<[u8; 32], ApiError> {
    let sid = headers
        .get("x-syncnotes-session")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    if sid.is_empty() {
        return Err(ApiError::unauthorized("需要传输会话"));
    }
    state
        .sessions()
        .get(sid)
        .map_err(|_| ApiError::unauthorized("会话已失效，请重新握手"))
}

fn unseal(key: &[u8; 32], packed: &[u8], aad_text: &str) -> Result<Vec<u8>, ApiError> {
    transport::open_raw(key, packed, aad_text.as_bytes())
        .map_err(|_| ApiError::bad("传输信封无效"))
}

fn seal_json(key: &[u8; 32], value: &Value, aad_text: &str) -> Result<Vec<u8>, ApiError> {
    let plain = serde_json::to_vec(value).map_err(|e| ApiError::internal(e.to_string()))?;
    transport::seal_raw(key, &plain, aad_text.as_bytes()).map_err(|_| ApiError::internal("无法密封响应"))
}

fn sealed_ok(key: &[u8; 32], value: &Value, aad_text: &str, status: StatusCode) -> Response {
    match seal_json(key, value, aad_text) {
        Ok(bytes) => (
            status,
            [(axum::http::header::CONTENT_TYPE, "application/octet-stream")],
            bytes,
        )
            .into_response(),
        Err(e) => json_error(e),
    }
}

#[derive(Debug, Deserialize)]
struct CreateBody {
    authorization: String,
    size: u64,
    filename: String,
    #[serde(default)]
    content_type: String,
    #[serde(default)]
    id: Option<String>,
}

#[derive(Debug, Deserialize)]
struct AuthBody {
    authorization: String,
}

fn bearer_user(state: &AppState, authorization: &str) -> Result<crate::storage::AccessRow, ApiError> {
    auth::require_user(state, Some(authorization))
}

fn clean_filename(name: &str) -> Result<String, ApiError> {
    let name = name.trim();
    if name.is_empty() || name.chars().count() > 240 {
        return Err(ApiError::bad("文件名无效"));
    }
    if name.contains(['/', '\\', '\0', '\r', '\n']) {
        return Err(ApiError::bad("文件名无效"));
    }
    Ok(name.to_string())
}

fn clean_type(raw: &str) -> String {
    let t = raw.trim();
    if t.is_empty() || t.len() > 127 || t.contains(['\r', '\n', '\0']) {
        "application/octet-stream".into()
    } else {
        t.to_string()
    }
}

fn expected_chunk_len(size: u64, chunk_size: u64, index: u32) -> Option<u64> {
    if chunk_size == 0 || size == 0 {
        return None;
    }
    let count = size.div_ceil(chunk_size);
    if u64::from(index) >= count {
        return None;
    }
    let start = u64::from(index) * chunk_size;
    Some(start.saturating_add(chunk_size).min(size) - start)
}

fn split_chunk_plain(plain: &[u8]) -> Result<(AuthBody, &[u8]), ApiError> {
    if plain.len() < 8 || &plain[..4] != CHUNK_MAGIC {
        return Err(ApiError::bad("分片格式不正确"));
    }
    let header_len = u32::from_le_bytes(plain[4..8].try_into().unwrap()) as usize;
    if header_len > MAX_HEADER || plain.len() < 8 + header_len {
        return Err(ApiError::bad("分片格式不正确"));
    }
    let header: AuthBody = serde_json::from_slice(&plain[8..8 + header_len])
        .map_err(|_| ApiError::bad("分片缺少授权"))?;
    Ok((header, &plain[8 + header_len..]))
}

pub async fn create(
    State(state): State<AppState>,
    uri: Uri,
    headers: HeaderMap,
    body: axum::body::Bytes,
) -> Response {
    let key = match session_key(&state, &headers) {
        Ok(k) => k,
        Err(e) => return json_error(e),
    };
    let bound = aad("POST", uri.path());
    let plain = match unseal(&key, &body, &bound) {
        Ok(p) => p,
        Err(e) => return json_error(e),
    };
    match create_plain(&state, &plain) {
        Ok(value) => sealed_ok(&key, &value, &bound, StatusCode::OK),
        Err(e) => json_error(e),
    }
}

fn create_plain(state: &AppState, plain: &[u8]) -> Result<Value, ApiError> {
    let body: CreateBody = serde_json::from_slice(plain).map_err(|_| ApiError::bad("请求格式不正确"))?;
    let access = bearer_user(state, &body.authorization)?;
    if body.size > MAX_FILE_BYTES {
        return Err(ApiError::bad("文件超过 4 GB 上限"));
    }
    let filename = clean_filename(&body.filename)?;
    let content_type = clean_type(&body.content_type);
    let id = match body.id {
        Some(id) => {
            if !valid_id(&id) {
                return Err(ApiError::bad("blob id 无效"));
            }
            id
        }
        None => uuid::Uuid::new_v4().to_string(),
    };
    if let Some(existing) = state.db().blob(&id)? {
        if existing.user_id != access.user_id {
            return Err(ApiError::forbidden("无权使用这个文件"));
        }
        if existing.size != body.size as i64 {
            return Err(ApiError::conflict("续传的大小与最初声明不一致"));
        }
        if existing.complete {
            // A retry after the `complete` response was lost: report it done
            // so the client can attach the blob instead of failing forever.
            return Ok(json!({
                "id": existing.id,
                "chunk_size": existing.chunk_size,
                "size": existing.size,
                "complete": true,
                "sha256": existing.sha256,
                "chunks": [],
            }));
        }
        let received: Vec<u32> = state
            .db()
            .blob_chunks(&existing.id)?
            .into_iter()
            .filter(|c| expected_chunk_len(body.size, existing.chunk_size as u64, c.index) == Some(c.size as u64))
            .map(|c| c.index)
            .collect();
        return Ok(json!({
            "id": existing.id,
            "chunk_size": existing.chunk_size,
            "size": existing.size,
            "complete": false,
            "chunks": received,
        }));
    }
    let now = now_ms();
    let row = BlobRow {
        id: id.clone(),
        user_id: access.user_id.clone(),
        filename,
        content_type,
        size: body.size as i64,
        chunk_size: CHUNK_SIZE as i64,
        complete: false,
        sha256: None,
        created_at: now,
        updated_at: now,
    };
    state.db().insert_blob(&row)?;
    let dir = blob_root(&state.inner.data_dir, &access.user_id, &id);
    fs::create_dir_all(dir.join("chunks")).map_err(|e| ApiError::internal(e.to_string()))?;
    Ok(json!({
        "id": id,
        "chunk_size": CHUNK_SIZE,
        "size": body.size,
        "complete": false,
        "chunks": [],
    }))
}

pub async fn put_chunk(
    State(state): State<AppState>,
    AxPath((id, index)): AxPath<(String, u32)>,
    uri: Uri,
    headers: HeaderMap,
    body: axum::body::Bytes,
) -> Response {
    let key = match session_key(&state, &headers) {
        Ok(k) => k,
        Err(e) => return json_error(e),
    };
    let bound = aad("PUT", uri.path());
    let plain = match unseal(&key, &body, &bound) {
        Ok(p) => p,
        Err(e) => return json_error(e),
    };
    let res = tokio::task::spawn_blocking(move || put_chunk_plain(&state, &id, index, &plain))
        .await
        .map_err(|e| ApiError::internal(e.to_string()));
    match res {
        Ok(Ok(value)) => sealed_ok(&key, &value, &bound, StatusCode::OK),
        Ok(Err(e)) | Err(e) => json_error(e),
    }
}

fn put_chunk_plain(state: &AppState, id: &str, index: u32, plain: &[u8]) -> Result<Value, ApiError> {
    if !valid_id(id) {
        return Err(ApiError::bad("blob id 无效"));
    }
    let (header, chunk) = split_chunk_plain(plain)?;
    let access = bearer_user(state, &header.authorization)?;
    let blob = state
        .db()
        .blob(id)?
        .ok_or_else(|| ApiError::bad("找不到这个文件"))?;
    if blob.user_id != access.user_id {
        return Err(ApiError::forbidden("无权上传这个文件"));
    }
    if blob.complete {
        return Err(ApiError::conflict("文件已经上传完成"));
    }
    let expected = expected_chunk_len(blob.size as u64, blob.chunk_size as u64, index)
        .ok_or_else(|| ApiError::bad("分片序号超出范围"))?;
    if chunk.len() as u64 != expected {
        return Err(ApiError::bad(format!(
            "分片 {index} 的长度应为 {expected} 字节"
        )));
    }
    let dir = blob_root(&state.inner.data_dir, &blob.user_id, id);
    let path = chunk_file(&dir, index);
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| ApiError::internal(e.to_string()))?;
    }
    let tmp = path.with_extension(format!("{}.partial", uuid::Uuid::new_v4()));
    {
        let mut file = File::create(&tmp).map_err(|e| ApiError::internal(e.to_string()))?;
        file.write_all(chunk).map_err(|e| ApiError::internal(e.to_string()))?;
        file.sync_all().map_err(|e| ApiError::internal(e.to_string()))?;
    }
    if let Err(e) = fs::rename(&tmp, &path) {
        let _ = fs::remove_file(&tmp);
        return Err(ApiError::internal(e.to_string()));
    }
    state
        .db()
        .put_chunk_record(id, index, chunk.len() as i64, now_ms())?;
    Ok(json!({ "ok": true, "index": index }))
}

pub async fn complete(
    State(state): State<AppState>,
    AxPath(id): AxPath<String>,
    uri: Uri,
    headers: HeaderMap,
    body: axum::body::Bytes,
) -> Response {
    let key = match session_key(&state, &headers) {
        Ok(k) => k,
        Err(e) => return json_error(e),
    };
    let bound = aad("POST", uri.path());
    let plain = match unseal(&key, &body, &bound) {
        Ok(p) => p,
        Err(e) => return json_error(e),
    };
    let res = tokio::task::spawn_blocking(move || complete_plain(&state, &id, &plain))
        .await
        .map_err(|e| ApiError::internal(e.to_string()));
    match res {
        Ok(Ok(value)) => sealed_ok(&key, &value, &bound, StatusCode::OK),
        Ok(Err(e)) | Err(e) => json_error(e),
    }
}

fn complete_plain(state: &AppState, id: &str, plain: &[u8]) -> Result<Value, ApiError> {
    if !valid_id(id) {
        return Err(ApiError::bad("blob id 无效"));
    }
    let body: AuthBody = serde_json::from_slice(plain).map_err(|_| ApiError::bad("请求格式不正确"))?;
    let access = bearer_user(state, &body.authorization)?;
    let blob = state
        .db()
        .blob(id)?
        .ok_or_else(|| ApiError::bad("找不到这个文件"))?;
    if blob.user_id != access.user_id {
        return Err(ApiError::forbidden("无权完成这个文件"));
    }
    if blob.complete {
        return Ok(json!({
            "id": blob.id,
            "size": blob.size,
            "sha256": blob.sha256,
            "complete": true,
        }));
    }
    let chunks = state.db().blob_chunks(id)?;
    let size = blob.size as u64;
    let chunk_size = blob.chunk_size as u64;
    let count = if size == 0 { 0 } else { size.div_ceil(chunk_size) };
    if chunks.len() as u64 != count {
        return Err(ApiError::bad("还有分片没有上传"));
    }
    for (i, chunk) in chunks.iter().enumerate() {
        if chunk.index != i as u32 {
            return Err(ApiError::bad("分片不连续"));
        }
        let expected = expected_chunk_len(size, chunk_size, chunk.index).unwrap_or(0);
        if chunk.size as u64 != expected {
            return Err(ApiError::bad("分片长度与声明不一致"));
        }
    }
    let dir = blob_root(&state.inner.data_dir, &blob.user_id, id);
    let dest = data_file(&dir);
    let tmp = dest.with_extension(format!("{}.partial", uuid::Uuid::new_v4()));
    let mut hasher = Sha256::new();
    let write_res: Result<(), ApiError> = (|| {
        let mut out = File::create(&tmp).map_err(|e| ApiError::internal(e.to_string()))?;
        if size > 0 {
            for index in 0..count {
                let mut input = File::open(chunk_file(&dir, index as u32))
                    .map_err(|_| ApiError::bad("分片文件缺失"))?;
                let mut buf = [0u8; 64 * 1024];
                loop {
                    let n = input.read(&mut buf).map_err(|e| ApiError::internal(e.to_string()))?;
                    if n == 0 {
                        break;
                    }
                    hasher.update(&buf[..n]);
                    out.write_all(&buf[..n]).map_err(|e| ApiError::internal(e.to_string()))?;
                }
            }
        }
        out.sync_all().map_err(|e| ApiError::internal(e.to_string()))?;
        Ok(())
    })();
    if let Err(e) = write_res {
        let _ = fs::remove_file(&tmp);
        // Another concurrent `complete` may have already finished and cleaned chunks.
        if let Ok(Some(done)) = state.db().blob(id) {
            if done.complete {
                return Ok(json!({
                    "id": done.id,
                    "size": done.size,
                    "sha256": done.sha256,
                    "complete": true,
                }));
            }
        }
        return Err(e);
    }
    let sha = hex::encode(hasher.finalize());
    if let Err(e) = fs::rename(&tmp, &dest) {
        let _ = fs::remove_file(&tmp);
        return Err(ApiError::internal(e.to_string()));
    }
    let _ = fs::remove_dir_all(dir.join("chunks"));
    state.db().mark_blob_complete(id, &sha, now_ms())?;
    Ok(json!({
        "id": id,
        "size": blob.size,
        "sha256": sha,
        "complete": true,
    }))
}

pub async fn download(
    State(state): State<AppState>,
    AxPath(id): AxPath<String>,
    uri: Uri,
    headers: HeaderMap,
) -> Response {
    let key = match session_key(&state, &headers) {
        Ok(k) => k,
        Err(e) => return json_error(e),
    };
    let bound = aad("GET", uri.path());
    let seal = headers
        .get("x-syncnotes-seal")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    let packed = match B64.decode(seal.trim()) {
        Ok(b) => b,
        Err(_) => return json_error(ApiError::unauthorized("需要传输信封")),
    };
    let plain = match unseal(&key, &packed, &bound) {
        Ok(p) => p,
        Err(e) => return json_error(e),
    };
    let auth: AuthBody = match serde_json::from_slice(&plain) {
        Ok(a) => a,
        Err(_) => return json_error(ApiError::unauthorized("需要授权")),
    };
    match prepare_download(&state, &id, &auth.authorization, headers.get("range").and_then(|v| v.to_str().ok()))
    {
        Ok(plan) => download_response(key, &bound, plan),
        Err(e) => json_error(e),
    }
}

struct DownloadPlan {
    path: PathBuf,
    size: u64,
    start: u64,
    end: u64,
    partial: bool,
    empty: bool,
}

fn prepare_download(
    state: &AppState,
    id: &str,
    authorization: &str,
    range: Option<&str>,
) -> Result<DownloadPlan, ApiError> {
    if !valid_id(id) {
        return Err(ApiError::bad("blob id 无效"));
    }
    let access = bearer_user(state, authorization)?;
    let blob = state
        .db()
        .blob(id)?
        .ok_or_else(|| ApiError::bad("找不到这个文件"))?;
    if blob.user_id != access.user_id {
        return Err(ApiError::forbidden("无权下载这个文件"));
    }
    if !blob.complete {
        return Err(ApiError::bad("文件还没有上传完成"));
    }
    let size = blob.size as u64;
    let path = data_file(&blob_root(&state.inner.data_dir, &blob.user_id, id));
    if size == 0 {
        return Ok(DownloadPlan {
            path,
            size: 0,
            start: 0,
            end: 0,
            partial: false,
            empty: true,
        });
    }
    let (start, end) = parse_range(range, size)?;
    let partial = start != 0 || end + 1 != size;
    Ok(DownloadPlan {
        path,
        size,
        start,
        end,
        partial,
        empty: false,
    })
}

fn parse_range(header: Option<&str>, size: u64) -> Result<(u64, u64), ApiError> {
    let Some(header) = header.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok((0, size - 1));
    };
    let rest = header
        .strip_prefix("bytes=")
        .ok_or_else(|| ApiError::Status(StatusCode::RANGE_NOT_SATISFIABLE, "范围无效".into()))?;
    let part = rest.split(',').next().unwrap_or("");
    let (start_s, end_s) = part
        .split_once('-')
        .ok_or_else(|| ApiError::Status(StatusCode::RANGE_NOT_SATISFIABLE, "范围无效".into()))?;
    if start_s.is_empty() {
        return Err(ApiError::Status(StatusCode::RANGE_NOT_SATISFIABLE, "范围无效".into()));
    }
    let start: u64 = start_s
        .parse()
        .map_err(|_| ApiError::Status(StatusCode::RANGE_NOT_SATISFIABLE, "范围无效".into()))?;
    let end = if end_s.is_empty() {
        size - 1
    } else {
        end_s
            .parse::<u64>()
            .map_err(|_| ApiError::Status(StatusCode::RANGE_NOT_SATISFIABLE, "范围无效".into()))?
    };
    if start >= size || end < start {
        return Err(ApiError::Status(StatusCode::RANGE_NOT_SATISFIABLE, "范围无效".into()));
    }
    Ok((start, end.min(size - 1)))
}

fn download_response(key: [u8; 32], bound: &str, plan: DownloadPlan) -> Response {
    let end_header = if plan.empty {
        "0".to_string()
    } else {
        plan.end.to_string()
    };
    let mut response = Response::builder()
        .status(if plan.partial {
            StatusCode::PARTIAL_CONTENT
        } else {
            StatusCode::OK
        })
        .header("accept-ranges", "bytes")
        .header("content-type", "application/octet-stream")
        .header("x-syncnotes-total", plan.size.to_string())
        .header("x-syncnotes-start", plan.start.to_string())
        .header("x-syncnotes-end", end_header);
    if plan.partial {
        response = response.header(
            "content-range",
            format!("bytes {}-{}/{}", plan.start, plan.end, plan.size),
        );
    }
    if plan.empty {
        return response.body(Body::empty()).unwrap_or_else(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response());
    }
    let prefix = format!("{bound} {}-{}", plan.start, plan.end);
    let (tx, rx) = mpsc::channel::<Result<axum::body::Bytes, std::io::Error>>(2);
    let path = plan.path.clone();
    let start = plan.start;
    let end = plan.end;
    std::thread::spawn(move || {
        if let Err(err) = write_frames(&path, start, end, &key, &prefix, &tx) {
            let _ = tx.blocking_send(Err(err));
        }
    });
    let stream = ReceiverStream::new(rx);
    response
        .body(Body::from_stream(stream))
        .unwrap_or_else(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())
}

fn write_frames(
    path: &Path,
    start: u64,
    end: u64,
    key: &[u8; 32],
    prefix: &str,
    tx: &mpsc::Sender<Result<axum::body::Bytes, std::io::Error>>,
) -> std::io::Result<()> {
    let mut file = File::open(path)?;
    file.seek(SeekFrom::Start(start))?;
    let mut remaining = end - start + 1;
    let mut index = 0u32;
    let mut buf = vec![0u8; DOWNLOAD_FRAME];
    while remaining > 0 {
        let n = usize::try_from(remaining.min(buf.len() as u64)).unwrap_or(buf.len());
        file.read_exact(&mut buf[..n])?;
        let frame_aad = format!("{prefix} frame {index}");
        let sealed = transport::seal_raw(key, &buf[..n], frame_aad.as_bytes())
            .map_err(|e| std::io::Error::other(e.to_string()))?;
        let mut frame = Vec::with_capacity(4 + sealed.len());
        frame.extend_from_slice(&(sealed.len() as u32).to_le_bytes());
        frame.extend_from_slice(&sealed);
        if tx.blocking_send(Ok(axum::body::Bytes::from(frame))).is_err() {
            break;
        }
        remaining -= n as u64;
        index += 1;
    }
    Ok(())
}

/// Write a finished blob (backup restore / v0.8 import). Replaces any previous bytes.
pub fn store_complete(
    db: &Storage,
    data_dir: &Path,
    user_id: &str,
    blob_id: &str,
    filename: &str,
    content_type: &str,
    bytes: &[u8],
) -> Result<(), ApiError> {
    if !valid_id(blob_id) || !valid_id(user_id) {
        return Err(ApiError::bad("blob id 无效"));
    }
    if bytes.len() as u64 > MAX_FILE_BYTES {
        return Err(ApiError::bad("文件超过 4 GB 上限"));
    }
    if let Some(existing) = db.blob(blob_id)? {
        if existing.user_id != user_id {
            return Err(ApiError::forbidden("blob id 属于其它账号"));
        }
    }
    let dir = blob_root(data_dir, user_id, blob_id);
    fs::create_dir_all(&dir).map_err(|e| ApiError::internal(e.to_string()))?;
    let dest = data_file(&dir);
    let tmp = dest.with_extension("partial");
    fs::write(&tmp, bytes).map_err(|e| ApiError::internal(e.to_string()))?;
    fs::rename(&tmp, &dest).map_err(|e| ApiError::internal(e.to_string()))?;
    let _ = fs::remove_dir_all(dir.join("chunks"));
    let sha = hex::encode(Sha256::digest(bytes));
    let now = now_ms();
    let filename = clean_filename(filename).unwrap_or_else(|_| blob_id.to_string());
    let content_type = clean_type(content_type);
    if db.blob(blob_id)?.is_some() {
        db.delete_blob_record(blob_id)?;
    }
    db.insert_blob(&BlobRow {
        id: blob_id.to_string(),
        user_id: user_id.to_string(),
        filename,
        content_type,
        size: bytes.len() as i64,
        chunk_size: CHUNK_SIZE as i64,
        complete: true,
        sha256: Some(sha.clone()),
        created_at: now,
        updated_at: now,
    })?;
    db.mark_blob_complete(blob_id, &sha, now)?;
    Ok(())
}

/// Stream a finished blob from a local file path (used by v0.8 data-dir migration)
/// without buffering the entire file in memory.
pub fn store_complete_from_file(
    db: &Storage,
    data_dir: &Path,
    user_id: &str,
    blob_id: &str,
    filename: &str,
    content_type: &str,
    src_path: &Path,
) -> Result<u64, ApiError> {
    if !valid_id(blob_id) || !valid_id(user_id) {
        return Err(ApiError::bad("blob id 无效"));
    }
    let meta = fs::metadata(src_path).map_err(|e| ApiError::internal(e.to_string()))?;
    if !meta.is_file() {
        return Err(ApiError::bad("源附件不是普通文件"));
    }
    if meta.len() > MAX_FILE_BYTES {
        return Err(ApiError::bad("文件超过 4 GB 上限"));
    }
    if let Some(existing) = db.blob(blob_id)? {
        if existing.user_id != user_id {
            return Err(ApiError::forbidden("blob id 属于其它账号"));
        }
        if existing.complete && existing.size == meta.len() as i64 {
            let existing_data = data_file(&blob_root(data_dir, user_id, blob_id));
            if existing_data.is_file() {
                return Ok(meta.len());
            }
        }
    }
    let dir = blob_root(data_dir, user_id, blob_id);
    fs::create_dir_all(&dir).map_err(|e| ApiError::internal(e.to_string()))?;
    let dest = data_file(&dir);
    let tmp = dest.with_extension("partial");
    let mut reader = File::open(src_path).map_err(|e| ApiError::internal(e.to_string()))?;
    let mut writer = File::create(&tmp).map_err(|e| ApiError::internal(e.to_string()))?;
    let mut hasher = Sha256::new();
    let mut copied: u64 = 0;
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        let n = reader.read(&mut buf).map_err(|e| ApiError::internal(e.to_string()))?;
        if n == 0 {
            break;
        }
        copied += n as u64;
        if copied > MAX_FILE_BYTES {
            let _ = fs::remove_file(&tmp);
            return Err(ApiError::bad("文件超过 4 GB 上限"));
        }
        hasher.update(&buf[..n]);
        writer.write_all(&buf[..n]).map_err(|e| ApiError::internal(e.to_string()))?;
    }
    writer.flush().map_err(|e| ApiError::internal(e.to_string()))?;
    drop(writer);
    fs::rename(&tmp, &dest).map_err(|e| ApiError::internal(e.to_string()))?;
    let _ = fs::remove_dir_all(dir.join("chunks"));
    let sha = hex::encode(hasher.finalize());
    let now = now_ms();
    let filename = clean_filename(filename).unwrap_or_else(|_| blob_id.to_string());
    let content_type = clean_type(content_type);
    if db.blob(blob_id)?.is_some() {
        db.delete_blob_record(blob_id)?;
    }
    db.insert_blob(&BlobRow {
        id: blob_id.to_string(),
        user_id: user_id.to_string(),
        filename,
        content_type,
        size: copied as i64,
        chunk_size: CHUNK_SIZE as i64,
        complete: true,
        sha256: Some(sha.clone()),
        created_at: now,
        updated_at: now,
    })?;
    db.mark_blob_complete(blob_id, &sha, now)?;
    Ok(copied)
}

pub fn read_completed(data_dir: &Path, user_id: &str, blob_id: &str) -> Option<Vec<u8>> {
    if !valid_id(blob_id) || !valid_id(user_id) {
        return None;
    }
    fs::read(data_file(&blob_root(data_dir, user_id, blob_id))).ok()
}

/// Every attachment id an item names: its own top-level `blob_id`, plus
/// `blob_id` on embedded blocks (`blocks: [...]`, an older page layout) or on
/// other nested objects. Image blocks are normally separate `block` items
/// with a top-level `blob_id`, which the first case already covers.
pub fn blob_ids_in(payload: &Value) -> Vec<String> {
    fn walk(value: &Value, out: &mut Vec<String>) {
        match value {
            Value::Object(map) => {
                if let Some(id) = map.get("blob_id").and_then(|v| v.as_str()) {
                    if valid_id(id) && !out.iter().any(|seen| seen == id) {
                        out.push(id.to_string());
                    }
                }
                for v in map.values() {
                    walk(v, out);
                }
            }
            Value::Array(list) => {
                for v in list {
                    walk(v, out);
                }
            }
            _ => {}
        }
    }
    let mut out = Vec::new();
    walk(payload, &mut out);
    out
}

pub fn blob_id_of(payload: &Value) -> Option<String> {
    let id = payload.get("blob_id").and_then(|v| v.as_str())?;
    if valid_id(id) {
        Some(id.to_string())
    } else {
        None
    }
}

/// Drop idle incomplete uploads, bytes that only purged items still name,
/// and completed blobs that were never attached.
pub fn reap(state: &AppState, now: i64) -> Result<usize, ApiError> {
    let blobs = state.db().list_blobs()?;
    let refs = state.db().blob_refs()?;
    let mut removed = 0;
    for blob in blobs {
        let key = (blob.user_id.clone(), blob.id.clone());
        let drop_it = if !blob.complete {
            now.saturating_sub(blob.updated_at) > INCOMPLETE_TTL_MS
        } else if refs.live.contains(&key) {
            false
        } else if refs.any.contains(&key) {
            true
        } else {
            now.saturating_sub(blob.updated_at) > ORPHAN_TTL_MS
        };
        if !drop_it {
            continue;
        }
        let dir = blob_root(&state.inner.data_dir, &blob.user_id, &blob.id);
        let _ = fs::remove_dir_all(&dir);
        state.db().delete_blob_record(&blob.id)?;
        removed += 1;
    }
    Ok(removed)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chunk_lengths_cover_the_file_exactly() {
        assert_eq!(expected_chunk_len(0, CHUNK_SIZE, 0), None);
        assert_eq!(expected_chunk_len(10, CHUNK_SIZE, 0), Some(10));
        assert_eq!(expected_chunk_len(CHUNK_SIZE + 3, CHUNK_SIZE, 0), Some(CHUNK_SIZE));
        assert_eq!(expected_chunk_len(CHUNK_SIZE + 3, CHUNK_SIZE, 1), Some(3));
        assert_eq!(expected_chunk_len(CHUNK_SIZE + 3, CHUNK_SIZE, 2), None);
    }

    #[test]
    fn range_is_inclusive_and_clamped() {
        assert_eq!(parse_range(None, 10).unwrap(), (0, 9));
        assert_eq!(parse_range(Some("bytes=2-4"), 10).unwrap(), (2, 4));
        assert_eq!(parse_range(Some("bytes=8-"), 10).unwrap(), (8, 9));
        assert_eq!(parse_range(Some("bytes=0-99"), 10).unwrap(), (0, 9));
        assert!(parse_range(Some("bytes=10-11"), 10).is_err());
    }

    #[test]
    fn nested_block_blob_ids_are_found() {
        let payload = serde_json::json!({
            "title": "page",
            "blocks": [
                {"block_type": "paragraph", "text": "x"},
                {"block_type": "image", "blob_id": "img-1"},
                {"block_type": "image", "blob_id": "img-1"},
                {"block_type": "image", "blob_id": "../bad"}
            ]
        });
        assert_eq!(blob_ids_in(&payload), vec!["img-1".to_string()]);
        assert_eq!(blob_ids_in(&serde_json::json!({"blob_id": "top"})), vec!["top".to_string()]);
    }
}
