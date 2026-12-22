---
name: setup
description: Get Bonch Hub running from a fresh clone. Use when the user wants to run, launch or try the project, or when a build fails because of the Mac.
---

1. Run `bash Scripts/setup.sh`. Allow at least 20 minutes for the first build, or run it in the background.
2. Pass each `TODO` line to the user in plain words and in their language. Do not run `sudo` yourself. Ask before adding `--install-platforms`: it downloads several gigabytes.
3. Run the script again after the user has fixed something. Repeating it is safe.
4. If the build itself fails, read the first `error:` line. Do not change the code or the project settings just to get past a problem with the Mac.
5. Open `build/screenshots/schedule-light.png`, check that the timetable is there and show it to the user.

Exit code 2 means this is not a Mac. Say that only the fast checks were run and the app was not started.
