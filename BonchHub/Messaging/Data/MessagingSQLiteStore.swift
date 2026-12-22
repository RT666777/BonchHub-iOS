import Foundation
import OSLog
import SQLite3

actor MessagingSQLiteStore {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BonchHub",
        category: "messaging.sqlite"
    )

    private static let transient = unsafeBitCast(
        OpaquePointer(bitPattern: -1),
        to: sqlite3_destructor_type.self
    )

    enum StoreError: Error {
        case openFailed(String)
        case statementFailed(String)
    }

    private var handle: OpaquePointer?
    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    deinit {
        if let handle {
            sqlite3_close_v2(handle)
        }
    }

    private func openIfNeeded() throws {
        guard handle == nil else { return }

        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(fileURL.path, &db, flags, nil) == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close_v2(db)
            throw StoreError.openFailed(message)
        }
        handle = db

        try execute("PRAGMA journal_mode = WAL;")
        try execute("PRAGMA synchronous = NORMAL;")
        try execute("PRAGMA foreign_keys = ON;")
        try migrate()
    }

    private func migrate() throws {
        try execute("""
            CREATE TABLE IF NOT EXISTS chats (
                user_id  TEXT    NOT NULL,
                chat_id  INTEGER NOT NULL,
                position INTEGER NOT NULL,
                payload  BLOB    NOT NULL,
                PRIMARY KEY (user_id, chat_id)
            );
        """)
        try execute("""
            CREATE TABLE IF NOT EXISTS messages (
                user_id    TEXT    NOT NULL,
                chat_key   TEXT    NOT NULL,
                message_id TEXT    NOT NULL,
                position   INTEGER NOT NULL,
                payload    BLOB    NOT NULL,
                PRIMARY KEY (user_id, chat_key, message_id)
            );
        """)
        try execute("""
            CREATE INDEX IF NOT EXISTS idx_messages_chat
                ON messages (user_id, chat_key, position);
        """)
        try execute("""
            CREATE TABLE IF NOT EXISTS drafts (
                user_id      TEXT NOT NULL,
                peer_user_id TEXT NOT NULL,
                payload      BLOB NOT NULL,
                PRIMARY KEY (user_id, peer_user_id)
            );
        """)
        try execute("""
            CREATE TABLE IF NOT EXISTS pagination (
                user_id  TEXT NOT NULL,
                chat_key TEXT NOT NULL,
                payload  BLOB NOT NULL,
                PRIMARY KEY (user_id, chat_key)
            );
        """)
        try execute("""
            CREATE TABLE IF NOT EXISTS pending_operations (
                user_id  TEXT    NOT NULL,
                op_id    TEXT    NOT NULL,
                position INTEGER NOT NULL,
                payload  BLOB    NOT NULL,
                PRIMARY KEY (user_id, op_id)
            );
        """)
        try execute("""
            CREATE TABLE IF NOT EXISTS sync_state (
                user_id TEXT    NOT NULL PRIMARY KEY,
                cursor  INTEGER NOT NULL
            );
        """)
    }

    func loadSnapshot(userId: String) -> UserMessagingSnapshot? {
        do {
            try openIfNeeded()
        } catch {
            Self.logger.error("Open failed: \(String(describing: error), privacy: .public)")
            return nil
        }

        do {
            let chats: [UserChat] = try queryOrdered(
                "SELECT payload FROM chats WHERE user_id = ? ORDER BY position ASC;",
                userId
            )
            let pendingOperations: [PendingMessageMutation] = try queryOrdered(
                "SELECT payload FROM pending_operations WHERE user_id = ? ORDER BY position ASC;",
                userId
            )

            var messagesByChat: [String: [UserMessage]] = [:]
            try forEachRow(
                "SELECT chat_key, payload FROM messages WHERE user_id = ? ORDER BY chat_key, position ASC;",
                userId
            ) { statement in
                guard let keyPointer = sqlite3_column_text(statement, 0) else { return }
                let chatKey = String(cString: keyPointer)
                guard let message: UserMessage = self.decodeBlob(statement, column: 1) else { return }
                messagesByChat[chatKey, default: []].append(message)
            }

            var draftChatsByPeerUserId: [String: UserDraftChatState] = [:]
            try forEachRow(
                "SELECT peer_user_id, payload FROM drafts WHERE user_id = ?;",
                userId
            ) { statement in
                guard let keyPointer = sqlite3_column_text(statement, 0) else { return }
                guard let draft: UserDraftChatState = self.decodeBlob(statement, column: 1) else { return }
                draftChatsByPeerUserId[String(cString: keyPointer)] = draft
            }

            var paginationByChat: [String: UserChatPaginationState] = [:]
            try forEachRow(
                "SELECT chat_key, payload FROM pagination WHERE user_id = ?;",
                userId
            ) { statement in
                guard let keyPointer = sqlite3_column_text(statement, 0) else { return }
                guard let page: UserChatPaginationState = self.decodeBlob(statement, column: 1) else { return }
                paginationByChat[String(cString: keyPointer)] = page
            }

            var cursor = 0
            try forEachRow("SELECT cursor FROM sync_state WHERE user_id = ?;", userId) { statement in
                cursor = Int(sqlite3_column_int64(statement, 0))
            }

            let isEmpty = chats.isEmpty
                && messagesByChat.isEmpty
                && pendingOperations.isEmpty
                && draftChatsByPeerUserId.isEmpty
                && cursor == 0
            if isEmpty {
                return nil
            }

            return UserMessagingSnapshot(
                chats: chats,
                draftChatsByPeerUserId: draftChatsByPeerUserId,
                messagesByChat: messagesByChat,
                paginationByChat: paginationByChat,
                pendingOperations: pendingOperations,
                syncState: MessagingSyncState(
                    cursor: cursor,
                    connectionState: .disconnected,
                    hydratedUserId: userId
                )
            )
        } catch {
            Self.logger.error("Load failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    func persist(
        _ snapshot: UserMessagingSnapshot,
        previous: UserMessagingSnapshot?,
        userId: String
    ) {
        let diff = MessagingSnapshotDiff(previous: previous, current: snapshot)
        guard !diff.isEmpty else { return }

        do {
            try openIfNeeded()
            try execute("BEGIN IMMEDIATE TRANSACTION;")
        } catch {
            Self.logger.error("Begin failed: \(String(describing: error), privacy: .public)")
            return
        }

        do {
            for chatId in diff.removedChatIds {
                try run("DELETE FROM chats WHERE user_id = ? AND chat_id = ?;") { statement in
                    self.bind(statement, 1, userId)
                    sqlite3_bind_int64(statement, 2, Int64(chatId))
                }
            }
            for (position, chat) in diff.upsertedChats {
                let payload = try encoder.encode(chat)
                try run("""
                    INSERT INTO chats (user_id, chat_id, position, payload) VALUES (?, ?, ?, ?)
                    ON CONFLICT(user_id, chat_id) DO UPDATE SET position = excluded.position, payload = excluded.payload;
                """) { statement in
                    self.bind(statement, 1, userId)
                    sqlite3_bind_int64(statement, 2, Int64(chat.id))
                    sqlite3_bind_int64(statement, 3, Int64(position))
                    self.bind(statement, 4, payload)
                }
            }

            for chatKey in diff.removedMessageChatKeys {
                try run("DELETE FROM messages WHERE user_id = ? AND chat_key = ?;") { statement in
                    self.bind(statement, 1, userId)
                    self.bind(statement, 2, chatKey)
                }
            }
            for (chatKey, messages) in diff.upsertedMessagesByChat {
                try run("DELETE FROM messages WHERE user_id = ? AND chat_key = ?;") { statement in
                    self.bind(statement, 1, userId)
                    self.bind(statement, 2, chatKey)
                }
                for (position, message) in messages.enumerated() {
                    let payload = try encoder.encode(message)
                    try run("""
                        INSERT INTO messages (user_id, chat_key, message_id, position, payload)
                        VALUES (?, ?, ?, ?, ?);
                    """) { statement in
                        self.bind(statement, 1, userId)
                        self.bind(statement, 2, chatKey)
                        self.bind(statement, 3, message.localId)
                        sqlite3_bind_int64(statement, 4, Int64(position))
                        self.bind(statement, 5, payload)
                    }
                }
            }

            if diff.draftsChanged {
                try run("DELETE FROM drafts WHERE user_id = ?;") { statement in
                    self.bind(statement, 1, userId)
                }
                for (peerUserId, draft) in snapshot.draftChatsByPeerUserId {
                    let payload = try encoder.encode(draft)
                    try run("INSERT INTO drafts (user_id, peer_user_id, payload) VALUES (?, ?, ?);") { statement in
                        self.bind(statement, 1, userId)
                        self.bind(statement, 2, peerUserId)
                        self.bind(statement, 3, payload)
                    }
                }
            }

            if diff.paginationChanged {
                try run("DELETE FROM pagination WHERE user_id = ?;") { statement in
                    self.bind(statement, 1, userId)
                }
                for (chatKey, page) in snapshot.paginationByChat {
                    let payload = try encoder.encode(page)
                    try run("INSERT INTO pagination (user_id, chat_key, payload) VALUES (?, ?, ?);") { statement in
                        self.bind(statement, 1, userId)
                        self.bind(statement, 2, chatKey)
                        self.bind(statement, 3, payload)
                    }
                }
            }

            if diff.pendingOperationsChanged {
                try run("DELETE FROM pending_operations WHERE user_id = ?;") { statement in
                    self.bind(statement, 1, userId)
                }
                for (position, operation) in snapshot.pendingOperations.enumerated() {
                    let payload = try encoder.encode(operation)
                    try run("""
                        INSERT INTO pending_operations (user_id, op_id, position, payload) VALUES (?, ?, ?, ?);
                    """) { statement in
                        self.bind(statement, 1, userId)
                        self.bind(statement, 2, operation.id)
                        sqlite3_bind_int64(statement, 3, Int64(position))
                        self.bind(statement, 4, payload)
                    }
                }
            }

            if diff.cursorChanged {
                try run("""
                    INSERT INTO sync_state (user_id, cursor) VALUES (?, ?)
                    ON CONFLICT(user_id) DO UPDATE SET cursor = MAX(cursor, excluded.cursor);
                """) { statement in
                    self.bind(statement, 1, userId)
                    sqlite3_bind_int64(statement, 2, Int64(snapshot.syncState.cursor))
                }
            }

            try execute("COMMIT;")
        } catch {
            Self.logger.error("Persist failed, rolling back: \(String(describing: error), privacy: .public)")
            try? execute("ROLLBACK;")
        }
    }

    func clear(userId: String) {
        do {
            try openIfNeeded()
            try execute("BEGIN IMMEDIATE TRANSACTION;")
            for table in ["chats", "messages", "drafts", "pagination", "pending_operations", "sync_state"] {
                try run("DELETE FROM \(table) WHERE user_id = ?;") { statement in
                    self.bind(statement, 1, userId)
                }
            }
            try execute("COMMIT;")
        } catch {
            Self.logger.error("Clear failed: \(String(describing: error), privacy: .public)")
            try? execute("ROLLBACK;")
        }
    }

    private func execute(_ sql: String) throws {
        guard let handle else { throw StoreError.statementFailed("database is not open") }
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(handle, sql, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(errorMessage)
            throw StoreError.statementFailed(message)
        }
    }

    private func run(_ sql: String, bind bindings: (OpaquePointer) -> Void) throws {
        guard let handle else { throw StoreError.statementFailed("database is not open") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw StoreError.statementFailed(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }

        bindings(statement)
        let code = sqlite3_step(statement)
        guard code == SQLITE_DONE || code == SQLITE_ROW else {
            throw StoreError.statementFailed(String(cString: sqlite3_errmsg(handle)))
        }
    }

    private func forEachRow(
        _ sql: String,
        _ userId: String,
        _ body: (OpaquePointer) -> Void
    ) throws {
        guard let handle else { throw StoreError.statementFailed("database is not open") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw StoreError.statementFailed(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }

        bind(statement, 1, userId)
        while sqlite3_step(statement) == SQLITE_ROW {
            body(statement)
        }
    }

    private func queryOrdered<T: Decodable>(_ sql: String, _ userId: String) throws -> [T] {
        var results: [T] = []
        try forEachRow(sql, userId) { statement in
            if let value: T = self.decodeBlob(statement, column: 0) {
                results.append(value)
            }
        }
        return results
    }

    private func decodeBlob<T: Decodable>(_ statement: OpaquePointer, column: Int32) -> T? {
        guard let bytes = sqlite3_column_blob(statement, column) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, column))
        guard count > 0 else { return nil }
        let data = Data(bytes: bytes, count: count)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            Self.logger.error("Row decode failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private func bind(_ statement: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(statement, index, value, -1, Self.transient)
    }

    private func bind(_ statement: OpaquePointer, _ index: Int32, _ value: Data) {
        value.withUnsafeBytes { buffer in
            _ = sqlite3_bind_blob(statement, index, buffer.baseAddress, Int32(buffer.count), Self.transient)
        }
    }
}
