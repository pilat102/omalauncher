#!/bin/sh

set -u

BASE_URL='https://gigacode.ru'
MANIFEST="$BASE_URL/jarvis/versions"
ROOT="$HOME/.local/opt/gigacode-cli"
BIN="$HOME/.local/bin"
TYPE='CLI_LINUX'

case "$(uname -m)" in
  aarch64|arm64) ARM=1 ;;
  *) ARM=0 ;;
esac

fail() {
  echo "gigacode: $1" >&2
  exit 1
}

fetch() {
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"
  elif command -v wget >/dev/null 2>&1; then wget -qO "$2" "$1"
  else fail "no curl or wget"
  fi
}

manifest="$(mktemp)" || exit 1
archive="$(mktemp)" || exit 1
unpacked="$(mktemp -d)" || exit 1
trap 'rm -rf "$manifest" "$archive" "$unpacked"' EXIT HUP INT TERM

fetch "$MANIFEST" "$manifest" || fail "cannot reach $MANIFEST"

command -v jq >/dev/null 2>&1 || {
  pacman -S --noconfirm jq >/dev/null 2>&1 || fail "cannot install jq"
}

line="$(jq -r --arg t "$TYPE" '
  [.[] | select(.type == $t and (.download // "") != "")]
  | sort_by(.version | split(".") | map(tonumber? // 0))
  | last
  | "\(.version)\t\(.download)"' "$manifest" 2>/dev/null)" || fail "cannot read the versions manifest"

[ -n "$line" ] && [ "${line#*	}" != "$line" ] || fail "no $TYPE build in the versions manifest"
version="${line%%	*}"
url="${line#*	}"

fetch "$url" "$archive" || fail "cannot download $version"
tar -xzf "$archive" -C "$unpacked" || fail "cannot extract the archive"
payload="$unpacked/gigacode"
[ -f "$payload/lib/cli-entry.js" ] || fail "unexpected archive layout"

if [ "$ARM" = 1 ]; then
  if ! command -v node >/dev/null 2>&1; then
    pacman -S --noconfirm nodejs >/dev/null 2>&1 || fail "cannot install nodejs"
  fi
  command -v node >/dev/null 2>&1 || fail "no node to run GigaCode"
  rm -f "$payload/runtime/node/bin/node"
  ln -s "$(command -v node)" "$payload/runtime/node/bin/node"
  rm -rf "$payload/native/keytar" "$payload/lib/node_modules/keytar"
fi

mkdir -p "$ROOT" "$BIN"
rm -rf "$ROOT/$version"
mv "$payload" "$ROOT/$version"
printf '%s\n' "$version" > "$ROOT/current-version.txt"

printf '%s\n' '#!/usr/bin/env sh' \
  '# Managed by the launcher.' \
  "exec \"$ROOT/\$(cat \"$ROOT/current-version.txt\")\"/bin/gigacode \"\$@\"" > "$BIN/gigacode"
chmod +x "$BIN/gigacode"
