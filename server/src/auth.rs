//! Authentication and sessions (register, login, refresh, recovery).

use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use argon2::Argon2;
use rand::rngs::OsRng;
use serde::Deserialize;
use serde_json::{json, Value};
use uuid::Uuid;

use crate::error::ApiError;
use crate::protocol::{AuthResponse, ACCESS_TTL_SECS, REFRESH_TTL_SECS};
use crate::state::AppState;
use crate::storage::AccessRow;
use crate::transport::{generate_recovery_code, random_token};

#[derive(Debug, Deserialize)]
pub struct RegisterBody {
    pub username: String,
    pub password: String,
    pub device_id: String,
    #[serde(default)]
    pub device_name: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct LoginBody {
    pub username: String,
    pub password: String,
    pub device_id: String,
    #[serde(default)]
    pub device_name: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct RefreshBody {
    pub refresh_token: String,
    #[serde(default)]
    pub device_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct LogoutBody {
    #[serde(default)]
    pub refresh_token: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ChangePasswordBody {
    pub old_password: String,
    pub new_password: String,
}

#[derive(Debug, Deserialize)]
pub struct RecoverBody {
    pub username: String,
    pub recovery_code: String,
    pub new_password: String,
    pub device_id: String,
    #[serde(default)]
    pub device_name: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct RecoveryCodeBody {
    pub password: String,
}

pub fn hash_secret(secret: &str) -> Result<String, ApiError> {
    let salt = SaltString::generate(&mut OsRng);
    Argon2::default()
        .hash_password(secret.as_bytes(), &salt)
        .map(|h| h.to_string())
        .map_err(|_| ApiError::internal("无法保存凭据"))
}

pub fn verify_secret(secret: &str, hash: &str) -> bool {
    let Ok(parsed) = PasswordHash::new(hash) else {
        return false;
    };
    Argon2::default()
        .verify_password(secret.as_bytes(), &parsed)
        .is_ok()
}

pub fn validate_username(name: &str) -> Result<String, ApiError> {
    let name = name.trim();
    if name.len() < 3 || name.len() > 32 {
        return Err(ApiError::bad("用户名需要 3 到 32 个字符"));
    }
    if !name
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
    {
        return Err(ApiError::bad("用户名只能包含字母、数字、下划线和短横线"));
    }
    Ok(name.to_string())
}

pub fn validate_password(pw: &str) -> Result<(), ApiError> {
    if pw.len() < 8 || pw.len() > 200 {
        return Err(ApiError::bad("密码需要 8 到 200 个字符"));
    }
    Ok(())
}

pub fn validate_device_id(id: &str) -> Result<(), ApiError> {
    if id.is_empty() || id.len() > 128 {
        return Err(ApiError::bad("无效的设备标识"));
    }
    Ok(())
}

pub fn normalize_recovery(code: &str) -> String {
    let alnum: String = code
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .collect::<String>()
        .to_uppercase();
    if alnum.len() == 16 {
        format!(
            "{}-{}-{}-{}",
            &alnum[0..4],
            &alnum[4..8],
            &alnum[8..12],
            &alnum[12..16]
        )
    } else {
        code.trim().to_uppercase()
    }
}

/// Legacy v0.8 recovery code normalization (20-char base32 without hyphens, 0/1/8 mapped to O/I/B).
pub fn normalize_recovery_v08(code: &str) -> String {
    code.chars()
        .filter(|c| !c.is_whitespace() && *c != '-')
        .map(|c| match c.to_ascii_uppercase() {
            '0' => 'O',
            '1' => 'I',
            '8' => 'B',
            other => other,
        })
        .collect()
}

pub fn bearer(authorization: Option<&str>) -> Result<&str, ApiError> {
    let raw = authorization.ok_or_else(|| ApiError::unauthorized("需要登录"))?;
    raw.strip_prefix("Bearer ")
        .or_else(|| raw.strip_prefix("bearer "))
        .filter(|s| !s.is_empty())
        .ok_or_else(|| ApiError::unauthorized("需要登录"))
}

pub fn require_user(state: &AppState, authorization: Option<&str>) -> Result<AccessRow, ApiError> {
    let token = bearer(authorization)?;
    state
        .db()
        .lookup_access(token)?
        .ok_or_else(|| ApiError::unauthorized("登录已过期，请重新登录"))
}

fn issue(
    state: &AppState,
    user_id: &str,
    username: &str,
    device_id: &str,
    device_name: Option<&str>,
    must_change_password: bool,
    recovery_code: Option<String>,
) -> Result<AuthResponse, ApiError> {
    let access_token = random_token();
    let refresh_token = random_token();
    state.db().insert_tokens(
        user_id,
        device_id,
        device_name,
        &access_token,
        &refresh_token,
        ACCESS_TTL_SECS,
        REFRESH_TTL_SECS,
    )?;
    Ok(AuthResponse {
        user_id: user_id.to_string(),
        username: username.to_string(),
        access_token,
        access_expires_in: ACCESS_TTL_SECS,
        refresh_token,
        refresh_expires_in: REFRESH_TTL_SECS,
        must_change_password,
        recovery_code,
    })
}

pub fn register(state: &AppState, body: RegisterBody, ip: &str) -> Result<Value, ApiError> {
    if !state.config().allow_register {
        return Err(ApiError::forbidden("此服务器已关闭注册"));
    }
    let username = validate_username(&body.username)?;
    validate_password(&body.password)?;
    validate_device_id(&body.device_id)?;
    let key = format!("reg:{ip}");
    if !state.login_limit().check(&key) {
        return Err(ApiError::too_many("尝试过于频繁，请稍后再试"));
    }
    let id = Uuid::new_v4().to_string();
    let password_hash = hash_secret(&body.password)?;
    let recovery_code = generate_recovery_code();
    let recovery_hash = hash_secret(&recovery_code)?;
    match state
        .db()
        .create_user(&id, &username, &password_hash, &recovery_hash)
    {
        Ok(()) => {}
        Err(e) => {
            state.login_limit().fail(&key);
            return Err(e);
        }
    }
    let resp = issue(
        state,
        &id,
        &username,
        &body.device_id,
        body.device_name.as_deref(),
        false,
        Some(recovery_code),
    )?;
    Ok(serde_json::to_value(resp).unwrap())
}

pub fn login(state: &AppState, body: LoginBody, ip: &str) -> Result<Value, ApiError> {
    let username = body.username.trim().to_string();
    validate_device_id(&body.device_id)?;
    let key = format!("login:{ip}:{}", username.to_lowercase());
    if !state.login_limit().check(&key) {
        return Err(ApiError::too_many("尝试过于频繁，请稍后再试"));
    }
    let user = state.db().user_by_username(&username)?;
    let Some(user) = user else {
        state.login_limit().fail(&key);
        return Err(ApiError::unauthorized("用户名或密码不正确"));
    };
    if !verify_secret(&body.password, &user.password_hash) {
        state.login_limit().fail(&key);
        return Err(ApiError::unauthorized("用户名或密码不正确"));
    }
    state.login_limit().clear(&key);
    let resp = issue(
        state,
        &user.id,
        &user.username,
        &body.device_id,
        body.device_name.as_deref(),
        user.must_change_password,
        None,
    )?;
    Ok(serde_json::to_value(resp).unwrap())
}

pub fn refresh(state: &AppState, body: RefreshBody) -> Result<Value, ApiError> {
    let access_token = random_token();
    let refresh_token = random_token();
    let (user_id, _device_id, username, must_change) = state.db().rotate_refresh_atomic(
        &body.refresh_token,
        body.device_id.as_deref(),
        &access_token,
        &refresh_token,
        ACCESS_TTL_SECS,
        REFRESH_TTL_SECS,
    )?;
    let resp = AuthResponse {
        user_id,
        username,
        access_token,
        access_expires_in: ACCESS_TTL_SECS,
        refresh_token,
        refresh_expires_in: REFRESH_TTL_SECS,
        must_change_password: must_change,
        recovery_code: None,
    };
    Ok(serde_json::to_value(resp).unwrap())
}

pub fn logout(state: &AppState, body: LogoutBody, authorization: Option<&str>) -> Result<Value, ApiError> {
    // Best-effort: revoke refresh token + associated access tokens, and also
    // immediately delete the presented bearer access token if supplied.
    if let Some(token) = body.refresh_token.as_deref() {
        state.db().revoke_refresh(token)?;
    }
    if let Some(auth) = authorization {
        if let Some(raw) = auth.strip_prefix("Bearer ").map(str::trim) {
            if !raw.is_empty() {
                if body.refresh_token.is_none() {
                    if let Ok(Some(access)) = state.db().lookup_access(raw) {
                        state.db().revoke_all_refresh(&access.user_id)?;
                    }
                }
                let _ = state.db().revoke_access(raw);
            }
        }
    }
    Ok(json!({ "ok": true }))
}

pub fn change_password(
    state: &AppState,
    body: ChangePasswordBody,
    authorization: Option<&str>,
) -> Result<Value, ApiError> {
    let access = require_user(state, authorization)?;
    validate_password(&body.new_password)?;
    let user = state
        .db()
        .user_by_id(&access.user_id)?
        .ok_or_else(|| ApiError::unauthorized("需要登录"))?;
    if !verify_secret(&body.old_password, &user.password_hash) {
        return Err(ApiError::unauthorized("当前密码不正确"));
    }
    let password_hash = hash_secret(&body.new_password)?;
    state
        .db()
        .set_password_and_recovery(&user.id, &password_hash, None, false)?;
    state.db().revoke_all_refresh(&user.id)?;
    let resp = issue(
        state,
        &user.id,
        &user.username,
        &access.device_id,
        None,
        false,
        None,
    )?;
    Ok(serde_json::to_value(resp).unwrap())
}

pub fn recover(state: &AppState, body: RecoverBody, ip: &str) -> Result<Value, ApiError> {
    let username = body.username.trim().to_string();
    validate_password(&body.new_password)?;
    validate_device_id(&body.device_id)?;
    let key = format!("recover:{ip}:{}", username.to_lowercase());
    if !state.login_limit().check(&key) {
        return Err(ApiError::too_many("尝试过于频繁，请稍后再试"));
    }
    let user = state.db().user_by_username(&username)?;
    let Some(user) = user else {
        state.login_limit().fail(&key);
        return Err(ApiError::unauthorized("恢复码不正确"));
    };
    let Some(recovery_hash) = user.recovery_hash.as_deref() else {
        state.login_limit().fail(&key);
        return Err(ApiError::unauthorized("恢复码不正确"));
    };
    let submitted = normalize_recovery(&body.recovery_code);
    let legacy_v08 = normalize_recovery_v08(&body.recovery_code);
    if !verify_secret(&submitted, recovery_hash)
        && (legacy_v08 == submitted || !verify_secret(&legacy_v08, recovery_hash))
    {
        state.login_limit().fail(&key);
        return Err(ApiError::unauthorized("恢复码不正确"));
    }
    state.login_limit().clear(&key);
    let password_hash = hash_secret(&body.new_password)?;
    let new_code = generate_recovery_code();
    let new_hash = hash_secret(&new_code)?;
    state
        .db()
        .set_password_and_recovery(&user.id, &password_hash, Some(&new_hash), false)?;
    state.db().revoke_all_refresh(&user.id)?;
    let resp = issue(
        state,
        &user.id,
        &user.username,
        &body.device_id,
        body.device_name.as_deref(),
        false,
        Some(new_code),
    )?;
    Ok(serde_json::to_value(resp).unwrap())
}

pub fn new_recovery_code(
    state: &AppState,
    body: RecoveryCodeBody,
    authorization: Option<&str>,
) -> Result<Value, ApiError> {
    let access = require_user(state, authorization)?;
    let user = state
        .db()
        .user_by_id(&access.user_id)?
        .ok_or_else(|| ApiError::unauthorized("需要登录"))?;
    if !verify_secret(&body.password, &user.password_hash) {
        return Err(ApiError::unauthorized("当前密码不正确"));
    }
    let code = generate_recovery_code();
    let hash = hash_secret(&code)?;
    state.db().set_recovery_hash(&user.id, &hash)?;
    Ok(json!({ "recovery_code": code }))
}
