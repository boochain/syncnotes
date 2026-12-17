# SyncNotes 网页版（历史说明）

v0.9 的网页客户端是 **Flutter Web（Wasm）**，与 Android / Windows / Linux 共用 `app/`，不再维护一套平行的 React 界面。

请改看：

- 构建与部署：[`v0.9-flutter-web.md`](v0.9-flutter-web.md)
- 同源反代示例：[`../deploy/Caddyfile.web.example`](../deploy/Caddyfile.web.example)、[`../deploy/nginx-web.conf.example`](../deploy/nginx-web.conf.example)
- 打包：[`../scripts/package-web.sh`](../scripts/package-web.sh)
- 四端一致性：[`qa/v0.9-four-client-audit.md`](qa/v0.9-four-client-audit.md)

仓库根目录的 `web/` 只保留一份指向说明。React / Vite 源码已从本重写分支移除，以免再和 Flutter 网页分叉。若要查阅 v0.8.5 的 React 站点或当时的 `/api/`、`/ws` 反代示例，请检出标签 `v0.8.5`：

```bash
git checkout v0.8.5 -- web docs/web-client.md
```

仍然有效的约定：网页必须能单独放到 Nginx / Caddy / 任意静态主机，不要把网页客户端塞进 Rust 服务器进程。v0.9 同源反代转发的是 `/health` 与 `/v1/*`（含 `/v1/sync` WebSocket），并应带 COOP/COEP 响应头以启用 Wasm 多线程。

本文其余内容（Node 构建、`web/dist/`、`syncnotes-seal-v1`、`kind=task` 读写说明等）只适用于已发布的 v0.8.5 React 站点，不再描述本分支的产品网页。
