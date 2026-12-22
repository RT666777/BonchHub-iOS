# Screen map

Open any route with `bash Scripts/demo.sh ROUTE`, or set `BONCH_PREVIEW_ROUTE` in the Xcode scheme. Paths are relative to the repository root.

## Tabs

| Screen | Route | Start here | Demo data |
|---|---|---|---|
| Schedule | `schedule` | [ScheduleView](../BonchHub/Screens/ScheduleView.swift), [LessonCard](../BonchHub/Components/LessonCard.swift) | [DemoDataFactory](../BonchHub/Services/DemoDataFactory.swift) |
| Schedule changes | `schedule/changes` | [ScheduleChangesView](../BonchHub/Views/Schedule/ScheduleChangesView.swift) | [ScheduleService](../BonchHub/Network/ScheduleService.swift) |
| Chats | `messages/users` | [Messaging](../BonchHub/Messaging) | [DemoDataFactory](../BonchHub/Services/DemoDataFactory.swift) |
| Teacher chats | `messages/teachers` | [Views/Messages](../BonchHub/Views/Messages) | [TeacherChatsRepository](../BonchHub/Views/Messages/Data/TeacherChatsRepository.swift) |
| Group files | `messages/files` | [GroupFilesViewController](../BonchHub/Screens/GroupFilesViewController.swift) | [GroupFilesViewModel](../BonchHub/Views/GroupFiles/GroupFilesViewModel.swift) |
| Menu | `menu` | [MenuView](../BonchHub/Screens/MenuView.swift) | Per section |
| Profile | `profile` | [ProfileView](../BonchHub/Screens/ProfileView.swift), [Views/Profile](../BonchHub/Views/Profile) | [DemoModeStore](../BonchHub/Services/DemoModeStore.swift) |

## Study

| Screen | Route | Start here | Demo data |
|---|---|---|---|
| Tasks | `menu/tasks` | [TasksViewController](../BonchHub/Tasks/TasksViewController.swift) | [TasksBackend](../BonchHub/Tasks/TasksBackend.swift) |
| Group board | `menu/group` | [GroupBoardView](../BonchHub/GroupBoard/GroupBoardView.swift) | [GroupBoardDemoBackend](../BonchHub/GroupBoard/GroupBoardDemoBackend.swift) |
| Diary | `menu/diary` | [DiaryView](../BonchHub/Screens/DiaryView.swift) | [DiaryViewModel](../BonchHub/Views/Diary/DiaryViewModel.swift) |
| Attestation | `menu/attestation` | [AttestationView](../BonchHub/Screens/AttestationView.swift) | [AttestationService](../BonchHub/Network/AttestationService.swift) |
| Grade book | `menu/zachetka` | [ZachetkaView](../BonchHub/Screens/ZachetkaView.swift) | [ZachetkaService](../BonchHub/Network/ZachetkaService.swift) |
| Study plan | `menu/study-plan` | [StudyPlanViewController](../BonchHub/Screens/StudyPlanViewController.swift) | [StudyPlanService](../BonchHub/Network/StudyPlanService.swift) |
| Semester progress | `menu/semester-progress` | [SemesterProgressView](../BonchHub/Screens/SemesterProgressView.swift) | [SemesterProgressService](../BonchHub/Network/SemesterProgressService.swift) |

## University

| Screen | Route | Start here | Demo data |
|---|---|---|---|
| Navigator | `menu/navigator` | [Navigator](../BonchHub/Navigator) | Bundled plans in [Resources](../BonchHub/Navigator/Resources) |
| Wi-Fi | `menu/wifi` | [WifiAccessView](../BonchHub/Screens/WifiAccessView.swift) | [ServiceAccessService](../BonchHub/Network/ServiceAccessService.swift) |
| Teachers | `menu/teachers` | [TeachersView](../BonchHub/Screens/Teachers/TeachersView.swift) | [TeacherService](../BonchHub/Network/TeacherService.swift) |
| Statistics | `menu/statistics` | [StatisticsView](../BonchHub/Screens/StatisticsView.swift) | [AppStatsViewModel](../BonchHub/Views/Menu/AppStatsViewModel.swift) |

## People

| Screen | Route | Start here | Demo data |
|---|---|---|---|
| Feed | `menu/feed` | [FeedView](../BonchHub/Feed/FeedView.swift) | [FeedDemoBackend](../BonchHub/Feed/FeedDemoBackend.swift) |
| Dating | `menu/dating` | [Dating](../BonchHub/Dating) | [DatingDemoBackend](../BonchHub/Dating/DatingDemoBackend.swift) |
| Users | `menu/users` | [PublicUsersDirectoryView](../BonchHub/Screens/PublicUsersDirectoryView.swift) | [UserService](../BonchHub/Network/UserService.swift) |
| Friends | `profile/friends` | [Views/Profile](../BonchHub/Views/Profile) | [SocialDemoGraph](../BonchHub/Network/SocialDemoGraph.swift) |
| Profile wall | `profile` | [Wall](../BonchHub/Wall) | [WallDemoBackend](../BonchHub/Wall/WallDemoBackend.swift) |
| Review comments | From a teacher review | [ReviewComments](../BonchHub/ReviewComments) | [ReviewCommentsDemoBackend](../BonchHub/ReviewComments/ReviewCommentsDemoBackend.swift) |

## Shared parts

| Part | Where |
|---|---|
| Links and routes | [DeepLink](../BonchHub/DeepLinking/DeepLink.swift) |
| Search | [SearchCatalog.json](../BonchHub/Search/SearchCatalog.json), [Search](../BonchHub/Search) |
| Notifications | [Screens/Notifications](../BonchHub/Screens/Notifications), route `menu/notifications` |
| Student card material | [CardMaterial](../BonchHub/Views/Profile/CardMaterial) |
| Winter snow, December to February | [Snow](../BonchHub/Snow) |
| Rate limit messages | [RateLimit](../BonchHub/RateLimit) |
| What's new and roadmap | [WhatsNew](../BonchHub/WhatsNew), [Roadmap](../BonchHub/Roadmap) |
