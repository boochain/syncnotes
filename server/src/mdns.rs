//! LAN advertisement for `_syncnotes._tcp`.
//!
//! This only sends multicast DNS. It does not install a firewall, enable one,
//! or open a port. If the host has no multicast route the daemon fails and
//! the server keeps running; clients can still type an address.

use std::time::Duration;

/// Service type advertised on the LAN. Not the v0.8 WebSocket path.
pub const SERVICE_TYPE: &str = "_syncnotes._tcp.local.";

pub fn spawn(name: String, port: u16) {
    let name = if name.trim().is_empty() {
        "SyncNotes".to_string()
    } else {
        name
    };
    tokio::task::spawn_blocking(move || {
        let daemon = match mdns_sd::ServiceDaemon::new() {
            Ok(daemon) => daemon,
            Err(err) => {
                tracing::warn!("mDNS 不可用，登录页仍可手动填写地址: {err}");
                return;
            }
        };
        let service = mdns_sd::ServiceInfo::new(
            SERVICE_TYPE,
            &name,
            &format!("{name}.local."),
            "",
            port,
            &[("path", "/health"), ("proto", "syncnotes-9")][..],
        );
        let info = match service {
            Ok(info) => info.enable_addr_auto(),
            Err(err) => {
                tracing::warn!("mDNS 服务描述无效: {err}");
                return;
            }
        };
        if let Err(err) = daemon.register(info) {
            tracing::warn!("mDNS 注册失败（未修改防火墙）: {err}");
            return;
        }
        tracing::info!("mDNS 正在广播 {SERVICE_TYPE} 端口 {port}（未修改防火墙）");
        loop {
            std::thread::sleep(Duration::from_secs(3600));
        }
    });
}
