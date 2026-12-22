#!/bin/bash
# Take README screenshots of the main screens, light and dark.
# Files go to build/screenshots. Accepts the settings of Scripts/demo.sh.
#
#   bash Scripts/screenshots.sh [ROUTE...]
set -euo pipefail
cd "$(dirname "$0")/.."

if [ $# -eq 0 ]; then
  set -- schedule menu/navigator messages/users profile menu/feed menu/tasks \
    menu/group menu/teachers menu/diary menu/semester-progress
fi

failed=""
for route in "$@"; do
  for appearance in light dark; do
    if APPEARANCE=$appearance bash Scripts/demo.sh "$route"; then
      export SKIP_BUILD=1
      unset FRESH
    elif [ -z "${SKIP_BUILD:-}" ]; then
      echo "The first screen failed, stopping." >&2
      exit 1
    else
      failed="$failed $route-$appearance"
    fi
  done
done
[ -z "$failed" ] || { echo "Failed:$failed" >&2; exit 1; }
echo "All screenshots are in build/screenshots."
