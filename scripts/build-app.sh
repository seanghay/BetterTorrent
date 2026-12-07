#!/bin/bash
# Builds a universal Release BetterTorrent.app into build/Release.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
[ -f Vendor/lib/libtorrent-rasterbar.a ] || ./scripts/build-libtorrent.sh
xcodegen generate >/dev/null
SIGN=()
if ! security find-identity -v -p codesigning | grep -q "Developer ID Application.*772GFF3DHB"; then
  echo "==> No Developer ID certificate found, building an unsigned local copy"
  SIGN=(CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO)
fi
xcodebuild -project BetterTorrent.xcodeproj -scheme BetterTorrent -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData ${SIGN[@]+"${SIGN[@]}"} build | grep -E "error:|BUILD" || true
rm -rf build/Release && mkdir -p build/Release
cp -R build/DerivedData/Build/Products/Release/BetterTorrent.app build/Release/
echo "==> build/Release/BetterTorrent.app"
