#!/bin/bash
# Builds the downloadable Mac archive: dist/WageDrip-<version>.zip
#
# The archive is signed ad hoc, so it carries no team ID, provisioning profile
# or personal signing identity. It is not notarized, so macOS asks the user to
# confirm the first launch; the README explains how.
#
# Xcode refuses to sign a target that uses an App Group without a provisioning
# profile, so the app is built unsigned and then signed here: the widget
# extension first, then the app around it.
#
# The version comes from MARKETING_VERSION in project.yml.
#
# Usage: scripts/release-mac.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)"
[ -n "$VERSION" ] || { echo "MARKETING_VERSION not found in project.yml" >&2; exit 1; }

# The project file is not checked in. An existing one is left alone, because it
# holds the owner's team setting; signing is off for this build, so a project
# generated here needs no team.
if [ ! -d WageDrip.xcodeproj ]; then
  DEVELOPMENT_TEAM="" xcodegen generate
fi

rm -rf dist
xcodebuild -project WageDrip.xcodeproj -scheme WageDrip -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath dist/build \
  CODE_SIGNING_ALLOWED=NO build | grep -E 'error|warning: unable|BUILD' || true

BUILT="dist/build/Build/Products/Release/WageDrip.app"
[ -d "$BUILT" ] || { echo "Build failed: $BUILT is missing" >&2; exit 1; }
APP="dist/WageDrip.app"
ditto "$BUILT" "$APP"

codesign --force --sign - --options runtime \
  --entitlements WageDripWidgets/WageDripWidgets-macOS.entitlements \
  "$APP/Contents/PlugIns/WageDripWidgets.appex"
codesign --force --sign - --options runtime \
  --entitlements WageDrip/WageDrip-macOS.entitlements "$APP"
codesign --verify --deep --strict "$APP"

BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
[ "$BUILT_VERSION" = "$VERSION" ] || {
  echo "The app says $BUILT_VERSION but project.yml says $VERSION; regenerate the project" >&2; exit 1; }

ZIP="dist/WageDrip-$VERSION.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
(cd dist && shasum -a 256 "WageDrip-$VERSION.zip" | tee "WageDrip-$VERSION.zip.sha256")
echo "Built $ZIP"
