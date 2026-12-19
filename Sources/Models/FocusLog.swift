import Foundation

/// What the pomodoro is being spent on. Reminders have no page, so their time is only counted locally.
struct FocusTarget: Codable, Equatable {
    let id: String
    let name: String
    let pageID: String?
}

/// One stretch of focus waiting to be written to its Notion page.
struct FocusLog: Codable, Identifiable {
    let id: UUID
    let pageID: String
    let end: Date
    let minutes: Int

    /// The minute-level end time also identifies the entry, so a retry never writes it twice.
    var line: String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.dateFormat = "yyyy/MM/dd HH:mm"
        return L("\(format.string(from: end)) · 專注 \(minutes) 分鐘")
    }
}

struct DeckAlert: Equatable, Identifiable {
    let id = UUID()
    let title: String
    let message: String
    /// Label of the button that starts the next pomodoro phase, if there is one.
    let next: String?
}
