#!/usr/bin/env bash
# Fail if the product version strings in this repo do not all agree.
# Used as an early CI job, and by scripts/verify-android-release.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

fail() { echo "version-consistency: $*" >&2; exit 1; }

# pubspec: version: 0.9.0+33  (optional quotes)
pubspec_line="$(sed -nE 's/^version:[[:space:]]*["'\'']?([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)["'\'']?[[:space:]]*$/\1+\2/p' app/pubspec.yaml | head -1)"
[ -n "$pubspec_line" ] || fail "could not parse version from app/pubspec.yaml"
pubspec_name="${pubspec_line%%+*}"
pubspec_code="${pubspec_line##*+}"
[[ "$pubspec_code" =~ ^[0-9]+$ ]] || fail "pubspec build number is not an integer: $pubspec_code"

read_quoted() {
  local file="$1" pattern="$2" label="$3"
  local value
  value="$(sed -nE "$pattern" "$file" | head -1)"
  [ -n "$value" ] || fail "could not parse $label from $file"
  printf '%s' "$value"
}

app_version="$(read_quoted app/lib/version.dart \
  "s/^const[[:space:]]+appVersion[[:space:]]*=[[:space:]]*['\"]([^'\"]+)['\"];[[:space:]]*$/\\1/p" \
  "appVersion")"

web_manifest_version="$(python3 - <<'PY'
import json, sys
from pathlib import Path
data = json.loads(Path("app/web/manifest.json").read_text())
version = data.get("version")
if not version:
    raise SystemExit("app/web/manifest.json is missing version")
print(version)
PY
)"

cargo_version="$(python3 - <<'PY'
import sys
from pathlib import Path
text = Path("server/Cargo.toml").read_text()
in_package = False
for line in text.splitlines():
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        in_package = stripped == "[package]"
        continue
    if in_package and stripped.startswith("version"):
        q = stripped.split("=", 1)[1].strip().strip('"').strip("'")
        print(q)
        sys.exit(0)
sys.exit("could not parse server/Cargo.toml [package] version")
PY
)"

lock_version="$(python3 - <<'PY'
import sys
from pathlib import Path
text = Path("server/Cargo.lock").read_text().splitlines()
i = 0
while i < len(text):
    if text[i].strip() == "name = \"syncnotes-server\"":
        for j in range(i + 1, min(i + 8, len(text))):
            line = text[j].strip()
            if line.startswith("version = "):
                print(line.split("=", 1)[1].strip().strip('"'))
                sys.exit(0)
            if line.startswith("["):
                break
    i += 1
sys.exit("could not parse syncnotes-server version in server/Cargo.lock")
PY
)"

echo "pubspec.yaml:          ${pubspec_name}+${pubspec_code}"
echo "settings appVersion:   ${app_version}"
echo "web manifest version:  ${web_manifest_version}"
echo "server Cargo.toml:     ${cargo_version}"
echo "server Cargo.lock:     ${lock_version}"

mismatch=0
for pair in \
  "settings appVersion:${app_version}" \
  "web manifest version:${web_manifest_version}" \
  "server Cargo.toml:${cargo_version}" \
  "server Cargo.lock:${lock_version}"
do
  label="${pair%%:*}"
  value="${pair#*:}"
  if [ "$value" != "$pubspec_name" ]; then
    echo "version-consistency: $label is $value, but pubspec versionName is $pubspec_name" >&2
    mismatch=1
  fi
done
[ "$mismatch" -eq 0 ] || fail "version strings disagree; will not publish"

# On a tag build, the versionName must equal the tag (strip leading v).
tag_name="${SYNCNOTES_RELEASE_TAG:-}"
if [ -z "$tag_name" ]; then
  if [ "${GITHUB_REF_TYPE:-}" = "tag" ]; then
    tag_name="${GITHUB_REF_NAME:-}"
  elif [[ "${GITHUB_REF:-}" == refs/tags/* ]]; then
    tag_name="${GITHUB_REF#refs/tags/}"
  fi
fi
if [ -n "$tag_name" ]; then
  expected="${tag_name#v}"
  if [ "$pubspec_name" != "$expected" ]; then
    fail "pubspec versionName $pubspec_name does not match git tag $tag_name"
  fi
  echo "git tag:               $tag_name (matches $pubspec_name)"
fi

echo "version-consistency: ok"
