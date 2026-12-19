import Foundation
import Security

enum Notion {
    static let settings = URL(string: "https://www.notion.so/my-integrations")!

    struct ServiceError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    enum Edit {
        case status(TaskStatus)
        case date(Date?)
    }

    /// Reads the database behind a link and works out which properties to use.
    static func inspect(_ link: String, token: String) async throws -> NotionDatabase {
        guard let id = NotionDatabase.identifier(in: link) else { throw ServiceError(L("這不像 Notion 資料庫的連結。請在資料庫頁面按「⋯ → 複製連結」。")) }
        let database = try await request("databases/\(id)", method: "GET", token: token)
        guard let source = (database["data_sources"] as? [[String: Any]])?.first?["id"] as? String else { throw ServiceError(L("無法讀取這個資料庫。")) }
        let schema = try await request("data_sources/\(source)", method: "GET", token: token)
        let title = (database["title"] as? [[String: Any]] ?? []).compactMap { $0["plain_text"] as? String }.joined()
        let properties = (schema["properties"] as? [String: [String: Any]] ?? [:]).map { name, value -> NotionDatabase.Property in
            let type = value["type"] as? String ?? ""
            let detail = value[type] as? [String: Any]
            let options = detail?["options"] as? [[String: Any]] ?? []
            let names = Dictionary(options.compactMap { row in (row["id"] as? String).flatMap { id in (row["name"] as? String).map { (id, $0) } } }) { first, _ in first }
            // Groups arrive in a fixed order, but their options do not always.
            let groups = (detail?["groups"] as? [[String: Any]] ?? []).map { ($0["option_ids"] as? [String] ?? []).compactMap { names[$0] } }
            return .init(name: name, type: type, options: options.compactMap { $0["name"] as? String }, groups: groups)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard let result = NotionDatabase(source: source, link: link, title: title.isEmpty ? L("未命名資料庫") : title, properties: properties) else {
            throw ServiceError(L("這個資料庫需要一個「日期」欄位，以及一個「狀態」或「選項」欄位，才能當成任務使用。"))
        }
        return result
    }

    static func fetch(_ database: NotionDatabase, token: String) async throws -> [NotionTask] {
        var tasks: [NotionTask] = []
        var cursor: String?
        repeat {
            var body: [String: Any] = [
                "page_size": 100,
                "filter": ["and": [
                    ["or": [
                        ["property": database.statusProperty, database.statusType: ["does_not_equal": database.done]],
                        ["property": database.statusProperty, database.statusType: ["is_empty": true]]
                    ]],
                    ["property": database.dateProperty, "date": ["is_not_empty": true]]
                ]],
                "sorts": [["property": database.dateProperty, "direction": "ascending"]]
            ]
            if let cursor { body["start_cursor"] = cursor }
            let result = try await request("data_sources/\(database.source)/query", method: "POST", token: token, body: body)
            guard let rows = result["results"] as? [[String: Any]] else {
                throw ServiceError(L("無法讀取 Notion 任務。"))
            }
            tasks += rows.compactMap { parseTask($0, database) }
            cursor = result["next_cursor"] as? String
        } while cursor != nil
        return tasks
    }

    static func update(_ task: NotionTask, edit: Edit, in database: NotionDatabase, token: String) async throws -> NotionTask {
        guard let pageID = task.pageID, let id = UUID(uuidString: pageID) else {
            throw ServiceError(L("請先同步 Notion，取得任務資料。"))
        }
        let change: [String: Any]
        switch edit {
        case .status(let status):
            change = [database.statusProperty: [database.statusType: ["name": database.option(for: status)]]]
        case .date(let date):
            change = [database.dateProperty: ["date": date.map { movedDate(of: task, to: $0) } as Any? ?? NSNull()]]
        }
        let result = try await request("pages/\(id.uuidString.lowercased())", method: "PATCH",
                                       token: token, body: ["properties": change])
        guard let updated = parseTask(result, database) else { throw ServiceError(L("Notion 更新後未傳回任務。請重新同步。")) }
        return updated
    }

    static func create(name: String, date: Date, in database: NotionDatabase, token: String) async throws -> NotionTask {
        let result = try await request("pages", method: "POST", token: token, body: [
            "parent": ["type": "data_source_id", "data_source_id": database.source],
            "properties": [
                database.nameProperty: ["title": [["type": "text", "text": ["content": name]]]],
                database.statusProperty: [database.statusType: ["name": database.pending]],
                database.dateProperty: ["date": ["start": TaskDate.string(date)]]
            ]
        ])
        guard let task = parseTask(result, database) else {
            throw ServiceError(L("Notion 回覆成功，但無法讀取新增的任務。請先同步確認。"))
        }
        return task
    }

    /// Both names are recognised, so changing the language never starts a second log.
    private static let logTitles = ["專注紀錄", "Focus log"]
    private static var logTitle: String { logTitles[AppLanguage.isChinese ? 0 : 1] }

    /// Adds one line to a toggle named 專注紀錄 in the task page, creating the toggle the first time.
    /// Existing content is never changed. A line that is already there is left alone, so retries are safe.
    static func appendFocus(_ line: String, to pageID: String, token: String) async throws {
        guard let id = UUID(uuidString: pageID)?.uuidString.lowercased() else {
            throw ServiceError(L("請先同步 Notion，取得任務資料。"))
        }
        func text(_ value: String) -> [[String: Any]] { [["type": "text", "text": ["content": value]]] }
        let entry: [String: Any] = ["type": "bulleted_list_item", "bulleted_list_item": ["rich_text": text(line)]]
        let existing = try await children(of: id, token: token).first {
            $0["type"] as? String == "toggle" && logTitles.contains(plainText($0))
        }
        guard let toggle = existing?["id"] as? String else {
            let block: [String: Any] = ["type": "toggle", "toggle": ["rich_text": text(logTitle), "children": [entry]]]
            _ = try await request("blocks/\(id)/children", method: "PATCH", token: token, body: ["children": [block]])
            return
        }
        if try await children(of: toggle, token: token).contains(where: { plainText($0) == line }) { return }
        _ = try await request("blocks/\(toggle)/children", method: "PATCH", token: token, body: ["children": [entry]])
    }

    private static func children(of id: String, token: String) async throws -> [[String: Any]] {
        var blocks: [[String: Any]] = []
        var cursor: String?
        repeat {
            let start = cursor.map { "&start_cursor=\($0)" } ?? ""
            let result = try await request("blocks/\(id)/children?page_size=100\(start)", method: "GET", token: token)
            guard let rows = result["results"] as? [[String: Any]] else { throw ServiceError(L("無法讀取 Notion 頁面內容。")) }
            blocks += rows
            cursor = result["next_cursor"] as? String
        } while cursor != nil
        return blocks
    }

    private static func plainText(_ block: [String: Any]) -> String {
        let content = (block["type"] as? String).flatMap { block[$0] as? [String: Any] }
        return (content?["rich_text"] as? [[String: Any]] ?? []).compactMap { $0["plain_text"] as? String }.joined()
    }

    private static func movedDate(of task: NotionTask, to newDate: Date) -> [String: Any] {
        let replacement = TaskDate.string(newDate)
        guard let start = task.due, let original = task.day else { return ["start": replacement] }
        let calendar = Calendar.current
        var value = task.dueProperty
        value["start"] = replacement + start.dropFirst(10)
        if let end = task.dueEnd, let endDay = TaskDate.day(end),
           let offset = calendar.dateComponents([.day], from: original, to: endDay).day,
           let newEnd = calendar.date(byAdding: .day, value: offset, to: newDate) {
            value["end"] = TaskDate.string(newEnd) + end.dropFirst(10)
        }
        return value
    }

    private static func parseTask(_ row: [String: Any], _ database: NotionDatabase) -> NotionTask? {
        guard let id = row["id"] as? String, let url = row["url"] as? String,
              let props = row["properties"] as? [String: [String: Any]] else { return nil }
        let title = (props[database.nameProperty]?["title"] as? [[String: Any]] ?? [])
            .compactMap { $0["plain_text"] as? String }.joined()
        let status = database.canonical((props[database.statusProperty]?[database.statusType] as? [String: Any])?["name"] as? String)
        let date = props[database.dateProperty]?["date"] as? [String: Any]
        return NotionTask(Name: title.isEmpty ? L("未命名任務") : title, Status: status, due: date?["start"] as? String,
                          url: url, pageID: id, dueEnd: date?["end"] as? String, dueZone: date?["time_zone"] as? String)
    }

    private static func request(_ path: String, method: String, token: String,
                                body: [String: Any]? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://api.notion.com/v1/\(path)")!)
        request.timeoutInterval = 20
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2025-09-03", forHTTPHeaderField: "Notion-Version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200...299:
            guard let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ServiceError(L("Notion 回應格式異常。"))
            }
            return result
        case 401: throw ServiceError(L("Notion 權杖失效，請重新連接。"))
        case 403, 404:
            if method == "POST", path == "pages" {
                throw ServiceError(L("請在 Notion 的連線設定開啟「新增內容」，並確認資料庫已加入這個連線。"))
            }
            if path.hasPrefix("blocks/") {
                throw ServiceError(L("無法寫入專注紀錄。請在 Notion 的連線設定開啟「讀取內容」和「新增內容」。"))
            }
            throw ServiceError(L("Notion 找不到這個資料庫，或連線沒有權限。請在資料庫的「⋯ → 連線」加入你的連線，並確認它能讀取和更新內容。"))
        case 429: throw ServiceError(L("Notion 暫時限制請求，稍後可重試。"))
        default: throw ServiceError(L("Notion 暫時無法處理請求（HTTP \(code)）。"))
        }
    }
}

enum NotionKeychain {
    /// Looked up by service alone, so a token saved under any account name is found.
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.daydeck.notion"
    ]

    static func read() -> String? {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) throws {
        let data = Data(token.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecAttrAccount as String] = "Notion"
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw Notion.ServiceError(L("無法儲存到 macOS 鑰匙圈（\(status)）。"))
        }
    }

    static func remove() {
        SecItemDelete(query as CFDictionary)
    }
}
