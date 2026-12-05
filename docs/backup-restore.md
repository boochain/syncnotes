# 立即同步、备份与恢复（v0.9）

SyncNotes v0.9 在设置里提供：立即同步、清缓存重同步、备份、导出、恢复，以及可选的「导入 0.8 备份」。备份与导出使用同一格式 `syncnotes-backup-9`（版本化 zip 目录包：`manifest.json`、`items.json`、可选 `reads.json` / `outbox.json`、`files/{blob_id}`）。已完成的附件字节写在 `files/` 里，文件名和 MIME 仍在 `items.json`。不会自动打开 v0.8 的数据库。用户明确选择时，可以把 v0.8 的 `syncnotes-export` zip 转成当前账号的数据；新备份不必能被 0.8 读取。

数据在服务器硬盘上仍然是明文，不会用密码加密存储。线路走 `syncnotes-9-transport`，不是 seal-v1。

更细的包布局与接口见 [`v0.9-protocol.md`](v0.9-protocol.md) 第 5 节。

## 立即同步

只上传本机尚未同步的修改（以及以后未传完的附件）。已经同步过的内容不会重传。不要把它理解成「把本地已有内容再发一遍」。离线时保留本地队列并给出原因。

入口：设置 → 立即同步。另有「清缓存重同步」：清空本机缓存后从服务器重新拉取，尚未同步的修改会保留，这同样不是重发全部已有内容。

## 备份

1. 若已连上服务器，先做立即同步，再下载服务器导出的 zip（含条目、回收站墓碑；已读通常写在条目里）。
2. 把本机尚未同步的修改叠到 `outbox.json`，并并入仅存在于本机的条目。
3. 离线或下载失败时，退回打包本机缓存。

备份文件本身不加密。请把它放到自己认为安全的位置。

## 导出

导出使用相同的 `syncnotes-backup-9` 格式，但直接打包本机当前数据，不强制先同步。适合「先留一份手头上的东西」。

## 恢复

恢复写入**当前已登录账号**，用户名和密码不变。

1. 先请你保存一份恢复前备份；若跳过，请自行确认风险。
2. 选择 `syncnotes-backup-9` zip。服务器会再在数据目录的 `safety/` 里写一份保险副本，然后用备份替换该账号数据（备份中没有的条目写成 `purged` 墓碑）。
3. 成功后已连接设备会收到 `resync` 并重新拉取。

过程有确认、进度和失败说明。不支持把备份恢复到另一个用户。v0.9 的 zip 用「恢复」。v0.8 的 `syncnotes-export` zip 用设置里的「导入 0.8 备份」，这是单独的一步，不会在服务启动时发生。

## 管理命令

服务器运行时也可以用：

```bash
syncnotes-server admin list-users --data-dir /path/to/syncnotes-9
syncnotes-server admin export --data-dir /path --username ada --output ada.zip
syncnotes-server admin restore --data-dir /path --username ada --input ada.zip
syncnotes-server admin reset-password --data-dir /path --username ada --password '新密码至少8位'
```

安装脚本 `scripts/syncnotes-server.sh` 的 `export` / `restore` / `list-users` / `reset-password` 走同一套命令，使用 `SYNCNOTES_DATA`，不会迁移 v0.8 数据。
