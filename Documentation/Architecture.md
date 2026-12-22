# Architecture

The SwiftUI app in [BonchHubApp](../BonchHub/BonchHubApp.swift) selects the demo session before the root view reads preferences. [ContentView](../BonchHub/ContentView.swift) owns tab state and routes incoming URLs through [AppCoordinator](../BonchHub/Coordinators/AppCoordinator.swift). UIKit controllers handle interactions such as chat scrolling, message composition and map gestures.

~~~mermaid
flowchart LR
    UI[SwiftUI and UIKit] --> Stores[Feature stores]
    Stores --> Demo[DemoModeStore and sample data]
    Stores --> API[APIClient]
    Stores --> Cache[SQLite and local preferences]
    Demo --> Schedule[SharedScheduleManager]
    Schedule --> Widget[WidgetKit]
    Schedule --> Watch[WatchConnectivity]
~~~

## Trace a feature

Start in [MenuView](../BonchHub/Screens/MenuView.swift). A search result carries a route from [SearchCatalog.json](../BonchHub/Search/SearchCatalog.json), parsed by [DeepLink](../BonchHub/DeepLinking/DeepLink.swift). The navigator loads floor geometry, routes and the room directory from [Resources](../BonchHub/Navigator/Resources). The directory is separate from the demo student profile.

[DemoDataFactory](../BonchHub/Services/DemoDataFactory.swift) provides the sample timetable, grades and conversations. Some features have dedicated backends, including [group posts](../BonchHub/GroupBoard/GroupBoardDemoBackend.swift) and [dating](../BonchHub/Dating/DatingDemoBackend.swift). Check both paths when changing a model.
