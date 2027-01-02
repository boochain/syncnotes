//! Application-layer transport for syncnotes-9.
//!
//! Public HTTP routes that carry no user content:
//!   GET  /health
//!   POST /v1/open      — establish a session (client ephemeral public key only)
//!   POST /v1/call      — sealed request / response for every authenticated API
//! WebSocket `/v1/sync` uses the same session key on every frame after a
//! session_id opener.
//!
//! This is not `syncnotes-seal-v1` and cannot interoperate with it.

use std::collections::HashMap;
use std::path::Path;
use std::sync::Mutex;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use chacha20poly1305::aead::{Aead, KeyInit};
use chacha20poly1305::{ChaCha20Poly1305, Nonce};
use hkdf::Hkdf;
use rand::rngs::OsRng;
use rand::RngCore;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use uuid::Uuid;
use x25519_dalek::{PublicKey, StaticSecret};

use crate::protocol::{self, SESSION_TTL_SECS, TRANSPORT_NAME};

const KEY_LEN: usize = 32;
const NONCE_LEN: usize = 12;
const INFO: &[u8] = b"syncnotes-9-transport v1";

#[derive(Debug, thiserror::Error)]
pub enum TransportError {
    #[error("无效的传输信封")]
    BadEnvelope,
    #[error("没有这个会话，请重新握手")]
    NoSession,
    #[error("会话已过期，请重新握手")]
    SessionExpired,
    #[error("无法打开密封")]
    OpenFailed,
    #[error("传输密钥文件损坏")]
    BadKeyFile,
    #[error("{0}")]
    Io(#[from] std::io::Error),
}

/// Server long-term X25519 identity. The public key is published on `/health`.
#[derive(Clone)]
pub struct TransportIdentity {
    secret: StaticSecret,
    public: PublicKey,
}

impl TransportIdentity {
    pub fn generate() -> Self {
        let secret = StaticSecret::random_from_rng(OsRng);
        let public = PublicKey::from(&secret);
        Self { secret, public }
    }

    pub fn load_or_create(path: &Path) -> Result<Self, TransportError> {
        if path.exists() {
            let bytes = std::fs::read(path)?;
            if bytes.len() != KEY_LEN {
                return Err(TransportError::BadKeyFile);
            }
            let mut raw = [0u8; KEY_LEN];
            raw.copy_from_slice(&bytes);
            let secret = StaticSecret::from(raw);
            let public = PublicKey::from(&secret);
            return Ok(Self { secret, public });
        }
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let id = Self::generate();
        std::fs::write(path, id.secret.to_bytes())?;
        // Restrict permissions when the platform supports it.
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600));
        }
        Ok(id)
    }

    pub fn public_bytes(&self) -> [u8; 32] {
        *self.public.as_bytes()
    }

    pub fn public_b64(&self) -> String {
        B64.encode(self.public_bytes())
    }

    pub fn pin(&self) -> String {
        pin_of(&self.public_bytes())
    }

    pub fn info(&self) -> protocol::TransportInfo {
        protocol::TransportInfo {
            name: TRANSPORT_NAME.into(),
            pub_key: self.public_b64(),
            pin: self.pin(),
        }
    }

    fn dh(&self, their: &PublicKey) -> [u8; 32] {
        self.secret.diffie_hellman(their).to_bytes()
    }
}

pub fn pin_of(public: &[u8; 32]) -> String {
    hex::encode(Sha256::digest(public))
}

pub fn decode_pub(b64: &str) -> Result<PublicKey, TransportError> {
    let bytes = B64.decode(b64.trim()).map_err(|_| TransportError::BadEnvelope)?;
    if bytes.len() != KEY_LEN {
        return Err(TransportError::BadEnvelope);
    }
    let mut raw = [0u8; KEY_LEN];
    raw.copy_from_slice(&bytes);
    Ok(PublicKey::from(raw))
}

fn derive_session_key(dh_static: &[u8; 32], dh_eph: &[u8; 32], session_id: &str) -> [u8; 32] {
    let mut ikm = [0u8; 64];
    ikm[..32].copy_from_slice(dh_static);
    ikm[32..].copy_from_slice(dh_eph);
    let hk = Hkdf::<Sha256>::new(Some(session_id.as_bytes()), &ikm);
    let mut okm = [0u8; 32];
    hk.expand(INFO, &mut okm).expect("hkdf expand");
    okm
}

pub fn seal(key: &[u8; 32], plaintext: &[u8]) -> Result<Sealed, TransportError> {
    let mut nonce_bytes = [0u8; NONCE_LEN];
    OsRng.fill_bytes(&mut nonce_bytes);
    let cipher = ChaCha20Poly1305::new(key.into());
    let nonce = Nonce::from_slice(&nonce_bytes);
    let ciphertext = cipher
        .encrypt(nonce, plaintext)
        .map_err(|_| TransportError::OpenFailed)?;
    Ok(Sealed {
        nonce: B64.encode(nonce_bytes),
        ciphertext: B64.encode(ciphertext),
    })
}

/// Seal raw bytes as `nonce || ciphertext` (no base64). `aad` binds the
/// ciphertext to a request path so chunks cannot be swapped.
pub fn seal_raw(key: &[u8; 32], plaintext: &[u8], aad: &[u8]) -> Result<Vec<u8>, TransportError> {
    use chacha20poly1305::aead::Payload;
    let mut nonce_bytes = [0u8; NONCE_LEN];
    OsRng.fill_bytes(&mut nonce_bytes);
    let cipher = ChaCha20Poly1305::new(key.into());
    let nonce = Nonce::from_slice(&nonce_bytes);
    let ciphertext = cipher
        .encrypt(
            nonce,
            Payload {
                msg: plaintext,
                aad,
            },
        )
        .map_err(|_| TransportError::OpenFailed)?;
    let mut out = Vec::with_capacity(NONCE_LEN + ciphertext.len());
    out.extend_from_slice(&nonce_bytes);
    out.extend_from_slice(&ciphertext);
    Ok(out)
}

pub fn open_raw(key: &[u8; 32], packed: &[u8], aad: &[u8]) -> Result<Vec<u8>, TransportError> {
    use chacha20poly1305::aead::Payload;
    if packed.len() < NONCE_LEN + 16 {
        return Err(TransportError::BadEnvelope);
    }
    let (nonce_bytes, ciphertext) = packed.split_at(NONCE_LEN);
    let cipher = ChaCha20Poly1305::new(key.into());
    let nonce = Nonce::from_slice(nonce_bytes);
    cipher
        .decrypt(
            nonce,
            Payload {
                msg: ciphertext,
                aad,
            },
        )
        .map_err(|_| TransportError::OpenFailed)
}

pub fn open(key: &[u8; 32], nonce_b64: &str, ciphertext_b64: &str) -> Result<Vec<u8>, TransportError> {
    let nonce_bytes = B64.decode(nonce_b64).map_err(|_| TransportError::BadEnvelope)?;
    let ciphertext = B64.decode(ciphertext_b64).map_err(|_| TransportError::BadEnvelope)?;
    if nonce_bytes.len() != NONCE_LEN {
        return Err(TransportError::BadEnvelope);
    }
    let cipher = ChaCha20Poly1305::new(key.into());
    let nonce = Nonce::from_slice(&nonce_bytes);
    cipher
        .decrypt(nonce, ciphertext.as_ref())
        .map_err(|_| TransportError::OpenFailed)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Sealed {
    pub nonce: String,
    pub ciphertext: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct OpenRequest {
    pub client_eph_pub: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct OpenResponse {
    pub session_id: String,
    pub server_eph_pub: String,
    pub nonce: String,
    pub ciphertext: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct OpenOk {
    pub ok: bool,
    pub expires_in: u64,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct CallEnvelope {
    pub session_id: String,
    pub nonce: String,
    pub ciphertext: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct CallResult {
    pub nonce: String,
    pub ciphertext: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct InnerRequest {
    pub method: String,
    pub path: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub authorization: Option<String>,
    #[serde(default)]
    pub body: serde_json::Value,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct InnerResponse {
    pub status: u16,
    pub body: serde_json::Value,
}

struct Session {
    key: [u8; 32],
    expires: Instant,
}

pub struct SessionStore {
    inner: Mutex<HashMap<String, Session>>,
    ttl: Duration,
}

impl SessionStore {
    pub fn new() -> Self {
        Self {
            inner: Mutex::new(HashMap::new()),
            ttl: Duration::from_secs(SESSION_TTL_SECS),
        }
    }

    pub fn insert(&self, id: String, key: [u8; 32]) {
        const MAX_SESSIONS: usize = 8192;
        let mut map = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let now = Instant::now();
        map.retain(|_, s| s.expires > now);
        if map.len() >= MAX_SESSIONS {
            if let Some(oldest_key) = map
                .iter()
                .min_by_key(|(_, s)| s.expires)
                .map(|(k, _)| k.clone())
            {
                map.remove(&oldest_key);
            }
        }
        map.insert(
            id,
            Session {
                key,
                expires: now + self.ttl,
            },
        );
    }

    pub fn get(&self, id: &str) -> Result<[u8; 32], TransportError> {
        let mut map = self.inner.lock().expect("session mutex");
        match map.get_mut(id) {
            Some(s) if s.expires > Instant::now() => {
                s.expires = Instant::now() + self.ttl;
                Ok(s.key)
            }
            Some(_) => {
                map.remove(id);
                Err(TransportError::SessionExpired)
            }
            None => Err(TransportError::NoSession),
        }
    }
}

impl Default for SessionStore {
    fn default() -> Self {
        Self::new()
    }
}

pub fn open_session(
    identity: &TransportIdentity,
    sessions: &SessionStore,
    req: &OpenRequest,
) -> Result<OpenResponse, TransportError> {
    let client_pub = decode_pub(&req.client_eph_pub)?;
    let server_eph = StaticSecret::random_from_rng(OsRng);
    let server_eph_pub = PublicKey::from(&server_eph);
    let session_id = Uuid::new_v4().to_string();
    let dh_static = identity.dh(&client_pub);
    let dh_eph = server_eph.diffie_hellman(&client_pub).to_bytes();
    let key = derive_session_key(&dh_static, &dh_eph, &session_id);
    let ok = OpenOk {
        ok: true,
        expires_in: SESSION_TTL_SECS,
    };
    let sealed = seal(&key, &serde_json::to_vec(&ok).expect("open ok json"))?;
    sessions.insert(session_id.clone(), key);
    Ok(OpenResponse {
        session_id,
        server_eph_pub: B64.encode(*server_eph_pub.as_bytes()),
        nonce: sealed.nonce,
        ciphertext: sealed.ciphertext,
    })
}

/// Derive the same session key on the client (used by tests).
pub fn client_derive_key(
    client_secret: &StaticSecret,
    server_static_pub: &PublicKey,
    server_eph_pub: &PublicKey,
    session_id: &str,
) -> [u8; 32] {
    let dh_static = client_secret.diffie_hellman(server_static_pub).to_bytes();
    let dh_eph = client_secret.diffie_hellman(server_eph_pub).to_bytes();
    derive_session_key(&dh_static, &dh_eph, session_id)
}

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

pub fn random_token() -> String {
    let mut bytes = [0u8; 32];
    OsRng.fill_bytes(&mut bytes);
    // URL-safe, no padding, to sit comfortably in headers and JSON.
    base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(bytes)
}

pub fn hash_token(token: &str) -> String {
    hex::encode(Sha256::digest(token.as_bytes()))
}

pub fn generate_recovery_code() -> String {
    // Crockford-like alphabet without ambiguous 0/O/1/I.
    const ALPH: &[u8] = b"ABCDEFGHJKMNPQRSTUVWXYZ23456789";
    let mut raw = [0u8; 16];
    OsRng.fill_bytes(&mut raw);
    let chars: String = raw
        .iter()
        .map(|b| ALPH[*b as usize % ALPH.len()] as char)
        .collect();
    format!(
        "{}-{}-{}-{}",
        &chars[0..4],
        &chars[4..8],
        &chars[8..12],
        &chars[12..16]
    )
}
