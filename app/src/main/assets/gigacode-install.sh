#!/bin/sh

set -u

BASE_URL='https://gigacode.ru'
MANIFEST="$BASE_URL/jarvis/versions"
ROOT="$HOME/.local/opt/gigacode-cli"
BIN="$HOME/.local/bin"

case "$(uname -m)" in
  x86_64|amd64) TYPE='CLI_LINUX' ;;
  aarch64|arm64) TYPE='CLI_MAC_ARM64' ;;
  *) echo "gigacode: unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac

fetch_manifest() {
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$MANIFEST"
  elif command -v wget >/dev/null 2>&1; then wget -qO- "$MANIFEST"
  else return 1; fi
}

pick() {
  python3 -c '
import json, sys
entries = json.load(sys.stdin)
kind, wanted = sys.argv[1], sys.argv[2]
cands = [e for e in entries if e.get("type") == kind and e.get("download")]
if wanted:
    cands = [e for e in cands if e.get("version") == wanted]
else:
    def key(e):
        return [int(p) if p.isdigit() else 0 for p in str(e.get("version", "")).split(".")[:3]]
    cands.sort(key=key)
if not cands:
    sys.exit(1)
print(cands[-1]["version"], cands[-1]["download"])
' "$1" "$2"
}

download() {
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"
  else wget -qO "$2" "$1"; fi
}

manifest="$(fetch_manifest)" || { echo "gigacode: cannot reach $MANIFEST" >&2; exit 1; }

pick_one="$TYPE"${GIGACODE_VERSION:-}
line="$(printf '%s' "$manifest" | pick "$TYPE" "${GIGACODE_VERSION:-}")" || {
  echo "gigacode: no client for $TYPE in the versions manifest" >&2
  exit 1
}
version="${line%% *}"
url="${line#* }"

tmp="$(mktemp -d)" || exit 1
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
download "$url" "$tmp/client.tar.gz" || { echo "gigacode: download failed" >&2; exit 1; }
tar -xzf "$tmp/client.tar.gz" -C "$tmp" || { echo "gigacode: cannot extract the archive" >&2; exit 1; }
payload="$tmp/gigacode"
[ -f "$payload/lib/cli-entry.js" ] || { echo "gigacode: unexpected archive layout" >&2; exit 1; }

mkdir -p "$ROOT" "$BIN"
rm -rf "$ROOT/$version"
mv "$payload" "$ROOT/$version"
printf '%s\n' "$version" > "$ROOT/current-version.txt"

printf '%s\n' '#!/usr/bin/env sh' \
  '# Managed by the launcher.' \
  "exec \"$ROOT/\$(cat \"$ROOT/current-version.txt\")\"/bin/gigacode \"\$@\"" > "$BIN/gigacode"
chmod +x "$BIN/gigacode"
