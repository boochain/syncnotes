#!/usr/bin/env bash
# 把 flutter build web --wasm --release 的输出打包成 dist/SyncNotes-web-vX.Y.Z.zip
# 与 .github/workflows/build.yml 的 Flutter web 作业保持一致。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [ "${1-}" = "--build" ]; then
  (cd app && flutter pub get && flutter build web --wasm --release --no-web-resources-cdn)
fi

WEB="app/build/web"
if [ ! -f "$WEB/index.html" ]; then
  echo "找不到 $WEB/index.html，请先运行: cd app && flutter build web --wasm --release（或传入 --build）" >&2
  exit 1
fi

VER="$(sed -nE 's/^version:[[:space:]]*["'\'']?([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+["'\'']?[[:space:]]*$/\1/p' app/pubspec.yaml | head -1)"
[ -n "$VER" ] || { echo "无法从 app/pubspec.yaml 解析版本号" >&2; exit 1; }

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
DEST="$STAGING/syncnotes-web"
mkdir -p "$DEST"
cp -a "$WEB"/. "$DEST"/
find "$DEST" -name '*.map' -delete
mkdir -p "$DEST/deploy"
cp deploy/Caddyfile.web.example "$DEST/deploy/"
cp deploy/nginx-web.conf.example "$DEST/deploy/"
cp docs/v0.9-flutter-web.md "$DEST/README-web.md"

mkdir -p dist
ZIP="dist/SyncNotes-web-v${VER}.zip"
rm -f "$ZIP"
(cd "$STAGING" && zip -qr "$ROOT/$ZIP" syncnotes-web)
echo "已生成 $ZIP"
sha256sum "$ZIP"
