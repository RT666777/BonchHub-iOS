# Messaging

Chats between students: SQLite history, WebSocket updates, a custom UIKit timeline.

| Folder | Role |
|---|---|
| `Models/`, `Domain/` | Messages, chats and the reducer |
| `Data/` | API, WebSocket, SQLite, photo outbox |
| `State/` | `UserMessagingStore`, the single source for the UI |
| `ChatKit/` | Reusable timeline, keyboard, composer and bubbles |
| `UI/` | Screens that connect `ChatKit` to the store |

- **The reducer is pure.** It returns a whole new snapshot. `MessagingSnapshotDiff` works out which rows to write; do not track dirty state in the reducer.
- **`ChatKit` list code knows nothing about messages.** A row is an identifier, content and a height.
- **Row height is a pure function** of content and width. The list computes positions before a row appears, so a wrong height shifts the whole chat.
- **Do not remeasure everything.** `TimelineRowHeights` carries heights between updates. Measuring all rows again makes long chats stall.
- **Keyboard, composer and timeline move as one animation**, driven by `ChatKeyboardChoreographer`. Do not animate one of them separately. A new chat screen must reuse it.
- **Unsent photos live in Application Support**, not in temporary files. An unsent message must survive a restart.
- **Demo and live caches are separate**, through `DemoModeStore.cacheNamespace`. Keep it in every new path or key.
- `UserMessagingLocalStore` only imports the old JSON history. Do not write to it.

Preview: `bash Scripts/demo.sh messages/users`. After changing layout, check a long chat, an album, a reply and the keyboard.
