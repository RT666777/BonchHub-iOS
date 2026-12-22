#!/bin/bash
# Build the app with your own signing and install it on a connected iPhone.
#
#   bash Scripts/device.sh BUNDLE_ID [TEAM_ID]
#   bash Scripts/device.sh com.example.bonchhub
#
# BUNDLE_ID is any unique identifier of yours. Keep it the same next time, or a
# second copy of the app appears. TEAM_ID is needed only with several teams.
#
# Signing is written to a copy in build/device, the repository is not changed.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
[ $# -ge 1 ] || { sed -n '2,12p' "$0"; exit 1; }
[ "$(uname)" = Darwin ] || { echo "A Mac with Xcode is required." >&2; exit 1; }
source Scripts/xcode_env.sh
bash Scripts/setup.sh --check

bundle=$1
python3 Scripts/prepare_device.py build/device "$@"

list=$(mktemp)
trap 'rm -f "$list"' EXIT
xcrun devicectl list devices --json-output "$list" >/dev/null
device=$(LIST=$list python3 -c '
import json, os
devices = json.load(open(os.environ["LIST"]))["result"]["devices"]
phones = [d for d in devices
          if d.get("hardwareProperties", {}).get("deviceType") == "iPhone"
          and d.get("connectionProperties", {}).get("pairingState") == "paired"
          and d.get("connectionProperties", {}).get("tunnelState") != "unavailable"]
print(phones[0]["hardwareProperties"]["udid"] if len(phones) == 1 else "")')
device=${DEVICE_ID:-$device}
if [ -z "$device" ]; then
  echo "TODO  Connect exactly one unlocked iPhone, tap Trust and turn on Developer Mode" >&2
  echo "      (Settings, Privacy & Security). With several phones set DEVICE_ID to the UDID." >&2
  exit 1
fi

xcodebuild -quiet -project build/device/BonchHub.xcodeproj -scheme BonchHub \
  -destination "platform=iOS,id=$device" \
  -derivedDataPath "$root/build/DeviceDerivedData" -allowProvisioningUpdates build
xcrun devicectl device install app --device "$device" \
  "$root/build/DeviceDerivedData/Build/Products/Debug-iphoneos/BonchHub.app"
echo "Installed $bundle. If iOS refuses to open it, trust the developer in Settings, General, VPN & Device Management."
