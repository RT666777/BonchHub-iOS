#!/bin/bash
# Build the demo, open a screen in the simulator and save a screenshot.
#
#   bash Scripts/demo.sh [ROUTE] [OUTPUT.png]
#
# Routes are listed in Documentation/Features.md. Settings:
#   DEVICE="iPhone 17 Pro"   simulator name; default is a booted or first iPhone
#   APPEARANCE=dark          light by default
#   WAIT=10                  seconds before the screenshot, 8 by default
#   SNOW=1                   keep winter snow
#   SKIP_BUILD=1             reuse the previous build
#   FRESH=1                  remove the demo app and its data from the simulator first
set -euo pipefail
cd "$(dirname "$0")/.."

route=${1:-schedule}
output=${2:-build/screenshots/${route//\//-}-${APPEARANCE:-light}.png}
bundle=org.bonchhub.community
derived=build/DerivedData
app=$derived/Build/Products/Debug-iphonesimulator/BonchHub.app

source Scripts/xcode_env.sh
command -v xcrun >/dev/null || { echo "Xcode is required. Without it run Scripts/check.sh." >&2; exit 1; }

device=$(xcrun simctl list devices available --json | DEVICE="${DEVICE:-}" python3 -c '
import json, os, sys
name = os.environ["DEVICE"]
found = [d for group in json.load(sys.stdin)["devices"].values() for d in group
         if (d["name"] == name if name else d["name"].startswith("iPhone"))]
found.sort(key=lambda d: d["state"] != "Booted")
print(found[0]["udid"] if found else "")')
[ -n "$device" ] || { echo "No matching iPhone simulator." >&2; exit 1; }

if [ -z "${SKIP_BUILD:-}" ]; then
  xcodebuild -quiet -project BonchHub.xcodeproj -scheme BonchHub \
    -destination "platform=iOS Simulator,id=$device" \
    -derivedDataPath "$derived" build
fi

xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl ui "$device" appearance "${APPEARANCE:-light}"
xcrun simctl status_bar "$device" override --time 9:41 --batteryState discharging \
  --batteryLevel 100 --wifiBars 3 --cellularBars 4
if [ -n "${FRESH:-}" ]; then xcrun simctl uninstall "$device" "$bundle"; fi
xcrun simctl install "$device" "$app"
if [ -n "${SNOW:-}" ]; then snow=YES; else snow=NO; fi
xcrun simctl spawn "$device" defaults write "$bundle" isSnowEnabled -bool "$snow"
SIMCTL_CHILD_BONCH_PREVIEW_ROUTE="$route" \
  xcrun simctl launch --terminate-running-process "$device" "$bundle" >/dev/null
sleep "${WAIT:-8}"
mkdir -p "$(dirname "$output")"
xcrun simctl io "$device" screenshot "$output"
xcrun simctl status_bar "$device" clear
echo "Saved $output"
