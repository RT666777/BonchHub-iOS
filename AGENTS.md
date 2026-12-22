# Bonch Hub: guide for coding agents

Native iPhone and Apple Watch app for students of SPbGUT. SwiftUI with UIKit where gestures and scrolling matter. The interface is in Russian. No server is included: the default build runs on demo data and needs no account.

## Started from a link

If the user gave you only a link to this repository and a short request, do this without asking for details:

1. Clone the repository into a new folder, unless you are already inside it.
2. Run `bash Scripts/setup.sh`. It checks the Mac, builds the app and opens it in the simulator with demo data. The first build takes several minutes, so allow a long timeout.
3. If it prints `TODO` lines, tell the user in plain words what to install or click. Wait, then run it again.
4. Open the saved screenshot `build/screenshots/schedule-light.png`, check that it shows the timetable and show it to the user.
5. Continue with the rest of the request.

Ask before `--install-platforms`, because it downloads several gigabytes. Do not run `sudo` yourself. Never ask for a university login or password: the demo needs neither.

The maintainers prefer Claude Opus or a higher-tier model for changes to this code. If you are a smaller model, tell the user before editing.

## Commands

| Task | Command | Needs |
|---|---|---|
| Check the Mac, build and run | `bash Scripts/setup.sh` | Mac with Xcode |
| Fast checks, run before every commit | `bash Scripts/check.sh` | Python 3, Git |
| Full build as in CI | `bash Tests/build.sh` | Mac with Xcode |
| Build, open a screen, save a screenshot | `bash Scripts/demo.sh menu/navigator` | Mac with Xcode |
| Install on a connected iPhone | `bash Scripts/device.sh BUNDLE_ID` | Mac, iPhone, Apple Account in Xcode |
| Screenshots of the main screens | `bash Scripts/screenshots.sh` | Mac with Xcode |

Without Xcode you can only run the fast checks. Say in your report that the build was not run; CI builds every push.

## Where things are

| Path | Contents |
|---|---|
| `BonchHub/` | The app, one folder per feature |
| `BonchHub/Screens/`, `BonchHub/Views/` | Tab roots and older feature screens |
| `BonchHub/Services/` | Shared stores, caches and demo data |
| `BonchHub/Network/` | API client and services. Read [its guide](Documentation/Modules/Network.md) before changing it |
| `BonchHub/Messaging/` | Chats. Read [its guide](Documentation/Modules/Messaging.md) before changing it |
| `BonchHub/Navigator/` | Campus map and routes. Read [its guide](Documentation/Modules/Navigator.md) before changing it |
| `widgetspbgut/` | Home Screen widgets |
| `WatchOSWidget Watch App/`, `WatchOSWidgetExtension/` | Watch app and its widget |
| `SharedScheduleManager.swift`, `WatchSessionManager.swift` | Schedule shared with widgets and the watch |
| `Packages/RLottie/` | Third-party renderer. Do not edit |

Step-by-step instructions for common work are in `.claude/skills/*/SKILL.md`. They are plain Markdown, so read them even if your tool does not load skills by itself: `setup`, `install-on-iphone`, `run-demo`, `add-screen`, `add-demo-data`.

[Documentation/Features.md](Documentation/Features.md) maps every screen to its files, demo data and preview route. Start there. Older folder names are kept on purpose; do not rename them.

## Rules

1. **Demo first.** Every feature must work with `DemoModeStore.isEnabled` and no network. When you add a request, add its demo answer in the same change.
2. **No source comments** in Swift, Metal or C headers outside `Packages/`. Explain decisions in the pull request or in `Documentation/Modules/`. `check.sh` enforces this.
3. **No secrets or real students.** Keys belong in the ignored `Configuration/Local.xcconfig`. Do not open, print or commit it. Invent people for demo data.
4. **Interface text is Russian**, short and addressed to a student. Match the wording of nearby screens.
5. **Keep changes narrow.** No drive-by formatting, renames or new dependencies.
6. **Do not edit `project.pbxproj` to add files.** The target folders are synchronised, so a new file in `BonchHub/` joins the app target by itself. For the same reason, keep Markdown out of these folders: it would be copied into the app.

## Things that break easily

- Types in the app target are `@MainActor` by default (`SWIFT_DEFAULT_ACTOR_ISOLATION`). Pure models and code called from actors or background work need `nonisolated`.
- Some files in `BonchHub/Models`, `BonchHub/Tasks` and `BonchHub/Extensions` also compile into the widget and watch targets. They must not use app-only types. The list is in the exception sets of `project.pbxproj`.
- A model used by both demo and live code has two paths to update: the demo backend and the remote backend.
- The URL scheme here is `bonchhub-demo`. A new screen needs a route in `DeepLinking/DeepLink.swift` and an entry in `Search/SearchCatalog.json`.
- The deployment target is iOS 18. Guard newer APIs with `#available`.

## Done means

- `bash Scripts/check.sh` passes, and so does `bash Tests/build.sh` where Xcode is available.
- The screen opens in demo mode, in light and dark appearance.
- `Documentation/Features.md` is updated if a screen was added or moved.
- The report says what was checked and what was not.

Commit messages are in English, imperative, one subject line: `Show room photos in lesson details`.
