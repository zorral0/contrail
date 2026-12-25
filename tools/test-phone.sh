#!/bin/zsh
# Builds the iPhone app and opens it in a running iPhone simulator with its own pretend logbook.
# Usage: tools/test-phone.sh [app arguments]   NO_BUILD=1 skips the build. FRESH=1 starts from the pretend flights again, EMPTY=1 from none. PHONE=<simulator id> picks one when several are running.
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}; P=${PHONE:-booted}
if [ -z "$NO_BUILD" ]; then
  xcodebuild -project iOS/Contrail.xcodeproj -scheme Contrail -destination 'generic/platform=iOS Simulator' -derivedDataPath .build-ios/app -configuration Debug ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build > build/phone-build.log 2>&1 || { grep -E "error:" build/phone-build.log | sort -u | head -30; exit 1; }
  xcrun simctl install "$P" .build-ios/app/Build/Products/Debug-iphonesimulator/Contrail.app || exit 1; sleep 2 # iOS may start it by itself right after installing
fi
# The logbook lives inside the simulator. An app reading this folder would make macOS ask you about it.
D="$(xcrun simctl get_app_container "$P" local.contrail.phone data)/Documents/test"; mkdir -p "$D"
[ -n "$FRESH" ] && rm -f "$D"/*.json; [ -f "$D/logbook.json" ] || [ -n "$EMPTY" ] || cp build/test-data/logbook.json build/test-data/friends.json "$D/" 2>/dev/null
SIMCTL_CHILD_CONTRAIL_DATA="$D" SIMCTL_CHILD_CONTRAIL_FREE=real SIMCTL_CHILD_CONTRAIL_API=http://127.0.0.1:9/ xcrun simctl launch --terminate-running-process "$P" local.contrail.phone --no-key "$@"
