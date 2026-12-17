# SyncNotes 服务端（v0.9 重写）

这一目录是 **syncnotes-9** 协议的新服务端，不兼容 v0.8 的协议、API 或数据库。上一份可发布的服务器在 Git 标签 `v0.8.5`。

包含认证与刷新令牌、`syncnotes-9-transport` 加密运输、`/v1/call` 与 `/v1/sync` 实时同步、`/v1/blobs` 分片文件管道、备份/还原、管理救援 CLI、局域网 mDNS 广播与可选的 v0.8 备份导入。设计见仓库根目录的 `docs/v0.9-protocol.md` 与 `docs/v0.9-rebuild.md`。

```bash
cargo test --all-targets
cargo run -- --bind 127.0.0.1:7700
curl -s http://127.0.0.1:7700/health
```

磁盘存储仍不加密（登录密码除外）。安装脚本重写时必须遵守：默认不改防火墙；未询问不得加规则；不得去动已禁用或未安装的防火墙。
