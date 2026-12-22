#!/bin/zsh
# Статическая библиотека rlottie для проверок, которые собираются swiftc без
# Xcode (Tools/AwardsChecks, Tools/AwardsRenderChecks, Tools/AwardPreviews
# использует SwiftPM и этот скрипт не зовёт).
#
#   ./Packages/RLottie/build-static.sh <тройка> <sdk> <папка>
#   ./Packages/RLottie/build-static.sh arm64-apple-ios26.0-macabi macosx Tools/AwardsRenderChecks/.build
#
# Кладёт <папка>/librlottie-<тройка>.a — путь к ней передаётся swiftc как
# обычный входной файл, вместе с -lc++. Пересобирает, только если исходники
# новее библиотеки. Модуль для Swift: -I Packages/RLottie/Sources/RLottie/include.

set -e

PACKAGE_DIR="${0:a:h}"
TARGET_DIR="$PACKAGE_DIR/Sources/RLottie"
TRIPLE="$1"
SDK="$(xcrun --sdk "$2" --show-sdk-path)"
OUT_DIR="${3:a}"
LIB="$OUT_DIR/librlottie-$TRIPLE.a"
OBJ_DIR="$OUT_DIR/rlottie-$TRIPLE"

mkdir -p "$OUT_DIR"

if [[ -f "$LIB" && -z "$(find "$TARGET_DIR" "$0" -newer "$LIB" -type f | head -1)" ]]; then
  exit 0
fi

rm -rf "$OBJ_DIR"
mkdir -p "$OBJ_DIR"

# Те же настройки, что в Package.swift.
FLAGS=(
  -target "$TRIPLE" -isysroot "$SDK" -std=c++17 -O2 -DNDEBUG -w
  -I "$TARGET_DIR/include" -I "$TARGET_DIR/config" -I "$TARGET_DIR/inc"
  -I "$TARGET_DIR/src/lottie" -I "$TARGET_DIR/src/lottie/zip"
  -I "$TARGET_DIR/src/vector" -I "$TARGET_DIR/src/vector/freetype"
  -I "$TARGET_DIR/src/vector/stb"
)
if [[ "$TRIPLE" == *macabi* ]]; then
  FLAGS+=(-isystem "$SDK/System/iOSSupport/usr/include")
fi

find "$TARGET_DIR/src" -name '*.cpp' | while read -r source; do
  print -r -- "$source"
done | xargs -P "$(sysctl -n hw.ncpu)" -I{} zsh -c '
  object="$1/$(echo "$2" | shasum | cut -c1-16).o"
  xcrun clang++ "${@:3}" -c "$2" -o "$object"
' _ "$OBJ_DIR" {} "${FLAGS[@]}"

rm -f "$LIB"
xcrun ar rcs "$LIB" "$OBJ_DIR"/*.o
