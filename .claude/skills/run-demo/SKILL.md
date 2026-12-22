---
name: run-demo
description: Build Bonch Hub, open a screen in the iPhone simulator and look at a screenshot. Use to see a change working or to check a layout.
---

1. Find the route of the screen in `Documentation/Features.md`.
2. Run `bash Scripts/demo.sh ROUTE`. Add `APPEARANCE=dark` for the dark version and `SKIP_BUILD=1` if the code has not changed.
3. Open the saved PNG and look at it. If the screen has not finished loading, raise `WAIT`.
4. Report what you saw, not only that the command succeeded.

Without a Mac with Xcode this cannot run. Use `bash Scripts/check.sh` and say that the screen was not seen.
