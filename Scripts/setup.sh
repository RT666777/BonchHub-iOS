#!/bin/bash
# From a fresh clone to a running app: check this Mac, build the demo, open it.
#
#   bash Scripts/setup.sh                      check, build and run
#   bash Scripts/setup.sh --check              only check this Mac
#   bash Scripts/setup.sh --install-platforms  also download missing iOS and
#                                              watchOS platforms (several GB)
#
# Never uses sudo. Whatever needs the owner of the Mac is printed as a TODO.
# Exit codes: 0 done, 1 something is missing or failed, 2 this is not a Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

check_only=""
install=""
for argument in "$@"; do
  case $argument in
    --check) check_only=1 ;;
    --install-platforms) install=1 ;;
    *) echo "Unknown option: $argument" >&2; exit 1 ;;
  esac
done

if [ "$(uname)" != Darwin ]; then
  bash Scripts/check.sh
  echo "This is not a Mac, so the app cannot be built or run here. Only the fast checks were run."
  exit 2
fi

minimum=26.6
missing=0
ok() { echo "OK    $1"; }
todo() { echo "TODO  $1"; missing=1; }
finish() { echo "Fix the TODO items and run this script again."; exit 1; }

source Scripts/xcode_env.sh
if ! version=$(xcodebuild -version 2>/dev/null | awk 'NR == 1 { print $2 }') || [ -z "$version" ]; then
  if xcodebuild -license check >/dev/null 2>&1 || ! ls -d /Applications/Xcode*.app >/dev/null 2>&1; then
    todo "Install Xcode $minimum or newer from the App Store, then open it once."
  else
    todo "Accept the Xcode licence. The owner runs: sudo xcodebuild -license accept"
  fi
  finish
fi
if [ "$(printf '%s\n%s\n' "$minimum" "$version" | sort -t. -k1,1n -k2,2n | head -1)" = "$minimum" ]; then
  ok "Xcode $version"
else
  todo "Xcode $version is too old. Install $minimum or newer from the App Store."
fi
if ! xcodebuild -license check >/dev/null 2>&1; then
  todo "Accept the Xcode licence. The owner runs: sudo xcodebuild -license accept"
fi
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  todo "Finish the Xcode installation. The owner opens Xcode once or runs: sudo xcodebuild -runFirstLaunch"
fi
[ $missing = 0 ] || finish

has_platform() {
  xcrun simctl list runtimes --json | PLATFORM=$1 python3 -c '
import json, os, sys
name = os.environ["PLATFORM"]
runtimes = json.load(sys.stdin)["runtimes"]
sys.exit(not any(r.get("isAvailable") and r["name"].startswith(name + " ") for r in runtimes))'
}
for platform in iOS watchOS; do
  if ! has_platform $platform && [ -n "$install" ]; then
    echo "Downloading the $platform platform. This can take a while."
    xcodebuild -downloadPlatform $platform
  fi
  if has_platform $platform; then
    ok "$platform platform"
  else
    todo "The $platform platform is missing (several GB). Run: bash Scripts/setup.sh --install-platforms"
  fi
done
[ $missing = 0 ] || finish

if xcrun simctl list devices available | grep -q '^ *iPhone'; then
  ok "iPhone simulator"
elif [ -n "$check_only" ]; then
  echo "NOTE  There is no iPhone simulator. The full run creates one."
else
  created=$(xcrun simctl list runtimes --json | python3 -c '
import json, sys
found = [(d["identifier"], r["identifier"]) for r in json.load(sys.stdin)["runtimes"]
         if r.get("isAvailable") and r["name"].startswith("iOS ")
         for d in r.get("supportedDeviceTypes", []) if d["name"].startswith("iPhone")]
print(*(found[-1] if found else ("", "")))')
  model=${created%% *}
  runtime=${created##* }
  [ -n "$model" ] || { todo "Create an iPhone simulator in Xcode: Window, Devices and Simulators."; finish; }
  xcrun simctl create "iPhone Bonch Hub" "$model" "$runtime" >/dev/null
  ok "iPhone simulator created"
fi

if [ -n "$check_only" ]; then
  echo "This Mac is ready."
  exit 0
fi

echo "Building. The first build takes several minutes."
bash Scripts/demo.sh schedule
open -a Simulator
echo "The app is running in the simulator with demo data."
