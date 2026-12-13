//! SyncNotes v0.9 WebSocket / HTTP server (syncnotes-9).

use std::net::SocketAddr;

use clap::{Parser, Subcommand};
use tracing_subscriber::EnvFilter;

use syncnotes_server::admin::{self, AdminArgs};
use syncnotes_server::backup;
use syncnotes_server::mdns;
use syncnotes_server::{build_router, config::ServerConfig, state::AppState};

#[derive(Parser, Debug)]
#[command(
    name = "syncnotes-server",
    version,
    about = "SyncNotes v0.9 实时同步服务器（syncnotes-9 协议，不兼容 v0.8）"
)]
struct Cli {
    #[command(subcommand)]
    command: Option<Command>,

    /// Listen address
    #[arg(long, env = "SYNCNOTES_BIND", default_value = "0.0.0.0:7700")]
    bind: String,

    /// Data directory for the v0.9 database and transport key (not a v0.8 data dir).
    #[arg(long, env = "SYNCNOTES_DATA")]
    data_dir: Option<std::path::PathBuf>,

    /// Allow registration (set false in production after creating accounts)
    #[arg(long, env = "SYNCNOTES_ALLOW_REGISTER", default_value_t = true, action = clap::ArgAction::Set)]
    allow_register: bool,

    /// Recycle-bin retention in days; 0 = never automatically purge
    #[arg(long, env = "SYNCNOTES_TRASH_DAYS", default_value_t = 30)]
    trash_retention_days: u32,

    /// Advertise this server on the LAN via mDNS. Does not touch the firewall.
    #[arg(long, env = "SYNCNOTES_MDNS", default_value_t = true, action = clap::ArgAction::Set)]
    mdns: bool,

    /// Name advertised as `_syncnotes._tcp`.
    #[arg(long, env = "SYNCNOTES_MDNS_NAME", default_value = "SyncNotes")]
    mdns_name: String,

    /// Optional explicit v0.8 data directory (`syncnotes.db` + `files/`) to migrate idempotently on startup.
    #[arg(long, env = "SYNCNOTES_MIGRATE_V08_DIR")]
    migrate_v08_dir: Option<std::path::PathBuf>,

    /// Automatically detect and migrate a sibling v0.8 data directory (e.g. `/var/lib/syncnotes`).
    #[arg(long, env = "SYNCNOTES_AUTO_MIGRATE_V08", default_value_t = true, action = clap::ArgAction::Set)]
    auto_migrate_v08: bool,
}

#[derive(Subcommand, Debug)]
enum Command {
    /// 管理与救援（可在服务运行时使用；使用 --data-dir，不要传入 v0.8 的 --db）
    Admin(AdminArgs),
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env().add_directive("info".parse().unwrap()))
        .init();

    let cli = Cli::parse();
    if let Some(Command::Admin(args)) = cli.command {
        if let Err(e) = admin::run(args) {
            eprintln!("{e}");
            std::process::exit(1);
        }
        return;
    }

    let config = ServerConfig {
        bind: cli.bind.clone(),
        data_dir: cli.data_dir,
        allow_register: cli.allow_register,
        trash_retention_days: cli.trash_retention_days,
        mdns: cli.mdns,
        mdns_name: cli.mdns_name.clone(),
        migrate_v08_dir: cli.migrate_v08_dir,
        auto_migrate_v08: cli.auto_migrate_v08,
    };

    let addr: SocketAddr = cli
        .bind
        .parse()
        .unwrap_or_else(|_| panic!("invalid --bind address: {}", cli.bind));

    let state = AppState::open(config).unwrap_or_else(|e| panic!("{e}"));
    let data_dir = state.inner.data_dir.clone();
    let pin = state.identity().pin();
    let mdns_enabled = state.config().mdns;
    let mdns_name = state.config().mdns_name.clone();
    backup::spawn_maintenance(state.clone());
    let app = build_router(state);
    tracing::info!("SyncNotes v0.9 (syncnotes-9) listening on {addr}");
    tracing::info!("Health: http://{addr}/health");
    tracing::info!("Data directory: {}", data_dir.display());
    tracing::info!("Transport pin: {pin}");
    if mdns_enabled {
        mdns::spawn(mdns_name, addr.port());
    }

    let listener = tokio::net::TcpListener::bind(addr)
        .await
        .unwrap_or_else(|e| panic!("bind {addr}: {e}"));
    axum::serve(listener, app.into_make_service_with_connect_info::<SocketAddr>())
        .await
        .expect("serve");
}
