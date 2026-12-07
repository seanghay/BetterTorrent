#!/bin/bash
# Builds universal (arm64 + x86_64) static OpenSSL + libtorrent into Vendor/.
set -euo pipefail

LT_VERSION=2.1.3
OPENSSL_VERSION=3.5.10
MACOS_MIN=15.0
ARCHS=(arm64 x86_64)

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/Vendor/build"
OUT="$ROOT/Vendor"
JOBS=$(sysctl -n hw.ncpu)
export MACOSX_DEPLOYMENT_TARGET=$MACOS_MIN

mkdir -p "$WORK" "$OUT/lib" "$OUT/include"
cd "$WORK"

fetch() { [ -f "$2" ] && return; for i in 1 2 3 4 5 6; do curl -fL -C - --retry 5 --retry-all-errors -o "$2.part" "$1" && mv "$2.part" "$2" && return; sleep 2; done; return 1; }

# Boost (header-only for libtorrent)
BOOST_INC="${BOOST_INCLUDE:-$(brew --prefix boost)/include}"
if [ ! -d "$OUT/include/boost" ]; then
  echo "==> Copying Boost headers from $BOOST_INC"
  rsync -a "$BOOST_INC/boost" "$OUT/include/"
fi

# OpenSSL
fetch "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/openssl-$OPENSSL_VERSION.tar.gz" openssl.tar.gz
if [ ! -f "$OUT/lib/libcrypto.a" ]; then
  for arch in "${ARCHS[@]}"; do
    rm -rf "openssl-$arch" && mkdir "openssl-$arch"
    tar xzf openssl.tar.gz -C "openssl-$arch" --strip-components 1
    (cd "openssl-$arch" &&
      ./Configure "darwin64-$arch-cc" no-shared no-tests no-docs no-apps no-legacy \
        --prefix="$WORK/openssl-$arch-install" -mmacosx-version-min=$MACOS_MIN >/dev/null &&
      make -j"$JOBS" >/dev/null && make install_sw >/dev/null)
  done
  for lib in libssl libcrypto; do
    lipo -create "$WORK"/openssl-*-install/lib/$lib.a -output "$OUT/lib/$lib.a"
  done
  rsync -a "$WORK/openssl-arm64-install/include/openssl" "$OUT/include/"
  # opensslconf/configuration.h is arch-independent for these two targets except bn sizes; both are 64-bit LP64
fi

# libtorrent
fetch "https://github.com/arvidn/libtorrent/releases/download/v$LT_VERSION/libtorrent-rasterbar-$LT_VERSION.tar.gz" libtorrent.tar.gz
if [ ! -f "$OUT/lib/libtorrent-rasterbar.a" ]; then
  rm -rf libtorrent-src libtorrent-build && mkdir libtorrent-src
  tar xzf libtorrent.tar.gz -C libtorrent-src --strip-components 1
  for arch in "${ARCHS[@]}"; do
    lipo -thin "$arch" "$OUT/lib/libcrypto.a" -output "$WORK/libcrypto-$arch.a"
    lipo -thin "$arch" "$OUT/lib/libssl.a" -output "$WORK/libssl-$arch.a"
    cmake -S libtorrent-src -B "libtorrent-build-$arch" -G "Unix Makefiles" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_OSX_ARCHITECTURES="$arch" \
      -DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOS_MIN \
      -DCMAKE_CXX_STANDARD=17 \
      -DBUILD_SHARED_LIBS=OFF \
      -Dencryption=ON -Ddeprecated-functions=OFF -Dpython-bindings=OFF -Dbuild_tests=OFF -Dbuild_examples=OFF -Dbuild_tools=OFF \
      -DBoost_INCLUDE_DIR="$OUT/include" -DBoost_NO_SYSTEM_PATHS=ON -DBoost_NO_BOOST_CMAKE=ON \
      -DOPENSSL_ROOT_DIR="$WORK/openssl-$arch-install" -DOPENSSL_USE_STATIC_LIBS=ON \
      -DCMAKE_INSTALL_PREFIX="$WORK/libtorrent-$arch-install" >/dev/null
    cmake --build "libtorrent-build-$arch" -j"$JOBS"
    cmake --install "libtorrent-build-$arch" >/dev/null
  done
  for lib in "$WORK"/libtorrent-arm64-install/lib/*.a; do
    name=$(basename "$lib")
    lipo -create "$WORK"/libtorrent-*-install/lib/"$name" -output "$OUT/lib/$name"
  done
  rsync -a "$WORK/libtorrent-arm64-install/include/libtorrent" "$OUT/include/"
  grep -ho 'INTERFACE_COMPILE_DEFINITIONS "[^"]*"' "$WORK"/libtorrent-arm64-install/lib/cmake/LibtorrentRasterbar/*.cmake > "$OUT/defines.txt" || true
fi

echo "==> Done. Defines:"; cat "$OUT/defines.txt"
