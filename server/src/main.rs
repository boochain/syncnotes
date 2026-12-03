//! SyncNotes v0.9 WebSocket / HTTP server (syncnotes-9).

use std::net::SocketAddr;

use clap::Parser;
use tracing_subscriber::EnvFilter;

use syncnotes_server::{build_router, config::ServerConfig};

#[derive(Parser, Debug)]
#[command(
    name = "syncnotes-server",
    version,
    about = "SyncNotes v0.9 实时同步服务器（syncnotes-9 协议，不兼容 v0.8）"
)]
struct Args {
    /// Listen address
    #[arg(long, env = "SYNCNOTES_BIND", default_value = "0.0.0.0:7700")]
    bind: String,

    /// Data directory. Not used in the M0 scaffold besides being recorded.
    #[arg(long, env = "SYNCNOTES_DATA")]
    data_dir: Option<std::path::PathBuf>,

    /// Allow /v1/auth/register (set false in production after creating accounts)
    #[arg(long, env = "SYNCNOTES_ALLOW_REGISTER", default_value_t = true, action = clap::ArgAction::Set)]
    allow_register: bool,

    /// Recycle-bin retention in days; 0 = never automatically purge
    #[arg(long, env = "SYNCNOTES_TRASH_DAYS", default_value_t = 30)]
    trash_retention_days: u32,
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env().add_directive("info".parse().unwrap()))
        .init();

    let args = Args::parse();
    let config = ServerConfig {
        bind: args.bind.clone(),
        data_dir: args.data_dir,
        allow_register: args.allow_register,
        trash_retention_days: args.trash_retention_days,
    };

    let addr: SocketAddr = args
        .bind
        .parse()
        .unwrap_or_else(|_| panic!("invalid --bind address: {}", args.bind));

    let app = build_router(config);
    tracing::info!("SyncNotes v0.9 (syncnotes-9) listening on {addr}");
    tracing::info!("Health: http://{addr}/health");

    let listener = tokio::net::TcpListener::bind(addr)
        .await
        .unwrap_or_else(|e| panic!("bind {addr}: {e}"));
    axum::serve(listener, app).await.expect("serve");
}
