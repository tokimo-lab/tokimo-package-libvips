#!/usr/bin/env bash
# Repackage upstream libvips/build-win64-mxe Windows artifact into our
# standard layout. Output: install-windows.tar.zst
set -euo pipefail

VERSION=$(cat VERSION)
COMMIT=${GITHUB_SHA:-local}
BUILT_AT=$(date -u +%FT%TZ)
WORK=$(pwd)
PREFIX="$WORK/install"

echo "::group::download libvips windows artifact"
URL="https://github.com/libvips/build-win64-mxe/releases/download/v${VERSION}/vips-dev-w64-web-${VERSION}.zip"
echo "URL: $URL"
if ! curl -fL "$URL" -o vips.zip; then
  echo "vips-dev-w64-web not found, trying x64-web naming…"
  URL="https://github.com/libvips/build-win64-mxe/releases/download/v${VERSION}/vips-dev-x64-web-${VERSION}.zip"
  curl -fL "$URL" -o vips.zip
fi
unzip -q vips.zip
echo "::endgroup::"

echo "::group::repackage"
ROOT=$(ls -d vips-dev-* 2>/dev/null | head -1)
if [ -z "$ROOT" ]; then
  echo "Could not find vips-dev-* directory after unzip"
  ls -la
  exit 1
fi
echo "upstream root: $ROOT"
ls "$ROOT"

mkdir -p "$PREFIX"
# Standard subdirs: lib include bin (and share if present)
for sub in lib include bin share; do
  if [ -d "$ROOT/$sub" ]; then
    cp -r "$ROOT/$sub" "$PREFIX/"
  fi
done

cat > "$PREFIX/META.txt" <<EOF
package=tokimo-package-libvips
libvips_version=${VERSION}
platform=windows-x86_64
host=ubuntu-latest (repackaged from libvips/build-win64-mxe)
upstream_url=${URL}
commit=${COMMIT}
built_at=${BUILT_AT}
EOF

ls -la "$PREFIX"
ls "$PREFIX/bin" 2>/dev/null | head -20 || true
ls "$PREFIX/lib" 2>/dev/null | head -20 || true
echo "::endgroup::"

echo "::group::pack"
tar --zstd -cf install-windows.tar.zst -C "$PREFIX" .
ls -la install-windows.tar.zst
echo "::endgroup::"
