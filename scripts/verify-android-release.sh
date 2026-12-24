#!/usr/bin/env bash
# Verify a packaged SyncNotes Android APK before it can be published.
#  - versionName matches pubspec (and the git tag, when this is a tag build)
#  - versionCode matches the pubspec build number, and is greater than the
#    previous GitHub release APK's versionCode (tag builds only)
#  - the APK is signed with the official SyncNotes certificate
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

OFFICIAL_CERT_SHA256="4eed67b836d5712bd2c9200e153433353f0e0f4ef96071a0bbdad29bc8cf81d9"

fail() { echo "android-release-gate: $*" >&2; exit 1; }

# Cheap source-of-truth check first (also run as its own early CI job).
bash "$ROOT/scripts/check-version-consistency.sh"

pubspec_line="$(sed -nE 's/^version:[[:space:]]*["'\'']?([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)["'\'']?[[:space:]]*$/\1+\2/p' app/pubspec.yaml | head -1)"
pubspec_name="${pubspec_line%%+*}"
pubspec_code="${pubspec_line##*+}"

APK="${1:-}"
if [ -z "$APK" ]; then
  if [ -f "dist/SyncNotes-v${pubspec_name}-android.apk" ]; then
    APK="dist/SyncNotes-v${pubspec_name}-android.apk"
  else
    APK="dist/SyncNotes-android.apk"
  fi
fi
[ -f "$APK" ] || fail "APK not found: $APK"

find_build_tool() {
  local name="$1"
  if command -v "$name" >/dev/null 2>&1; then
    command -v "$name"
    return 0
  fi
  local root found
  for root in ${ANDROID_SDK_ROOT:-} ${ANDROID_HOME:-} "$HOME/Android/Sdk" /usr/local/lib/android/sdk /home/box/Android/sdk; do
    [ -n "$root" ] && [ -d "$root/build-tools" ] || continue
    found="$(ls -d "$root"/build-tools/*/ 2>/dev/null | sort -V | tail -1 || true)"
    if [ -n "$found" ] && [ -x "${found}${name}" ]; then
      printf '%s' "${found}${name}"
      return 0
    fi
  done
  return 1
}

AAPT="$(find_build_tool aapt)" || fail "aapt not found (need Android build-tools)"
APKSIGNER="$(find_build_tool apksigner)" || fail "apksigner not found (need Android build-tools)"

BADGING="$("$AAPT" dump badging "$APK")"
apk_name="$(printf '%s\n' "$BADGING" | sed -nE "s/.*versionName='([^']+)'.*/\1/p" | head -1)"
apk_code="$(printf '%s\n' "$BADGING" | sed -nE "s/.*versionCode='([^']+)'.*/\1/p" | head -1)"
[ -n "$apk_name" ] && [ -n "$apk_code" ] || fail "could not parse version from aapt dump badging"

echo "aapt: versionName=$apk_name versionCode=$apk_code"
echo "pubspec: ${pubspec_name}+${pubspec_code}"

tag_name="${SYNCNOTES_RELEASE_TAG:-}"
if [ -z "$tag_name" ]; then
  if [ "${GITHUB_REF_TYPE:-}" = "tag" ]; then
    tag_name="${GITHUB_REF_NAME:-}"
  elif [[ "${GITHUB_REF:-}" == refs/tags/* ]]; then
    tag_name="${GITHUB_REF#refs/tags/}"
  fi
fi

expected_name="$pubspec_name"
if [ -n "$tag_name" ]; then
  expected_name="${tag_name#v}"
fi

if [ "$apk_name" != "$expected_name" ]; then
  fail "APK versionName is $apk_name, expected $expected_name (pubspec/tag). Will not publish."
fi
if [ "$apk_code" != "$pubspec_code" ]; then
  fail "APK versionCode is $apk_code, expected $pubspec_code from pubspec. Will not publish."
fi

if [ -n "$tag_name" ]; then
  if ! command -v gh >/dev/null 2>&1; then
    fail "gh is required on tag builds to compare versionCode with the previous release APK"
  fi
  prev_tag="$(gh release list --exclude-drafts --limit 50 --json tagName,isPrerelease,createdAt \
    --jq "[.[] | select((.isPrerelease | not) and .tagName != \"$tag_name\")] | sort_by(.createdAt) | reverse | .[0].tagName" \
    2>/dev/null || true)"
  if [ -z "$prev_tag" ] || [ "$prev_tag" = "null" ]; then
    fail "could not determine the previous GitHub release to compare versionCode against"
  fi
  echo "previous release: $prev_tag"
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT
  if ! gh release download "$prev_tag" --pattern '*android*.apk' --dir "$tmpdir"; then
    fail "could not download Android APK from $prev_tag"
  fi
  prev_apk="$(find "$tmpdir" -maxdepth 1 -type f -name '*.apk' | head -1)"
  [ -n "$prev_apk" ] && [ -f "$prev_apk" ] || fail "downloaded APK missing from $prev_tag"
  prev_code="$("$AAPT" dump badging "$prev_apk" | sed -nE "s/.*versionCode='([^']+)'.*/\1/p" | head -1)"
  [ -n "$prev_code" ] || fail "could not parse versionCode from $prev_tag APK"
  echo "previous versionCode: $prev_code"
  if ! [ "$apk_code" -gt "$prev_code" ]; then
    fail "APK versionCode $apk_code is not greater than $prev_tag's versionCode $prev_code. Will not publish."
  fi
fi

# Verify signature across all schemes (v1 + v2 + v3 from minSdk 23) and official certificate.
# Do not print keystore secrets.
verify_out="$("$APKSIGNER" verify --verbose --min-sdk-version 23 --print-certs "$APK" 2>&1)" || {
  echo "$verify_out" >&2
  fail "apksigner verify failed"
}
echo "$verify_out"

for scheme in "v1 scheme (JAR signing): true" "v2 scheme (APK Signature Scheme v2): true" "v3 scheme (APK Signature Scheme v3): true"; do
  grep -Fq "$scheme" <<<"$verify_out" || fail "APK missing expected verification: $scheme"
done

# Structural integrity check: no zip gaps, proper .so / resources.arsc alignment, exact CHUNKED_SHA256 match.
if command -v python3 >/dev/null 2>&1 && [ -f "$ROOT/scripts/inspect-apk-structure.py" ]; then
  struct_out="$(python3 "$ROOT/scripts/inspect-apk-structure.py" "$APK")"
  grep -Fq "gaps []" <<<"$struct_out" || { echo "$struct_out" >&2; fail "APK has zip gaps"; }
  grep -Fq "issues []" <<<"$struct_out" || { echo "$struct_out" >&2; fail "APK has alignment or zip header issues"; }
  grep -Fq "testzip None" <<<"$struct_out" || { echo "$struct_out" >&2; fail "APK failed zipfile.testzip()"; }
  recomp="$(sed -nE 's/^ recomputed CHUNKED_SHA256 ([0-9a-f]+).*/\1/p' <<<"$struct_out" | head -1)"
  [ -n "$recomp" ] && grep -Eq "^[[:space:]]+digest .* ${recomp}$" <<<"$struct_out" || { echo "$struct_out" >&2; fail "APK CHUNKED_SHA256 verification failed"; }
  echo "apk-structure: ok (no gaps/issues, CHUNKED_SHA256=$recomp)"
fi

# Collect every certificate SHA-256 digest apksigner printed (ignoring public key SHA-256
# printed under --verbose) and require an exact official match.
mapfile -t certs < <(printf '%s\n' "$verify_out" | sed -nE 's/.*certificate SHA-256 digest:[[:space:]]*([0-9A-Fa-f]+).*/\1/p')
[ "${#certs[@]}" -gt 0 ] || fail "apksigner did not print a certificate SHA-256 digest"

official_lc="$(printf '%s' "$OFFICIAL_CERT_SHA256" | tr 'A-F' 'a-f')"
matched=0
for digest in "${certs[@]}"; do
  digest_lc="$(printf '%s' "$digest" | tr 'A-F' 'a-f')"
  if [ "$digest_lc" = "$official_lc" ]; then
    matched=1
  else
    echo "android-release-gate: wrong signing key, will not publish (certificate SHA-256 digest $digest_lc, expected $official_lc)" >&2
    exit 1
  fi
done
[ "$matched" -eq 1 ] || fail "wrong signing key, will not publish"

echo "android-release-gate: ok (versionName=$apk_name versionCode=$apk_code official cert)"
