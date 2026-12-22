---
name: add-demo-data
description: Make a Bonch Hub feature work in demo mode, without a server or an account.
---

1. For a new feature, declare a backend protocol with a remote and a demo implementation, and choose between them in a factory by `DemoModeStore.isEnabled`. Follow `BonchHub/Tasks/TasksBackend.swift`.
2. For an existing service, return sample data at the start of the method when `DemoModeStore.isEnabled` is true.
3. Keep shared samples in `BonchHub/Services/DemoDataFactory.swift`. Use group ДЕМО-01 and invented people.
4. Build dates from today, so the demo never looks out of date.
5. Make actions work too: sending, editing and deleting should change the demo state.
6. If the feature caches anything, put `DemoModeStore.cacheNamespace` into the path or key.
