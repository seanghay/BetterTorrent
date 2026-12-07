#!/bin/bash
# Usage: scripts/release.sh 1.1
# Builds, signs, notarizes (keychain profile NOTARY_PROFILE, default "BetterTorrent"), makes a DMG and zip, adds the update to appcast.xml
# and creates a GitHub release (if gh is installed).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="${1:?usage: scripts/release.sh <version>}"
REPO="seanghay/BetterTorrent"
NOTARY_PROFILE="${NOTARY_PROFILE:-BetterTorrent}"

BUILD=$(( $(sed -n 's/.*CURRENT_PROJECT_VERSION: "\([0-9]*\)".*/\1/p' project.yml) + 1 ))
sed -i '' "s/MARKETING_VERSION: \".*\"/MARKETING_VERSION: \"$VERSION\"/; s/CURRENT_PROJECT_VERSION: \".*\"/CURRENT_PROJECT_VERSION: \"$BUILD\"/" project.yml

./scripts/build-app.sh
APP=build/Release/BetterTorrent.app
ZIP="dist/BetterTorrent-$VERSION.zip"
mkdir -p dist
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

if [ -n "${APPLE_ID:-}" ]; then
  xcrun notarytool submit "$ZIP" --apple-id "$APPLE_ID" --password "$APPLE_APP_PASSWORD" --team-id 772GFF3DHB --wait
else
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
fi
xcrun stapler staple "$APP"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

DMG="dist/BetterTorrent-$VERSION.dmg"
rm -f "$DMG" dist/BetterTorrent*.dmg
npx --yes create-dmg "$APP" dist --overwrite --no-version-in-filename --identity "Developer ID Application: SEANGHAY YATH (772GFF3DHB)"
mv dist/BetterTorrent.dmg "$DMG"
if [ -n "${APPLE_ID:-}" ]; then
  xcrun notarytool submit "$DMG" --apple-id "$APPLE_ID" --password "$APPLE_APP_PASSWORD" --team-id 772GFF3DHB --wait
else
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
fi
xcrun stapler staple "$DMG"

SIGN=build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update
if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
  ATTRS=$(printf '%s' "$SPARKLE_PRIVATE_KEY" | "$SIGN" --ed-key-file - "$ZIP")
else
  ATTRS=$("$SIGN" "$ZIP")
fi
URL="https://github.com/$REPO/releases/download/v$VERSION/BetterTorrent-$VERSION.zip"

python3 - "$VERSION" "$BUILD" "$URL" "$ATTRS" <<'PY'
import sys, os, email.utils
version, build, url, attrs = sys.argv[1:]
item = f"""    <item>
      <title>Version {version}</title>
      <pubDate>{email.utils.formatdate(localtime=True)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <enclosure url="{url}" type="application/octet-stream" {attrs}/>
    </item>
"""
path = "appcast.xml"
if not os.path.exists(path):
    open(path, "w").write("""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>BetterTorrent</title>
  </channel>
</rss>
""")
s = open(path).read()
marker = "    <title>BetterTorrent</title>\n"
s = s.replace(marker, marker + item, 1)
open(path, "w").write(s)
PY

if command -v gh >/dev/null; then
  gh release create "v$VERSION" "$DMG" "$ZIP" --repo "$REPO" --title "BetterTorrent $VERSION" --generate-notes
else
  echo "Upload $DMG and $ZIP to a GitHub release tagged v$VERSION"
fi
echo "==> Commit and push project.yml and appcast.xml to publish the update."
