import Foundation

/// Which Notion database Daydeck reads, and which of its properties mean what. Chosen in the app and kept in preferences.
struct NotionDatabase: Codable, Equatable {
    struct Property: Codable, Equatable, Hashable, Identifiable {
        let name: String
        let type: String
        var options: [String] = []
        /// Notion's own grouping of a status property: to-do, in progress and complete.
        var groups: [[String]] = []
        var id: String { name }
    }

    let source: String
    let link: String
    let title: String
    let properties: [Property]
    var nameProperty: String
    var dateProperty: String
    var statusProperty: String
    var pending: String
    var active: String
    var done: String

    var dates: [Property] { properties.filter { $0.type == "date" } }
    var statuses: [Property] { properties.filter { ["status", "select"].contains($0.type) && !$0.options.isEmpty } }
    var statusType: String { properties.first { $0.name == statusProperty }?.type ?? "status" }
    var statusOptions: [String] { properties.first { $0.name == statusProperty }?.options ?? [] }

    func option(for status: TaskStatus) -> String {
        switch status {
        case .pending: pending
        case .active: active
        case .completed: done
        }
    }

    /// Daydeck's own value for the three mapped options. Any other option keeps its Notion name.
    func canonical(_ option: String?) -> String? {
        switch option {
        case nil: nil
        case done: TaskStatus.completed.rawValue
        case active: TaskStatus.active.rawValue
        case pending: TaskStatus.pending.rawValue
        default: option
        }
    }

    /// Fills in a sensible mapping from the database's schema. Nil when it has no date or no status to work with.
    init?(source: String, link: String, title: String, properties: [Property]) {
        self.source = source
        self.link = link
        self.title = title
        self.properties = properties
        guard let name = properties.first(where: { $0.type == "title" }) else { return nil }
        nameProperty = name.name
        let dates = properties.filter { $0.type == "date" }
        let hints = ["到期", "截止", "due", "deadline", "日期", "date"]
        guard let date = hints.lazy.compactMap({ hint in dates.first { $0.name.localizedCaseInsensitiveContains(hint) } }).first ?? dates.first else { return nil }
        dateProperty = date.name
        statusProperty = ""
        pending = ""
        active = ""
        done = ""
        guard let status = properties.first(where: { $0.type == "status" && !$0.options.isEmpty })
            ?? properties.first(where: { $0.type == "select" && $0.options.count > 1 }) else { return nil }
        chooseStatus(status.name)
    }

    mutating func chooseStatus(_ name: String) {
        guard let property = properties.first(where: { $0.name == name }), let first = property.options.first, let last = property.options.last else { return }
        statusProperty = name
        func pick(_ group: Int, _ hints: [String], _ fallback: String) -> String {
            if property.groups.indices.contains(group), let option = property.groups[group].first { return option }
            return property.options.first { option in hints.contains { option.localizedCaseInsensitiveContains($0) } } ?? fallback
        }
        pending = pick(0, ["not started", "to do", "todo", "未", "待"], first)
        active = pick(1, ["progress", "doing", "進行"], property.options.count > 2 ? property.options[1] : first)
        done = pick(2, ["done", "complete", "完成"], last)
    }

    /// Finds the database id in a link copied from Notion. The id after "?v=" names a view, so only the path counts.
    static func identifier(in link: String) -> String? {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        let path = text.contains("://") ? URL(string: text)?.path ?? "" : String(text.prefix { $0 != "?" })
        let plain = path.replacingOccurrences(of: "-", with: "")
        guard let range = plain.range(of: "[0-9a-fA-F]{32}(?![0-9a-fA-F])", options: [.regularExpression, .backwards]) else { return nil }
        let hex = plain[range].lowercased()
        var parts: [String] = []
        var rest = Substring(hex)
        for length in [8, 4, 4, 4, 12] {
            parts.append(String(rest.prefix(length)))
            rest = rest.dropFirst(length)
        }
        return parts.joined(separator: "-")
    }

    private static let key = "daydeck.notion.database"

    static func load() -> NotionDatabase? {
        if let data = UserDefaults.standard.data(forKey: key), let saved = try? JSONDecoder().decode(NotionDatabase.self, from: data) { return saved }
        return nil
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    static func forget() { UserDefaults.standard.removeObject(forKey: key) }
}
