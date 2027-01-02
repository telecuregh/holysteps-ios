#!/usr/bin/env bash
# Run on a Mac with the appropriate Apple Developer team selected in Xcode.
set -euo pipefail
cd "$(dirname "$0")"
: "${APPLE_TEAM_ID:?Set APPLE_TEAM_ID to the Apple Developer team ID}"
: "${IOS_BUNDLE_ID:?Set IOS_BUNDLE_ID to the registered App Store Connect bundle ID}"
: "${IOS_BUILD_NUMBER:?Set IOS_BUILD_NUMBER to an unused build number}"
[[ "$IOS_BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]]
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
[[ "${sdk%%.*}" -ge 26 ]]
mkdir -p build
out="$PWD/build/Vigil-$IOS_BUILD_NUMBER.xcarchive"
[[ ! -e "$out" ]] || { echo "An archive for this build already exists."; exit 1; }
xcrun --sdk macosx swiftc Vigil/Inspection.swift Vigil/Checks.swift Tests/main.swift -o build/rules
build/rules
xcodebuild -project Vigil.xcodeproj -scheme Vigil -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$out" \
    DEVELOPMENT_TEAM="$APPLE_TEAM_ID" SHIELDLARK_BUNDLE_ID="$IOS_BUNDLE_ID" \
    CURRENT_PROJECT_VERSION="$IOS_BUILD_NUMBER" archive
app="$out/Products/Applications/Vigil.app"
codesign --verify --strict "$app"
test -s "$app/PrivacyInfo.xcprivacy"
python3 Tests/preflight.py --bundle "$app"
plutil -lint "$app/PrivacyInfo.xcprivacy"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" = "$IOS_BUNDLE_ID"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Info.plist")" = "$IOS_BUILD_NUMBER"
echo "Open the archive in Xcode Organizer to validate and distribute through App Store Connect."
