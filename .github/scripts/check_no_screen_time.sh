#!/bin/bash
# Stops a Release build that still carries Apple's Screen Time APIs (App Review rejects them without the Family
# Controls distribution entitlement). Usage: check_no_screen_time.sh path/to/HolySteps.app
# Fails when the app, an extension or an embedded framework links FamilyControls, ManagedSettings or DeviceActivity,
# or when the signed app or the generated HolySteps.entitlements has a family-controls or networkextension entitlement.
set -u
APP="${1:?usage: check_no_screen_time.sh path/to/HolySteps.app}"
if [ ! -d "$APP" ]; then echo "::error::No app at $APP"; exit 1; fi
bad=0

check_binary() {
  [ -f "$1" ] || return 0
  hits=$(otool -L "$1" 2>/dev/null | grep -E "FamilyControls|ManagedSettings|DeviceActivity" || true)
  if [ -n "$hits" ]; then
    echo "::error::Screen Time frameworks linked in a Release build: $1"
    echo "$hits"
    bad=1
  fi
}

main="$APP/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist" 2>/dev/null || echo HolySteps)"
if [ ! -f "$main" ]; then echo "::error::No app binary at $main"; exit 1; fi
check_binary "$main"
for ext in "$APP"/PlugIns/*.appex; do
  [ -d "$ext" ] || continue
  check_binary "$ext/$(basename "$ext" .appex)"
  point=$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "$ext/Info.plist" 2>/dev/null || true)
  case "$point" in
    *deviceactivity*|*ManagedSettings*|*managedsettings*|*FamilyControls*|*familycontrols*)
      echo "::error::Screen Time extension in a Release build: $ext ($point)"; bad=1 ;;
  esac
done
for fw in "$APP"/Frameworks/*.framework; do
  [ -d "$fw" ] || continue
  check_binary "$fw/$(basename "$fw" .framework)"
done

# The signed app's entitlements (nothing is printed for an unsigned build).
ents=$(codesign -d --entitlements - "$APP" 2>/dev/null | grep -aE "family-controls|networkextension" || true)
if [ -n "$ents" ]; then
  echo "::error::A Release build is signed with a Screen Time or NetworkExtension entitlement"
  echo "$ents"
  bad=1
fi
# The entitlements file XcodeGen writes for the app target (what Release signs with).
if [ -f HolySteps.entitlements ] && grep -qE "family-controls|networkextension" HolySteps.entitlements; then
  echo "::error::HolySteps.entitlements has a Screen Time or NetworkExtension entitlement"
  bad=1
fi
if grep -aqE "NSFamilyControlsUsageDescription|HSScreenTimeEnabled" "$APP/Info.plist" 2>/dev/null; then
  echo "::error::The app's Info.plist still has a Screen Time key"
  bad=1
fi

if [ "$bad" -ne 0 ]; then exit 1; fi
echo "No Screen Time frameworks or entitlements in $APP"
