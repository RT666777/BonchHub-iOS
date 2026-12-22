# Sourced by the other scripts. Finds Xcode when xcode-select points at the
# Command Line Tools, so that nobody has to run sudo xcode-select.
if [ "$(uname)" = Darwin ] && ! xcodebuild -version >/dev/null 2>&1; then
  for candidate in /Applications/Xcode.app /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app; do
    [ -x "$candidate/Contents/Developer/usr/bin/xcodebuild" ] || continue
    export DEVELOPER_DIR="$candidate/Contents/Developer"
    break
  done
fi
