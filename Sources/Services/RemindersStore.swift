import AppKit
import Combine
import EventKit
import Foundation

@MainActor
final class RemindersStore: ObservableObject {
    struct List: Identifiable {
        let id: String
        let title: String
        let writable: Bool
    }

    struct Item: Identifiable {
        let id: String
        let title: String
        let due: Date?
        var hasTime = false
        var list = ""
        let writable: Bool
    }

    @Published private(set) var authorized = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    @Published private(set) var denied = [.denied, .restricted, .writeOnly].contains(EKEventStore.authorizationStatus(for: .reminder))
    @Published private(set) var lists: [List] = []
    @Published private(set) var items: [Item] = []
    /// Where new reminders go. Reading covers every list that is not hidden.
    @Published private(set) var selectedList: String?
    @Published private(set) var hiddenLists = Set(UserDefaults.standard.stringArray(forKey: "hiddenReminderLists") ?? [])
    @Published private(set) var loading = false
    @Published private(set) var error: String?

    private let store = EKEventStore()
    private var changeObserver: AnyCancellable?
    private var fetchGeneration = 0
    /// The system status can lag behind the answer the user just gave, so the answer wins.
    private var granted = false

    init() {
        changeObserver = NotificationCenter.default.publisher(for: .EKEventStoreChanged, object: store)
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }
    }

    var canCreate: Bool { lists.first { $0.id == selectedList }?.writable == true }
    var currentListTitle: String? { lists.first { $0.id == selectedList }?.title }

    func requestAccess() async {
        error = nil
        do {
            authorized = try await store.requestFullAccessToReminders()
            granted = authorized
            if authorized {
                store.reset()
                reload()
            } else {
                denied = true
                error = L("請在系統設定的「隱私權與安全性 → 提醒事項」允許 Daydeck。")
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    func select(_ id: String) {
        guard lists.contains(where: { $0.id == id }) else { return }
        selectedList = id
        UserDefaults.standard.set(id, forKey: "reminderListID")
    }

    func setList(_ id: String, shown: Bool) {
        if shown { hiddenLists.remove(id) } else { hiddenLists.insert(id) }
        UserDefaults.standard.set(Array(hiddenLists), forKey: "hiddenReminderLists")
        reload()
    }

    func reload() {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        authorized = granted || status == .fullAccess
        denied = !authorized && [.denied, .restricted, .writeOnly].contains(status)
        fetchGeneration += 1
        let generation = fetchGeneration
        guard authorized else {
            loading = false
            lists = []
            items = []
            return
        }
        let calendars = store.calendars(for: .reminder).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        lists = calendars.map { List(id: $0.calendarIdentifier, title: $0.title, writable: $0.allowsContentModifications) }
        let preferred = selectedList ?? UserDefaults.standard.string(forKey: "reminderListID")
        selectedList = (calendars.first { $0.calendarIdentifier == preferred }
            ?? store.defaultCalendarForNewReminders() ?? calendars.first)?.calendarIdentifier
        // An empty calendar array would mean "all lists" to EventKit, so stop here instead.
        let shown = calendars.filter { !hiddenLists.contains($0.calendarIdentifier) }
        guard !shown.isEmpty else {
            loading = false
            items = []
            return
        }
        loading = true
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: shown)
        store.fetchReminders(matching: predicate) { [weak self] results in
            let rows = (results ?? []).map { reminder in
                let components = reminder.dueDateComponents
                let date = components.flatMap { ($0.calendar ?? Calendar.current).date(from: $0) }
                return Item(id: reminder.calendarItemIdentifier, title: reminder.title ?? L("未命名提醒事項"),
                            due: date, hasTime: components?.hour != nil, list: reminder.calendar.title,
                            writable: reminder.calendar.allowsContentModifications)
            }
            Task { @MainActor in
                guard let self, self.fetchGeneration == generation else { return }
                self.items = rows
                self.loading = false
                if results == nil { self.error = L("無法讀取提醒事項。") }
            }
        }
    }

    func create(name: String, date: Date) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, authorized, let selectedList,
              let calendar = store.calendar(withIdentifier: selectedList),
              calendar.allowsContentModifications else {
            throw ReminderError(L("請選擇可編輯的提醒事項列表。"))
        }
        let task = EKReminder(eventStore: store)
        task.calendar = calendar
        task.title = name
        task.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: date)
        try store.save(task, commit: true)
        reload()
    }

    func complete(_ item: Item) {
        guard let reminder = editable(item) else { return }
        reminder.isCompleted = true
        save(reminder)
    }

    func reschedule(_ item: Item, to day: Date) {
        guard let reminder = editable(item) else { return }
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        var due = reminder.dueDateComponents ?? DateComponents()
        due.year = parts.year
        due.month = parts.month
        due.day = parts.day
        reminder.dueDateComponents = due
        save(reminder)
    }

    private func editable(_ item: Item) -> EKReminder? {
        guard authorized, item.writable, let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder,
              reminder.calendar.allowsContentModifications else { return nil }
        return reminder
    }

    private func save(_ reminder: EKReminder) {
        do {
            try store.save(reminder, commit: true)
            error = nil
            reload()
        } catch {
            store.reset()
            self.error = error.localizedDescription
            reload()
        }
    }
}

private struct ReminderError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

