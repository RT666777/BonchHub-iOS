---
name: install-on-iphone
description: Build Bonch Hub with the user's own signing and install it on their iPhone.
---

1. Ask the user to connect the iPhone by cable, unlock it and tap Trust. An Apple Account must be added in Xcode, Settings, Accounts. A free one is enough to try.
2. Pick a bundle ID that belongs to the user, for example `com.<their nickname>.bonchhub`. If `build/device` exists, take the ID used there, or a second copy of the app appears.
3. Run `bash Scripts/device.sh BUNDLE_ID`. Pass each `TODO` line to the user in plain words.
4. If iOS asks for Developer Mode, the user turns it on in Settings, Privacy & Security, and restarts the phone. If the app does not open, they trust the developer in Settings, General, VPN & Device Management.
5. With a free Apple Account the app stops opening after 7 days. Tell the user, and run the same command to renew it.

Signing goes into the copy in `build/device`. Do not put a team or a personal bundle ID into the repository itself; `Scripts/check.sh` rejects a team. The app opens with demo data. Real accounts need a server key, see `Documentation/Configuration.md`.
