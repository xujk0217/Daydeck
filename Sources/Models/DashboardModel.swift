import AppKit
import Combine

@MainActor
final class DashboardModel: ObservableObject {
    enum Phase: String {
        case focus, rest
        var label: String { self == .focus ? L("專注") : L("休息") }
        var seconds: Int { self == .focus ? 25 * 60 : 5 * 60 }
        var next: Phase { self == .focus ? .rest : .focus }
    }

    @Published private(set) var phase = Phase.focus
    @Published private(set) var remaining = Phase.focus.seconds
    @Published private(set) var deadline: Date?
    @Published private(set) var clock = Date()
    @Published private(set) var tasks: [NotionTask] = []
    @Published private(set) var updated: Date?
    @Published private(set) var connected = false
    @Published private(set) var syncing = false
    @Published private(set) var syncError: String?
    @Published private(set) var updatingTasks: Set<String> = []
    @Published private(set) var creatingTask = false
    @Published private(set) var createdTaskNotice: String?
    @Published private(set) var media: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var mediaAvailable = true
    @Published private(set) var mediaError: String?
    @Published private(set) var agents: [AgentSession] = []
    @Published private(set) var agentAvailable = true
    @Published private(set) var focusCount = 0
    @Published private(set) var focusTarget: FocusTarget?
    @Published private(set) var focusMinutes: [String: Int] = [:]
    /// Minutes of focus per day, bound to a task or not.
    @Published private(set) var focusDays: [String: Int] = [:]
    @Published private(set) var pendingLogs: [FocusLog] = []
    @Published private(set) var focusNotice: String?
    @Published private(set) var focusError: String?
    @Published private(set) var alert: DeckAlert?
    /// Tasks the user picked for the countdown at the top. Nothing is picked automatically.
    @Published private(set) var countdownIDs: Set<String> = []

    private let defaults = UserDefaults.standard
    @Published private(set) var database: NotionDatabase?
    private var token: String?
    private var sendingMedia = false
    private var writingLogs = false

    var today: Date { Calendar.current.startOfDay(for: clock) }

    var openTasks: [NotionTask] { tasks.filter { $0.Status != TaskStatus.completed.rawValue && $0.day != nil } }

    /// The task card lists everything overdue plus the next seven days.
    var lastListedDay: Date { Calendar.current.date(byAdding: .day, value: 7, to: today) ?? today }

    init() {
        phase = Phase(rawValue: defaults.string(forKey: "phase") ?? "") ?? .focus
        remaining = defaults.object(forKey: "remaining") as? Int ?? phase.seconds
        deadline = defaults.object(forKey: "deadline") as? Date
        database = NotionDatabase.load()
        if let cache = defaults.data(forKey: "tasks") {
            tasks = (try? JSONDecoder().decode([NotionTask].self, from: cache)) ?? []
        }
        updated = defaults.object(forKey: "tasksUpdated") as? Date
        focusTarget = stored("focusTarget")
        focusMinutes = stored("focusMinutes") ?? [:]
        pendingLogs = stored("focusLogs") ?? []
        focusDays = stored("focusDays") ?? [:]
        countdownIDs = stored("countdownTasks") ?? []
        if defaults.string(forKey: "focusDate") == TaskDate.string(today) {
            focusCount = defaults.integer(forKey: "focusCount")
        }
        tick()
        Task {
            let storedToken = await Task.detached(priority: .utility) { NotionKeychain.read() }.value
            guard token == nil, !syncing, let storedToken else { return }
            token = storedToken
            // A token without a database still saves pasting it again.
            guard database != nil else { return }
            connected = true
            await refresh()
        }
    }

    func tick() {
        let now = Date()
        if Int(now.timeIntervalSince1970) != Int(clock.timeIntervalSince1970) {
            let previousDay = today
            clock = now
            if previousDay != today { focusCount = 0 }
        }
        guard let deadline else { return }
        let seconds = max(0, Int(ceil(deadline.timeIntervalSince(now))))
        if seconds == 0 {
            if phase == .focus, Calendar.current.isDate(deadline, inSameDayAs: now) {
                focusCount += 1
                defaults.set(TaskDate.string(today), forKey: "focusDate")
                defaults.set(focusCount, forKey: "focusCount")
            }
            let finished = phase
            if finished == .focus { record(minutes: phase.seconds / 60, end: deadline) }
            self.deadline = nil
            phase = phase.next
            remaining = phase.seconds
            persistTimer()
            // After a relaunch the deadline may be long past. Log it, but do not flash for old news.
            if now.timeIntervalSince(deadline) < 60 {
                if finished == .focus {
                    announce(L("專注完成"), focusTarget.map { L("「\($0.name)」完成一輪，休息 5 分鐘吧。") } ?? L("完成一輪，休息 5 分鐘吧。"), next: L("開始休息"))
                } else {
                    announce(L("休息結束"), L("準備好就開始下一輪。"), next: L("開始專注"))
                }
            }
        } else if remaining != seconds {
            remaining = seconds
        }
    }

    func select(_ phase: Phase) {
        self.phase = phase
        reset()
    }

    func toggleTimer() {
        tick()
        if deadline == nil {
            Notifier.shared.prepare()
            deadline = Date().addingTimeInterval(Double(remaining))
        } else {
            deadline = nil
        }
        persistTimer()
    }

    func reset() {
        deadline = nil
        remaining = phase.seconds
        persistTimer()
    }

    /// Whole minutes already spent in the current, unfinished focus round.
    var partialMinutes: Int { phase == .focus ? (phase.seconds - remaining) / 60 : 0 }

    func focus(on target: FocusTarget) {
        tick()
        if phase == .rest {
            select(.focus)
        } else if let current = focusTarget, current.id != target.id {
            finishEarly()
        }
        focusTarget = target
        store(target, "focusTarget")
        focusError = nil
        if deadline == nil { toggleTimer() }
    }

    func clearFocusTarget() {
        focusTarget = nil
        defaults.removeObject(forKey: "focusTarget")
    }

    /// Ends a round before time is up and still records what was spent.
    func finishEarly() {
        tick()
        if partialMinutes > 0 { record(minutes: partialMinutes, end: Date()) }
        reset()
    }

    private func record(minutes: Int, end: Date) {
        focusDays[TaskDate.string(end), default: 0] += minutes
        store(focusDays, "focusDays")
        guard let target = focusTarget else { return }
        focusMinutes[target.id, default: 0] += minutes
        store(focusMinutes, "focusMinutes")
        guard let pageID = target.pageID else { return }
        pendingLogs.append(FocusLog(id: UUID(), pageID: pageID, end: end, minutes: minutes))
        store(pendingLogs, "focusLogs")
        Task { await writeLogs() }
    }

    /// Logs stay queued on disk until Notion accepts them, so closing the app or going offline loses nothing.
    func writeLogs() async {
        guard let token, !writingLogs, !pendingLogs.isEmpty else { return }
        writingLogs = true
        defer { writingLogs = false }
        var failure: String?
        var tried: Set<UUID> = []
        while let log = pendingLogs.first(where: { !tried.contains($0.id) }) {
            tried.insert(log.id)
            do {
                try await Notion.appendFocus(log.line, to: log.pageID, token: token)
                pendingLogs.removeAll { $0.id == log.id }
                store(pendingLogs, "focusLogs")
                let notice = L("已記錄 \(log.minutes) 分鐘到 Notion")
                focusNotice = notice
                Task {
                    try? await Task.sleep(for: .seconds(8))
                    if focusNotice == notice { focusNotice = nil }
                }
            } catch {
                failure = error.localizedDescription
            }
        }
        focusError = failure
    }

    func announce(_ title: String, _ message: String, next: String? = nil) {
        let value = DeckAlert(title: title, message: message, next: next)
        alert = value
        Notifier.shared.send(title, message)
        Task {
            try? await Task.sleep(for: .seconds(30))
            if alert?.id == value.id { alert = nil }
        }
    }

    func dismissAlert(startNext: Bool = false) {
        alert = nil
        if startNext && deadline == nil { toggleTimer() }
    }

    func setCountdown(_ id: String, _ on: Bool) {
        if on { countdownIDs.insert(id) } else { countdownIDs.remove(id) }
        store(countdownIDs, "countdownTasks")
    }

    private func stored<Value: Decodable>(_ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func store<Value: Encodable>(_ value: Value, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private func persistTimer() {
        defaults.set(phase.rawValue, forKey: "phase")
        defaults.set(remaining, forKey: "remaining")
        defaults.set(deadline, forKey: "deadline")
    }

    var hasToken: Bool { token != nil }

    /// Connects to the database behind `link`. An empty token keeps the saved one.
    func connect(_ candidate: String, link: String) async {
        let candidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let key = candidate.isEmpty ? token : candidate, !syncing, !creatingTask, updatingTasks.isEmpty else { return }
        syncing = true
        syncError = nil
        defer { syncing = false }
        do {
            let found = try await Notion.inspect(link, token: key)
            let rows = try await Notion.fetch(found, token: key)
            if !candidate.isEmpty { try NotionKeychain.save(candidate) }
            token = key
            use(found)
            connected = true
            storeTasks(rows)
        } catch {
            syncError = error.localizedDescription
        }
    }

    /// Changes which properties are used, then reads the tasks again.
    func remap(_ next: NotionDatabase) async {
        guard next != database, !syncing, !creatingTask, updatingTasks.isEmpty else { return }
        use(next)
        await refresh()
    }

    private func use(_ next: NotionDatabase) {
        database = next
        next.save()
    }

    func disconnect() {
        guard !syncing, !creatingTask, updatingTasks.isEmpty else { return }
        NotionKeychain.remove()
        NotionDatabase.forget()
        token = nil
        database = nil
        connected = false
        // Tasks from a disconnected database should not linger on screen.
        tasks = []
        updated = nil
        defaults.removeObject(forKey: "tasks")
        defaults.removeObject(forKey: "tasksUpdated")
        syncError = nil
    }

    func refresh() async {
        guard let token, let database, !syncing, !creatingTask, updatingTasks.isEmpty else { return }
        syncing = true
        defer { syncing = false }
        do {
            storeTasks(try await Notion.fetch(database, token: token))
            syncError = nil
            Task { await writeLogs() }
        } catch {
            if !Task.isCancelled { syncError = error.localizedDescription }
        }
    }

    func edit(_ task: NotionTask, _ edit: Notion.Edit) async {
        guard let token, let database, !syncing, !creatingTask, !updatingTasks.contains(task.id) else { return }
        updatingTasks.insert(task.id)
        syncError = nil
        defer { updatingTasks.remove(task.id) }
        do {
            let updated = try await Notion.update(task, edit: edit, in: database, token: token)
            var rows = tasks.filter { $0.id != task.id }
            if updated.Status != TaskStatus.completed.rawValue, updated.day != nil {
                rows.append(updated)
            }
            storeTasks(rows)
        } catch {
            syncError = error.localizedDescription
        }
    }

    func createTask(name: String, date: Date) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf16.count <= 2000 else {
            throw Notion.ServiceError(L("請輸入任務名稱，最多 2,000 字元。"))
        }
        guard let token, let database else { throw Notion.ServiceError(L("請先連接 Notion。")) }
        guard !syncing, !creatingTask, updatingTasks.isEmpty else {
            throw Notion.ServiceError(L("任務正在同步，請稍候再送出。"))
        }
        creatingTask = true
        defer { creatingTask = false }
        do {
            let created = try await Notion.create(name: name, date: date, in: database, token: token)
            storeTasks(tasks.filter { $0.id != created.id } + [created])
            syncError = nil
            let notice = (created.day ?? today) <= lastListedDay
                ? L("已新增到 Notion") : L("已新增到 Notion，日期在顯示範圍外")
            createdTaskNotice = notice
            Task {
                try? await Task.sleep(for: .seconds(6))
                if createdTaskNotice == notice { createdTaskNotice = nil }
            }
        } catch is URLError {
            throw Notion.ServiceError(L("未收到 Notion 的回覆。請先同步並確認是否已新增，再重試。"))
        }
    }

    private func storeTasks(_ rows: [NotionTask]) {
        tasks = rows
        let date = Date()
        updated = date
        defaults.set(date, forKey: "tasksUpdated")
        if let data = try? JSONEncoder().encode(rows) { defaults.set(data, forKey: "tasks") }
    }

    func refreshMedia(force: Bool = false) async {
        guard force || !sendingMedia else { return }
        guard let result = await LocalServices.media(["get"]), result.status == 0 else {
            mediaAvailable = false
            media = nil
            artwork = nil
            return
        }
        guard force || !sendingMedia else { return }
        mediaAvailable = true
        let next = try? JSONDecoder().decode(NowPlaying?.self, from: result.data)
        if next?.artworkData != media?.artworkData {
            artwork = next?.artworkData.flatMap { Data(base64Encoded: $0) }.flatMap(NSImage.init(data:))
        }
        if media?.title != next?.title { mediaError = nil }
        media = next
    }

    func controlMedia(_ command: Int) async {
        guard !sendingMedia else { return }
        sendingMedia = true
        defer { sendingMedia = false }
        let sent = await LocalServices.media(["send", String(command)])?.status == 0
        mediaError = sent ? nil : L("目前的播放 App 未接受這個指令。")
        try? await Task.sleep(for: .milliseconds(180))
        await refreshMedia(force: true)
    }

    func refreshAgents() async {
        let result = await LocalServices.sessions()
        agentAvailable = result != nil
        agents = result ?? []
    }
}

