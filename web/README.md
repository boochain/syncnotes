# 旧 React 网页客户端已退役

v0.9 的网页客户端是 Flutter Web（`cd app && flutter build web --wasm --release`），
与 Android / Windows / Linux 共用 `app/`，说明见 [`docs/v0.9-flutter-web.md`](../docs/v0.9-flutter-web.md)。

同源反代示例已迁到：

- [`deploy/Caddyfile.web.example`](../deploy/Caddyfile.web.example)
- [`deploy/nginx-web.conf.example`](../deploy/nginx-web.conf.example)

打包脚本是 [`scripts/package-web.sh`](../scripts/package-web.sh)，产物为 `dist/SyncNotes-web-vX.Y.Z.zip`。

本目录下的 React / Vite 工程已从本分支移除，不再构建，也不再作为可发布的网页产品。
若需要查阅 v0.8.5 的 React 站点源码或旧的 `/api/`、`/ws` 反代示例，请检出标签 `v0.8.5`：

```bash
git checkout v0.8.5 -- web
```

请不要在本目录恢复一套与 Flutter Web 平行的产品界面。
