import Foundation

@main @MainActor struct Verify {
    static func main() {
        let d = UserDefaults.standard
        for key in d.dictionaryRepresentation().keys where ["phase", "remaining", "deadline", "focusTarget", "focusMinutes", "focusLogs", "focusCount", "focusDate", "countdownTasks"].contains(key) { d.removeObject(forKey: key) }
        let a = FocusTarget(id: "notion:a", name: "A", pageID: UUID().uuidString), b = FocusTarget(id: "reminders:b", name: "B", pageID: nil)
        // A round whose deadline passed while the app was closed is logged with its true end, without an alert.
        let past = Date().addingTimeInterval(-600)
        d.set("focus", forKey: "phase"); d.set(past, forKey: "deadline"); d.set(try! JSONEncoder().encode(a), forKey: "focusTarget")
        var m = DashboardModel()
        precondition(m.pendingLogs.count == 1 && m.pendingLogs[0].minutes == 25 && abs(m.pendingLogs[0].end.timeIntervalSince(past)) < 1)
        precondition(m.phase == .rest && m.alert == nil && m.focusMinutes["notion:a"] == 25)
        // Starting a task from rest switches to focus and runs.
        m.focus(on: a); precondition(m.phase == .focus && m.deadline != nil)
        // Finishes just now: alert and log.
        d.set(Date().addingTimeInterval(-1), forKey: "deadline"); d.set("focus", forKey: "phase")
        m = DashboardModel(); precondition(m.alert?.next == "開始休息" && m.pendingLogs.count == 2)
        m.dismissAlert(startNext: true); precondition(m.deadline != nil && m.phase == .rest && m.alert == nil)
        // Switching task part-way records the first one, and reset records nothing.
        d.set("focus", forKey: "phase"); d.set(Date().addingTimeInterval(900), forKey: "deadline")
        m = DashboardModel(); m.focus(on: b)
        precondition(m.pendingLogs.count == 3 && m.pendingLogs[2].minutes == 10, "\(m.pendingLogs)")
        precondition(m.focusTarget == b && m.remaining > 1490)
        m.reset(); precondition(m.pendingLogs.count == 3)
        // Reminders are counted locally but never queued for Notion.
        d.set("focus", forKey: "phase"); d.set(Date().addingTimeInterval(600), forKey: "deadline")
        m = DashboardModel(); m.finishEarly()
        precondition(m.focusMinutes["reminders:b"] == 15 && m.pendingLogs.count == 3 && m.deadline == nil)
        precondition(DashboardModel().pendingLogs.count == 3, "queue survives relaunch")
        for key in ["phase", "remaining", "deadline", "focusTarget", "focusMinutes", "focusLogs", "focusCount", "focusDate"] { d.removeObject(forKey: key) }
        let old = "daydeck.tests.earlier"
        d.removeObject(forKey: "daydeck.moved")
        d.set("new", forKey: "kept")
        d.setPersistentDomain(["kept": "old", "copied": 7], forName: old)
        EarlierSettings.move(from: old)
        precondition(d.string(forKey: "kept") == "new" && d.integer(forKey: "copied") == 7, "earlier settings fill gaps only")
        d.setPersistentDomain(["late": 1], forName: old)
        EarlierSettings.move(from: old)
        precondition(d.object(forKey: "late") == nil, "only once")
        d.removePersistentDomain(forName: old)
        for key in ["daydeck.moved", "kept", "copied"] { d.removeObject(forKey: key) }
        print("PASS: completion, relaunch, switching, early finish, reset, reminders, queue")
    }
}
