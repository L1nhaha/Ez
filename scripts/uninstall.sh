#!/bin/bash
set -euo pipefail

DEST="$HOME/Applications/Ez易压.app"
PREVIOUS_DEST="$HOME/Applications/Ez.app"
LEGACY_DEST="$HOME/Applications/ArchiveX.app"

echo "==> Quitting Ez易压"
pkill -x "Ez易压" >/dev/null 2>&1 || true
pkill -x Ez >/dev/null 2>&1 || true
pkill -x ArchiveX >/dev/null 2>&1 || true
sleep 0.4
pkill -9 -x "Ez易压" >/dev/null 2>&1 || true
pkill -9 -x Ez >/dev/null 2>&1 || true
pkill -9 -x ArchiveX >/dev/null 2>&1 || true

echo "==> Disabling Finder extension"
/usr/bin/pluginkit -e ignore -i com.archivex.app.finder >/dev/null 2>&1 || true
/usr/bin/killall Finder >/dev/null 2>&1 || true

echo "==> Restoring system default archive handlers"
for APP in "$DEST" "$PREVIOUS_DEST" "$LEGACY_DEST"; do
    BINARY="$APP/Contents/MacOS/Ez易压"
    if [[ ! -x "$BINARY" ]]; then
        BINARY="$APP/Contents/MacOS/Ez"
    fi
    if [[ ! -x "$BINARY" ]]; then
        BINARY="$APP/Contents/MacOS/ArchiveX"
    fi
    if [[ -x "$BINARY" ]] && strings "$BINARY" | grep -q -- "--set-double-click"; then
        "$BINARY" --set-double-click system >/dev/null 2>&1 || true
        break
    fi
done

echo "==> Removing application"
rm -rf "$DEST"
rm -rf "$PREVIOUS_DEST"
rm -rf "$LEGACY_DEST"

echo "==> Removing caches and command files"
rm -rf "$HOME/Library/Application Support/Ez"
rm -rf "$HOME/Library/Caches/Ez"
rm -rf "$HOME/Library/Application Support/Ez易压"
rm -rf "$HOME/Library/Caches/Ez易压"
rm -rf "$HOME/Library/Application Support/ArchiveX"
rm -rf "$HOME/Library/Caches/ArchiveX"
rm -rf "$HOME/Library/Saved Application State/com.archivex.app.savedState"
defaults delete com.archivex.app >/dev/null 2>&1 || true

echo "Ez易压 has been removed."
