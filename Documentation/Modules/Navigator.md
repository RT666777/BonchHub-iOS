# Navigator

Campus map with search and indoor routes for two buildings: `b22` and `m61`.

`Resources/*.json` → `Data/` loaders → `Domain/` → `NavigatorViewModel` → `Canvas/` and `UI/`

- **One graph per building.** Stairs and lifts are ordinary weighted edges, so a route across floors needs no special case. Route modes filter edges; do not build separate graphs.
- **Distances follow corridors.** "Nearest" uses the graph, never a straight line through walls.
- **Walking edges store no weight** in the JSON. The weight is the segment length, computed on load. Stairs and lifts have explicit weights.
- **Server points become ordinary places.** `CampusContentComposer` attaches them to the nearest corridor node, so search, cards and routes work unchanged. Overlay data that does not match the bundled plan is skipped silently by design.
- **No `UIScrollView`.** `CampusCanvasView` owns `MapCamera` and handles pan, pinch, rotation and inertia itself. A scroll view would blur the vector plan on zoom.
- **Colours are resolved on the main thread** once per theme, because floor plans are drawn in the background.
- **Floor plans load on demand** and stay cached.

The JSON files are generated. Do not reformat or edit them by hand. `Tests/check_release.py` expects contacts and people in both directories.

Preview: `bash Scripts/demo.sh menu/navigator`. The map needs a few seconds to load.
