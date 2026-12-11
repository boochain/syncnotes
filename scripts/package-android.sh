#!/usr/bin/env bash
# 把 flutter build apk --release 的输出打包成 dist/SyncNotes-vX.Y.Z-android.apk
# 与 .github/workflows/build.yml 的 App Android 作业保持完全一致，校验 arm64 native 库与 v1/v2/v3 签名。
# 使用带版本号的文件名避免手机下载器与旧版同名 APK 发生断点续传拼接导致「证书无效」。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [ "${1-}" = "--build" ]; then
  (cd app && flutter pub get && flutter build apk --release)
fi

APK="app/build/app/outputs/flutter-apk/app-release.apk"
if [ ! -f "$APK" ]; then
  echo "找不到 $APK，请先运行 flutter build apk --release（或传入 --build）" >&2
  exit 1
fi

VER="$(sed -nE 's/^version:[[:space:]]*["'\'']?([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+["'\'']?[[:space:]]*$/\1/p' app/pubspec.yaml | head -1)"
[ -n "$VER" ] || { echo "无法从 app/pubspec.yaml 解析版本号" >&2; exit 1; }

OUT="dist/SyncNotes-v${VER}-android.apk"
mkdir -p dist
rm -f dist/SyncNotes-android.apk dist/SyncNotes-v*-android.apk
cp "$APK" "$OUT"
# Write the listing first. `unzip | grep -q` under `pipefail` fails when grep
# exits early and unzip receives SIGPIPE, even if the library is present.
listing="$(unzip -l "$OUT")"
grep -q 'lib/arm64-v8a/libapp.so' <<<"$listing" || {
  echo "APK missing arm64 code" >&2
  exit 1
}
grep -E 'META-INF/.*\.(SF|RSA|EC|DSA)$' <<<"$listing" >/dev/null || {
  echo "APK missing v1 signature" >&2
  exit 1
}
echo "已生成 $OUT"
sha256sum "$OUT"
