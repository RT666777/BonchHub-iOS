#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
derived=$(mktemp -d)
trap 'rm -rf "$derived"' EXIT
swiftc BonchHub/Models/AuthModels.swift BonchHub/Network/LKSignIn.swift \
  Tests/LKSignInChecks.swift -o "$derived/check-login"
"$derived/check-login"
xcodebuild -project BonchHub.xcodeproj -scheme BonchHub \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO ARCHS=arm64 build
app="$derived/Build/Products/Debug-iphonesimulator/BonchHub.app"
test "$(plutil -extract ServiceURL raw "$app/Info.plist")" = https://demo.invalid
test -x "$app/BonchHub"
test -d "$app/PlugIns/widgetspbgutExtension.appex"
find "$app/Watch" -name '*.appex' | grep -q .
