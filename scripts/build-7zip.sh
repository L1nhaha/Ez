#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="26.05"
SRC="${SEVENZIP_SRC:-$ROOT/.build/7zip-$VERSION}"
TARBALL="$ROOT/.build/7zip-$VERSION.tar.gz"

if [[ ! -d "$SRC" ]]; then
    mkdir -p "$ROOT/.build"
    if [[ ! -f "$TARBALL" ]]; then
        CACHE="${HOMEBREW_CACHE:-$HOME/Library/Caches/Homebrew}"
        if compgen -G "$CACHE/downloads/*7zip-$VERSION.tar.gz" >/dev/null; then
            TARBALL="$(compgen -G "$CACHE/downloads/*7zip-$VERSION.tar.gz" | head -1)"
        else
            echo "==> Downloading 7-Zip $VERSION source"
            curl -L --fail --output "$TARBALL" \
                "https://github.com/ip7z/7zip/archive/refs/tags/$VERSION.tar.gz"
        fi
    fi
    echo "==> Extracting 7-Zip $VERSION"
    tar xzf "$TARBALL" -C "$ROOT/.build"
fi

cd "$SRC/CPP/7zip/Bundles/Alone2"
rm -rf _o
echo "==> Building 7zz"
make -j"$(sysctl -n hw.logicalcpu)" -f makefile.gcc USE_CLANG=1

cp _o/7zz "$ROOT/Vendor/7zz"
chmod +x "$ROOT/Vendor/7zz"
mkdir -p "$ROOT/Vendor/Licenses"
cp "$SRC/DOC/License.txt" "$ROOT/Vendor/Licenses/7-Zip-License.txt"
cp "$SRC/DOC/readme.txt" "$ROOT/Vendor/Licenses/7-Zip-Readme.txt"
xattr -c "$ROOT/Vendor/7zz" >/dev/null 2>&1 || true

echo "==> Built $("$ROOT/Vendor/7zz" | head -2 | tail -1)"
