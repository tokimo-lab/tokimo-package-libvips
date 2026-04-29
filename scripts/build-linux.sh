#!/usr/bin/env bash
# Build libvips on manylinux_2_28 (Rocky Linux 8 base) for x86_64 Linux.
# Output: install-linux.tar.zst with self-contained lib/ include/ bin/ META.txt
set -euo pipefail

VERSION=$(cat VERSION)
COMMIT=${GITHUB_SHA:-local}
BUILT_AT=$(date -u +%FT%TZ)
WORK=$(pwd)
PREFIX="$WORK/install"

echo "::group::install build deps"
# Mandatory deps (build will fail without these)
dnf install -y --allowerasing \
  zstd tar xz curl which file patchelf \
  meson ninja-build pkgconf-pkg-config \
  glib2-devel expat-devel \
  libjpeg-turbo-devel libpng-devel libwebp-devel libtiff-devel \
  fftw-devel lcms2-devel orc-devel
# Optional image-format deps — install one-by-one so missing packages
# don't kill the whole `dnf install` invocation. libvips auto-detects
# at meson-configure time.
for pkg in libheif-devel librsvg2-devel libexif-devel cgif-devel \
           giflib-devel libimagequant-devel poppler-glib-devel \
           libspng-devel libarchive-devel matio-devel openslide-devel; do
  dnf install -y "$pkg" >/dev/null 2>&1 \
    && echo "  + $pkg" \
    || echo "  - $pkg (not available, skipping)"
done
echo "::endgroup::"

echo "::group::download libvips ${VERSION}"
curl -fL "https://github.com/libvips/libvips/releases/download/v${VERSION}/vips-${VERSION}.tar.xz" -o vips.tar.xz
tar -xf vips.tar.xz
cd "vips-${VERSION}"
echo "::endgroup::"

echo "::group::meson configure + build"
meson setup build \
  --prefix="$PREFIX" \
  --libdir=lib \
  --buildtype=release \
  -Dintrospection=disabled \
  -Dexamples=false \
  -Ddeprecated=false \
  -Dmodules=disabled
ninja -C build -j"$(nproc)"
ninja -C build install
cd "$WORK"
echo "::endgroup::"

echo "::group::bundle dependencies + rpath"
mkdir -p "$PREFIX/lib" "$PREFIX/bin"

# Recursively copy dynamic deps for every .so we shipped + every binary in bin/
collect_deps() {
  local target="$1"
  ldd "$target" 2>/dev/null | awk '/=>/ {print $3}' | while read -r so; do
    [ -z "$so" ] && continue
    [ ! -f "$so" ] && continue
    case "$so" in
      /lib/ld-linux*|/lib64/ld-linux*) continue ;;
      /lib/libc.so.*|/lib64/libc.so.*|/lib/libm.so.*|/lib64/libm.so.*) continue ;;
      /lib/libdl.so.*|/lib64/libdl.so.*|/lib/libpthread.so.*|/lib64/libpthread.so.*) continue ;;
      /lib/librt.so.*|/lib64/librt.so.*|/lib/libresolv.so.*|/lib64/libresolv.so.*) continue ;;
    esac
    # Never bundle the C++/GCC runtime: they are glibc-tier baseline libs
    # that must come from the user's system. Bundling an older libstdc++
    # (e.g. from manylinux_2_28) breaks downstream consumers built against
    # newer GLIBCXX/CXXABI symbols.
    case "$(basename "$so")" in
      libstdc++.so.*|libgcc_s.so.*) continue ;;
    esac
    name=$(basename "$so")
    if [ ! -f "$PREFIX/lib/$name" ]; then
      cp -L "$so" "$PREFIX/lib/$name"
      chmod u+w "$PREFIX/lib/$name"
    fi
  done
}

# Two passes to catch transitive deps
for _ in 1 2 3; do
  for f in "$PREFIX"/lib/*.so* "$PREFIX"/bin/*; do
    [ -f "$f" ] || continue
    [ -L "$f" ] && continue
    file "$f" | grep -qE 'ELF.*(shared object|executable)' || continue
    collect_deps "$f"
  done
done

# Set RPATH to $ORIGIN (lib/) and ../lib (bin/) so artifacts are relocatable
for f in "$PREFIX"/lib/*.so*; do
  [ -f "$f" ] || continue
  [ -L "$f" ] && continue
  patchelf --set-rpath '$ORIGIN' "$f" || true
done
for f in "$PREFIX"/bin/*; do
  [ -f "$f" ] || continue
  file "$f" | grep -q 'ELF.*executable' || continue
  patchelf --set-rpath '$ORIGIN/../lib' "$f" || true
done

# Strip for size
find "$PREFIX/lib" "$PREFIX/bin" -type f \( -name '*.so*' -o -executable \) \
  -exec strip --strip-unneeded {} \; 2>/dev/null || true
echo "::endgroup::"

echo "::group::write META + pack"
cat > "$PREFIX/META.txt" <<EOF
package=tokimo-package-libvips
libvips_version=${VERSION}
platform=linux-x86_64
host=manylinux_2_28_x86_64
commit=${COMMIT}
built_at=${BUILT_AT}
EOF

ls -la "$PREFIX"
ls "$PREFIX/lib" | head -30

tar -cf - -C "$PREFIX" . | zstd -19 -T0 -o install-linux.tar.zst
ls -la install-linux.tar.zst
echo "::endgroup::"
