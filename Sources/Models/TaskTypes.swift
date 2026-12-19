import Foundation

enum TaskStatus: String, CaseIterable, Identifiable {
    case pending = "Not started"
    case active = "In progress"
    case completed = "Done"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pending: L("未完成")
        case .active: L("進行中")
        case .completed: L("已完成")
        }
    }
}

enum TaskDate {
    static func day(_ value: String?) -> Date? {
        guard let value else { return nil }
        return formatter().date(from: String(value.prefix(10)))
    }

    static func string(_ day: Date) -> String {
        formatter().string(from: day)
    }

    private static func formatter() -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.dateFormat = "yyyy-MM-dd"
        return format
    }
}

struct NotionTask: Codable, Identifiable {
    let Name: String
    let Status: String?
    let due: String?
    let url: String
    let pageID: String?
    let dueEnd: String?
    let dueZone: String?
    var id: String { pageID ?? url }
    var day: Date? { TaskDate.day(due) }
    /// Options outside the three mapped ones keep the name they have in Notion.
    var statusLabel: String { Status.map { TaskStatus(rawValue: $0)?.label ?? $0 } ?? TaskStatus.pending.label }

    var dueProperty: [String: Any] {
        guard let due else { return [:] }
        return ["start": due, "end": dueEnd as Any? ?? NSNull(), "time_zone": dueZone as Any? ?? NSNull()]
    }
}

