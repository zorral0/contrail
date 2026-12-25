#!/bin/zsh
# Builds Contrail for a real iPhone and installs it over the cable. The phone keeps its flights.
# First: sign in to Xcode (Settings, Apple Accounts), turn on Developer Mode on the phone, plug it in and unlock it.
# With a free Apple account the app stops opening after 7 days. Run this again to renew it.
# Usage: tools/install-phone.sh   TEAM=<team id> picks a team. PHONE=<id> picks a phone when several are plugged in.
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
[ -d build/Contrail.app ] || { echo "Build the Mac app first, with ./run.sh --build-only. The pictures come from it."; exit 1; }
PHONE=${PHONE:-$(xcrun devicectl list devices 2>/dev/null | grep -v simulated | grep 'iPhone' | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}' | head -1)}
[ -n "$PHONE" ] || { echo "No iPhone found. Plug it in and unlock it."; exit 1; }
TEAM=${TEAM:-$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null | grep -oE 'teamID = "?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' | head -1)}
[ -n "$TEAM" ] || { echo "Xcode isn't signed in yet. Open Xcode, Settings, Apple Accounts."; exit 1; }
xcodebuild -project iOS/Contrail.xcodeproj -scheme Contrail -configuration Release -destination "id=$PHONE" -derivedDataPath .build-ios/phone \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$TEAM" build > build/phone-device.log 2>&1 \
  || { grep -E "error:" build/phone-device.log | sort -u | head -20; exit 1; }
xcrun devicectl device install app --device "$PHONE" .build-ios/phone/Build/Products/Release-iphoneos/Contrail.app 2>&1 | grep -E "bundleID|rror"
