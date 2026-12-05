# SyncNotes 服务端（v0.9 重写）

这一目录是 **syncnotes-9** 协议的新服务端，不兼容 v0.8 的协议、API 或数据库。上一份可发布的服务器在 Git 标签 `v0.8.5`。

当前分支只包含可编译的骨架（配置、`GET /health`、模块划分）。认证、同步、文件与备份在里程碑 M1 起实现。设计见仓库根目录的 `docs/v0.9-protocol.md` 与 `docs/v0.9-rebuild.md`。

```bash
cargo test --all-targets
cargo run -- --bind 127.0.0.1:7700
curl -s http://127.0.0.1:7700/health
```

磁盘存储仍不加密（登录密码除外）。安装脚本重写时必须遵守：默认不改防火墙；未询问不得加规则；不得去动已禁用或未安装的防火墙。
