#!/bin/bash
set -euo pipefail

DEST="$HOME/Applications/ArchiveX.app"

echo "==> Quitting ArchiveX"
pkill -x ArchiveX >/dev/null 2>&1 || true
sleep 0.4
pkill -9 -x ArchiveX >/dev/null 2>&1 || true

echo "==> Disabling Finder extension"
/usr/bin/pluginkit -e ignore -i com.archivex.app.finder >/dev/null 2>&1 || true
/usr/bin/killall Finder >/dev/null 2>&1 || true

echo "==> Restoring system default archive handlers"
if [[ -x "$DEST/Contents/MacOS/ArchiveX" ]] && strings "$DEST/Contents/MacOS/ArchiveX" | grep -q -- "--set-double-click"; then
    "$DEST/Contents/MacOS/ArchiveX" --set-double-click system >/dev/null 2>&1 || true
fi

echo "==> Removing application"
rm -rf "$DEST"

echo "==> Removing caches and command files"
rm -rf "$HOME/Library/Application Support/ArchiveX"
rm -rf "$HOME/Library/Caches/ArchiveX"
rm -rf "$HOME/Library/Saved Application State/com.archivex.app.savedState"
defaults delete com.archivex.app >/dev/null 2>&1 || true

echo "ArchiveX has been removed."
