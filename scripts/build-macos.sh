#!/usr/bin/env bash
# Build libvips on macos-14 (Apple Silicon) and bundle Homebrew dylibs.
# Output: install-macos-arm64.tar.zst with self-contained lib/ include/ bin/ META.txt
set -euo pipefail

VERSION=$(cat VERSION)
COMMIT=${GITHUB_SHA:-local}
BUILT_AT=$(date -u +%FT%TZ)
WORK=$(pwd)
PREFIX="$WORK/install"

BREW_PREFIX=$(brew --prefix)
echo "brew prefix: $BREW_PREFIX"

echo "::group::download libvips ${VERSION}"
curl -fL "https://github.com/libvips/libvips/releases/download/v${VERSION}/vips-${VERSION}.tar.xz" -o vips.tar.xz
tar -xf vips.tar.xz
cd "vips-${VERSION}"
echo "::endgroup::"

echo "::group::meson configure + build"
export PKG_CONFIG_PATH="$BREW_PREFIX/lib/pkgconfig:$BREW_PREFIX/share/pkgconfig:${PKG_CONFIG_PATH:-}"
# Ensure brew package pkgconfig dirs are visible
for pkg in glib expat libjpeg-turbo libpng webp libtiff libheif librsvg fftw cgif little-cms2 highway; do
  PC_DIR="$BREW_PREFIX/opt/$pkg/lib/pkgconfig"
  [ -d "$PC_DIR" ] && PKG_CONFIG_PATH="$PC_DIR:$PKG_CONFIG_PATH" || true
done
export PKG_CONFIG_PATH

meson setup build \
  --prefix="$PREFIX" \
  --libdir=lib \
  --buildtype=release \
  -Dintrospection=disabled \
  -Dexamples=false \
  -Ddeprecated=false \
  -Dmodules=disabled \
  -Ddoxygen=false \
  -Dgtk_doc=false
ninja -C build -j"$(sysctl -n hw.ncpu)"
ninja -C build install
cd "$WORK"
echo "::endgroup::"

echo "::group::bundle dylibs + fix install_names"
# Iteratively copy any /opt/homebrew/* or /usr/local/* dep referenced by anything in lib/ or bin/
copy_brew_deps() {
  local changed=0
  for f in "$PREFIX"/lib/*.dylib "$PREFIX"/bin/*; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    file "$f" 2>/dev/null | grep -qE 'Mach-O|dynamically linked' || continue
    while read -r dep; do
      case "$dep" in
        /opt/homebrew/*|/usr/local/*)
          name=$(basename "$dep")
          if [ ! -f "$PREFIX/lib/$name" ]; then
            cp -L "$dep" "$PREFIX/lib/$name"
            chmod u+w "$PREFIX/lib/$name"
            changed=1
          fi
          ;;
      esac
    done < <(otool -L "$f" 2>/dev/null | awk 'NR>1 {print $1}')
  done
  return $changed
}
# Loop a few times to chase transitive deps
for _ in 1 2 3 4 5; do
  copy_brew_deps || true
done

# Now rewrite all install names to @rpath/<name>
fix_one() {
  local f="$1"
  chmod u+w "$f"
  # set own id
  local own="@rpath/$(basename "$f")"
  install_name_tool -id "$own" "$f" 2>/dev/null || true
  # rewrite each /opt/homebrew or /usr/local dep
  otool -L "$f" 2>/dev/null | awk 'NR>1 {print $1}' | while read -r dep; do
    case "$dep" in
      /opt/homebrew/*|/usr/local/*)
        new="@rpath/$(basename "$dep")"
        install_name_tool -change "$dep" "$new" "$f" 2>/dev/null || true
        ;;
    esac
  done
}

for f in "$PREFIX"/lib/*.dylib; do
  [ -f "$f" ] || continue
  [ -L "$f" ] && continue
  fix_one "$f"
  install_name_tool -add_rpath '@loader_path' "$f" 2>/dev/null || true
done

for f in "$PREFIX"/bin/*; do
  [ -f "$f" ] || continue
  file "$f" 2>/dev/null | grep -q 'Mach-O' || continue
  fix_one "$f"
  install_name_tool -add_rpath '@executable_path/../lib' "$f" 2>/dev/null || true
done

# Remove signatures broken by install_name_tool, then ad-hoc re-sign
find "$PREFIX/lib" "$PREFIX/bin" -type f \( -name '*.dylib' -o -perm +111 \) -print0 \
  | xargs -0 -I{} sh -c 'codesign --remove-signature "{}" 2>/dev/null; codesign -s - --force "{}" 2>/dev/null' || true
echo "::endgroup::"

echo "::group::write META + pack"
cat > "$PREFIX/META.txt" <<EOF
package=tokimo-package-libvips
libvips_version=${VERSION}
platform=macos-arm64
host=macos-14
brew_prefix=${BREW_PREFIX}
commit=${COMMIT}
built_at=${BUILT_AT}
EOF

ls -la "$PREFIX"
ls "$PREFIX/lib" | head -40

tar --zstd -cf install-macos-arm64.tar.zst -C "$PREFIX" .
ls -la install-macos-arm64.tar.zst
echo "::endgroup::"
