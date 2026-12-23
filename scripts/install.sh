#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILT="$ROOT/build/Ez易压.app"
DEST="$HOME/Applications/Ez易压.app"
PREVIOUS_DEST="$HOME/Applications/Ez.app"
LEGACY_DEST="$HOME/Applications/ArchiveX.app"
APPEX_NAME="EzFinder.appex"

if [[ "${1:-}" != "--no-build" ]]; then
    "$ROOT/scripts/build.sh" release
fi

if [[ ! -d "$BUILT" ]]; then
    echo "error: $BUILT not found; run scripts/build.sh first." >&2
    exit 1
fi

echo "==> Stopping a running copy"
pkill -x "Ez易压" >/dev/null 2>&1 || true
pkill -x Ez >/dev/null 2>&1 || true
pkill -x ArchiveX >/dev/null 2>&1 || true
sleep 0.6
pkill -9 -x "Ez易压" >/dev/null 2>&1 || true
pkill -9 -x Ez >/dev/null 2>&1 || true
pkill -9 -x ArchiveX >/dev/null 2>&1 || true

echo "==> Installing to $DEST"
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
ditto "$BUILT" "$DEST"
xattr -dr com.apple.quarantine "$DEST" >/dev/null 2>&1 || true

if [[ -d "$PREVIOUS_DEST" ]]; then
    echo "==> Removing previous Ez installation"
    PREVIOUS_APPEX="$PREVIOUS_DEST/Contents/PlugIns/$APPEX_NAME"
    if [[ -d "$PREVIOUS_APPEX" ]]; then
        /usr/bin/pluginkit -r "$PREVIOUS_APPEX" >/dev/null 2>&1 || true
    fi
    rm -rf "$PREVIOUS_DEST"
fi

if [[ -d "$LEGACY_DEST" ]]; then
    echo "==> Removing previous ArchiveX installation"
    LEGACY_APPEX="$LEGACY_DEST/Contents/PlugIns/ArchiveXFinder.appex"
    if [[ -d "$LEGACY_APPEX" ]]; then
        /usr/bin/pluginkit -r "$LEGACY_APPEX" >/dev/null 2>&1 || true
    fi
    rm -rf "$LEGACY_DEST"
fi

echo "==> Registering Finder extension"
APPEX="$DEST/Contents/PlugIns/$APPEX_NAME"
STALE_APPEX="$ROOT/build/Ez易压.app/Contents/PlugIns/$APPEX_NAME"
if [[ -d "$STALE_APPEX" && "$STALE_APPEX" != "$APPEX" ]]; then
    /usr/bin/pluginkit -r "$STALE_APPEX" >/dev/null 2>&1 || true
fi
if [[ -d "$APPEX" ]]; then
    /usr/bin/pluginkit -a "$APPEX" >/dev/null 2>&1 || true
    /usr/bin/pluginkit -e use -i com.archivex.app.finder >/dev/null 2>&1 || true
    echo "==> Reloading Finder to load the extension"
    /usr/bin/killall Finder >/dev/null 2>&1 || true
    sleep 1
    open "$HOME" >/dev/null 2>&1 || true
fi

echo "==> Launching Ez易压"
open "$DEST"

cat <<'EOF'

Ez易压已安装到 ~/Applications。

如果 Finder 右键菜单没有出现，请打开：
  系统设置 → 通用 → 登录项与扩展 → Finder 扩展 → 勾选 Ez易压 Finder

也可以打开 Ez易压，点击欢迎页中的“去启用…”按钮。
EOF
