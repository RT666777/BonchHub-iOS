#!/bin/bash
# Fast checks that need no Xcode. Run before every commit.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Tests/check_release.py
python3 Scripts/check_sources.py
for script in Scripts/*.sh Tests/*.sh; do bash -n "$script"; done
echo "All fast checks passed. The app itself was not built."
