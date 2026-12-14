#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/ArchiveX.app"
APPEX="$APP/Contents/PlugIns/ArchiveXFinder.appex"
CONFIG="${1:-release}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
SDK="$(xcrun --show-sdk-path)"
SWIFTC="$(xcrun -f swiftc)"
ARCH="$(uname -m)"
TARGET="$ARCH-apple-macos13.0"
MODULE_CACHE="$ROOT/.build/ModuleCache"
SWIFT_FLAGS=(-swift-version 5 -target "$TARGET" -sdk "$SDK" -module-cache-path "$MODULE_CACHE")
if [[ "$CONFIG" == "release" ]]; then
    SWIFT_FLAGS+=(-O)
else
    SWIFT_FLAGS+=(-Onone -g)
fi

if [[ ! -x "$ROOT/Vendor/7zz" ]]; then
    echo "error: Vendor/7zz is missing. Run scripts/build-7zip.sh first." >&2
    exit 1
fi

echo "==> Cleaning build directory"
rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/PlugIns"
mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
mkdir -p "$MODULE_CACHE"

echo "==> Copying bundle metadata and resources"
cp "$ROOT/Resources/Info-App.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/Info-Finder.plist" "$APPEX/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
printf 'XPC!????' > "$APPEX/Contents/PkgInfo"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
cp "$ROOT/Vendor/7zz" "$APP/Contents/Resources/7zz"
mkdir -p "$APP/Contents/Resources/Licenses"
cp "$ROOT/Vendor/Licenses/"* "$APP/Contents/Resources/Licenses/" 2>/dev/null || true
chmod +x "$APP/Contents/Resources/7zz"
xattr -c "$APP/Contents/Resources/7zz" 2>/dev/null || true

echo "==> Compiling app (Swift $ARCH)"
"$SWIFTC" \
    "${SWIFT_FLAGS[@]}" \
    -module-name ArchiveXApp \
    -framework AppKit \
    -framework FinderSync \
    -framework QuickLookUI \
    -framework UniformTypeIdentifiers \
    -framework UserNotifications \
    "$ROOT"/Sources/Shared/*.swift \
    "$ROOT"/Sources/App/*.swift \
    -o "$APP/Contents/MacOS/ArchiveX"

echo "==> Compiling Finder Sync extension"
"$SWIFTC" \
    "${SWIFT_FLAGS[@]}" \
    -parse-as-library \
    -application-extension \
    -module-name ArchiveXFinder \
    -framework FinderSync \
    -framework AppKit \
    -Xlinker -e -Xlinker _NSExtensionMain \
    "$ROOT"/Sources/Shared/ArchiveCommand.swift \
    "$ROOT"/Sources/Shared/ArchiveTypes.swift \
    "$ROOT"/Sources/Shared/Formatting.swift \
    "$ROOT"/Sources/Finder/FinderSync.swift \
    -o "$APPEX/Contents/MacOS/ArchiveXFinder"

echo "==> Validating plists"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
plutil -lint "$APPEX/Contents/Info.plist" >/dev/null

echo "==> Signing ($CODESIGN_IDENTITY)"
codesign --force --sign "$CODESIGN_IDENTITY" --timestamp=none "$APP/Contents/Resources/7zz" >/dev/null
codesign --force --sign "$CODESIGN_IDENTITY" --timestamp=none \
    --entitlements "$ROOT/Resources/ArchiveXFinder.entitlements" "$APPEX" >/dev/null
codesign --force --sign "$CODESIGN_IDENTITY" --timestamp=none "$APP" >/dev/null
codesign --verify --deep --strict --verbose=1 "$APP"

echo "==> Built $APP"
