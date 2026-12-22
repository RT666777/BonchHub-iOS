---
name: add-screen
description: Add a new screen or menu section to Bonch Hub, with its route, search entry and demo data.
---

1. Create the view in its feature folder under `BonchHub/`. The project picks up new files by itself.
2. For a menu section, add a case to `MenuDestination` in `BonchHub/Screens/MenuView.swift`, then its item and destination view.
3. Add the slug in `BonchHub/DeepLinking/DeepLink.swift`. Compiler errors in `switch` statements show the other places to update.
4. Add an entry with a `bonchhub-demo://` link to `BonchHub/Search/SearchCatalog.json`.
5. Give the screen demo data; see the `add-demo-data` skill.
6. Add a row to `Documentation/Features.md`.
7. Run `bash Scripts/check.sh`, then `bash Scripts/demo.sh ROUTE` in light and dark appearance.
