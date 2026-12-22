<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/cover-dark.svg">
  <img alt="Bonch Hub. A day of classes: the finished one is checked in, the current one counts down" src="Documentation/Assets/cover-light.svg" width="100%">
</picture>

<p align="center">
  <a href="https://github.com/RT666777/BonchHub-iOS/actions/workflows/build.yml"><img alt="Build" src="https://github.com/RT666777/BonchHub-iOS/actions/workflows/build.yml/badge.svg"></a>
  <img alt="iOS 18+" src="https://img.shields.io/badge/iOS-18%2B-0088FF">
  <img alt="watchOS 11+" src="https://img.shields.io/badge/watchOS-11%2B-0088FF">
  <a href="LICENSE"><img alt="Apache 2.0" src="https://img.shields.io/badge/code-Apache%202.0-FF9500"></a>
</p>
<p align="center"><a href="README.md">Русский</a> · <b>English</b></p>

# Bonch Hub for iOS

An app for students of SPbGUT, the Bonch-Bruevich telecom university in St Petersburg. It shows the schedule, grades and messages from the university account. It also has a campus map, student chats, a feed and tasks. The interface is in Russian.

This repository holds the source of the iPhone app and the Apple Watch widget. The server is not included, so the default build runs on made-up data.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/schedule-dark.webp"><img alt="Schedule" src="Documentation/Assets/screens/schedule-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/navigator-dark.webp"><img alt="Navigator" src="Documentation/Assets/screens/navigator-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/users-dark.webp"><img alt="Messages" src="Documentation/Assets/screens/users-light.webp" width="32%"></picture>
</p>
<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/tasks-dark.webp"><img alt="Tasks" src="Documentation/Assets/screens/tasks-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/diary-dark.webp"><img alt="Diary" src="Documentation/Assets/screens/diary-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/feed-dark.webp"><img alt="Feed" src="Documentation/Assets/screens/feed-light.webp" width="32%"></picture>
</p>

<details>
<summary>Four more screens</summary>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/profile-dark.webp"><img alt="Profile" src="Documentation/Assets/screens/profile-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/group-dark.webp"><img alt="Group" src="Documentation/Assets/screens/group-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/teachers-dark.webp"><img alt="Teachers" src="Documentation/Assets/screens/teachers-light.webp" width="32%"></picture>
</p>
<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/semester-progress-dark.webp"><img alt="Semester progress" src="Documentation/Assets/screens/semester-progress-light.webp" width="32%"></picture>
</p>

</details>

## Sections

**Tabs**

| Section | Contents |
|---|---|
| Classes | Group schedule and its changes, comparison with other groups, room photos, attendance marks |
| Chats | Direct and group chats, messages with teachers, group files |
| Profile | Student card, wall, friends, awards, settings |
| Menu | Everything else, listed below |

**Menu**

| Section | Contents |
|---|---|
| Tasks | A personal to-do list, a task can be linked to a class |
| Group | Announcements and homework |
| Diary | Grades, absences and the average grade |
| Attestation, Grade book, Study plan | Data from the university account |
| Semester progress | How many classes of each subject have passed and how many remain |
| Navigator | Floor plans, room search and a route to the room |
| Wi-Fi | Access to the university network |
| Auto attendance | Automatic mark when a class starts |
| Teachers | Schedules and reviews |
| Feed | Posts by students and communities |
| Dating | Student profiles |
| Users, Statistics | The list of users and app figures |

**Widgets:** next class (Home Screen, Lock Screen, Apple Watch) and upcoming tasks (Home Screen).

## Run it with an AI agent

Use an agent that can run commands on your Mac, such as Claude Code. Copy a prompt and send it.

**Run in the simulator**

```text
Clone https://github.com/RT666777/BonchHub-iOS, read AGENTS.md and run the app in the simulator. If something is missing on this Mac, tell me what to install.
```

**Install on your iPhone**

```text
Clone https://github.com/RT666777/BonchHub-iOS, read AGENTS.md and install the app with demo data on my iPhone. It is connected by cable. Tell me what to tap.
```

**Change something**

```text
Clone https://github.com/RT666777/BonchHub-iOS, read AGENTS.md and do this: <describe the change>. Check it in the simulator and show me screenshots before and after.
```

**Send a change to the project**

```text
Check my changes against AGENTS.md and CONTRIBUTING.md, fork https://github.com/RT666777/BonchHub-iOS and open a pull request. Show me what it will contain before you send it.
```

## Run it by hand

You need a Mac with Xcode 26.6 or newer and the iOS and watchOS platforms installed. After cloning, one command checks all of that, builds the app and opens it in the simulator:

```bash
bash Scripts/setup.sh
```

The same in Xcode:

1. Open [BonchHub.xcodeproj](BonchHub.xcodeproj).
2. Choose the **BonchHub** scheme and an iPhone simulator.
3. Press **⌘R**.

There is no need to sign in: the app opens as a made-up student.

This script builds the app, opens a given screen in the simulator and saves a screenshot:

```bash
bash Scripts/demo.sh menu/navigator
```

The [screen map](Documentation/Features.md) lists the other routes.

## Code

The app uses SwiftUI and UIKit. Minimum versions: iOS 18 and watchOS 11.

| Folder | Contents |
|---|---|
| [Screens](BonchHub/Screens), [Views](BonchHub/Views) | Most screens: schedule, profile, diary, teachers, menu |
| [Messaging](BonchHub/Messaging) | Chats ([notes](Documentation/Modules/Messaging.md)) |
| [Navigator](BonchHub/Navigator) | Campus map and routes ([notes](Documentation/Modules/Navigator.md)) |
| [Tasks](BonchHub/Tasks), [GroupBoard](BonchHub/GroupBoard) | Tasks and the Group section |
| [Feed](BonchHub/Feed), [Wall](BonchHub/Wall), [Dating](BonchHub/Dating) | Feed, profile wall, dating |
| [CommentThreads](BonchHub/CommentThreads), [ReviewComments](BonchHub/ReviewComments) | Comments |
| [Network](BonchHub/Network) | Requests to the server and the university account ([notes](Documentation/Modules/Network.md)) |
| [Services](BonchHub/Services), [Models](BonchHub/Models) | Shared stores, caches, demo data, models |
| [Components](BonchHub/Components) | Shared interface elements |
| [Search](BonchHub/Search), [Spotlight](BonchHub/Spotlight), [DeepLinking](BonchHub/DeepLinking) | In-app search and links to screens |
| [Onboarding](BonchHub/Onboarding), [WhatsNew](BonchHub/WhatsNew), [Roadmap](BonchHub/Roadmap) | First launch, release news, roadmap |
| [Snow](BonchHub/Snow) | Winter background from December to February |
| [widgetspbgut](widgetspbgut), [WatchOSWidgetExtension](WatchOSWidgetExtension) | iPhone and Apple Watch widgets |

[Architecture](Documentation/Architecture.md) explains how the parts connect.

## A fork with real accounts

You need a server access key from the project owner. Then follow the [setup guide](Documentation/Configuration.md).

> [!WARNING]
> A fork author can technically read the university password entered in their build. Only install builds from people you trust.

## Bugs and suggestions

Use [Issues](https://github.com/RT666777/BonchHub-iOS/issues), in Russian or English. Before a pull request, read the [rules](CONTRIBUTING.md) and the [development guide](Documentation/Development.md). Report vulnerabilities [privately](SECURITY.md).

## Use of AI

Most of the app was created with the help of AI. If you work on the code with an AI agent, please prefer Claude Opus or a higher-tier model. Ready prompts are [above](#run-it-with-an-ai-agent), instructions for agents are in [AGENTS.md](AGENTS.md).

## License

The code is under [Apache 2.0](LICENSE). It does not cover university branding, building plans or directories, see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The campus directories include staff work contacts, which may be out of date.
