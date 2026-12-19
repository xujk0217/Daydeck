import AppKit
import AVFoundation
import Combine
import EventKit

@MainActor
final class CalendarAgenda: ObservableObject {
    struct Entry: Identifiable {
        let id: String
        let title: String
        let start: Date
        let allDay: Bool
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    @Published private(set) var error: String?
    @Published private(set) var denied = false
    private let store = EKEventStore()
    private var changeObserver: AnyCancellable?
    /// The system status can lag behind the answer the user just gave, so the answer wins.
    private var granted = false

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    init() {
        changeObserver = NotificationCenter.default.publisher(for: .EKEventStoreChanged, object: store)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    /// The next timed event in the coming 24 hours.
    func next(after now: Date) -> Entry? {
        entries.first { !$0.allDay && $0.start > now && $0.start.timeIntervalSince(now) < 86_400 }
    }

    func request() async {
        do {
            granted = try await store.requestFullAccessToEvents()
            denied = !granted
            error = granted ? nil : L("請在系統設定允許 Daydeck 讀取行事曆。")
            // A store created before the grant keeps returning nothing until it is reset.
            if granted { store.reset() }
            refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refresh() {
        let status = EKEventStore.authorizationStatus(for: .event)
        authorized = granted || status == .fullAccess
        denied = !authorized && [.denied, .restricted, .writeOnly].contains(status)
        if authorized { error = nil }
        guard authorized else { entries = []; return }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(604_800)
        let query = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        // Subscribed holiday calendars often repeat the same day.
        var seen: Set<String> = []
        entries = store.events(matching: query).sorted { $0.startDate < $1.startDate }
            .filter { seen.insert("\($0.title ?? "")|\($0.startDate.timeIntervalSinceReferenceDate)|\($0.isAllDay)").inserted }
            .prefix(30).map { event in
                Entry(id: "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSinceReferenceDate)",
                      title: event.title ?? L("未命名行程"), start: event.startDate, allDay: event.isAllDay)
            }
    }
}

@MainActor
final class UtilityTimer: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case countdown, stopwatch
        var id: Self { self }
        var title: String { self == .countdown ? L("倒數") : L("碼錶") }
    }

    @Published private(set) var mode: Mode = .countdown
    @Published private(set) var minutes = 5
    @Published private(set) var seconds = 300
    @Published private(set) var running = false
    var onFinish: (() -> Void)?
    private var reference: TimeInterval?
    /// Running, paused part-way, or finished and waiting to be reset.
    var inUse: Bool { running || seconds != (mode == .countdown ? minutes * 60 : 0) }
    private var startingSeconds = 300

    func select(_ value: Mode) {
        guard mode != value else { return }
        mode = value
        reset()
    }

    func setMinutes(_ value: Int) {
        minutes = min(180, max(1, value))
        reset()
    }

    func toggle() {
        if running {
            tick()
            running = false
            reference = nil
        } else {
            if mode == .countdown && seconds == 0 { reset() }
            if mode == .countdown { Notifier.shared.prepare() }
            startingSeconds = seconds
            reference = ProcessInfo.processInfo.systemUptime
            running = true
        }
    }

    func reset() {
        running = false
        reference = nil
        seconds = mode == .countdown ? minutes * 60 : 0
    }

    func tick() {
        guard let reference else { return }
        let elapsed = Int(ProcessInfo.processInfo.systemUptime - reference)
        let next = mode == .countdown ? max(0, startingSeconds - elapsed) : startingSeconds + elapsed
        if seconds != next { seconds = next }
        if mode == .countdown && next == 0 {
            running = false
            self.reference = nil
            onFinish?()
        }
    }
}

private final class CameraSession: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "local.daydeck.camera")
    private var configured = false

    func start() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                if !self.configured {
                    guard let device = AVCaptureDevice.default(for: .video),
                          let input = try? AVCaptureDeviceInput(device: device),
                          self.session.canAddInput(input) else {
                        continuation.resume(returning: false)
                        return
                    }
                    self.session.beginConfiguration()
                    self.session.sessionPreset = self.session.canSetSessionPreset(.medium) ? .medium : .high
                    self.session.addInput(input)
                    self.session.commitConfiguration()
                    self.configured = true
                }
                if !self.session.isRunning { self.session.startRunning() }
                continuation.resume(returning: self.session.isRunning)
            }
        }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }
}

@MainActor
final class CameraMirror: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var starting = false
    @Published private(set) var error: String?
    private let engine = CameraSession()
    private var generation = 0
    var session: AVCaptureSession { engine.session }

    func start() async {
        guard !starting, !active else { return }
        starting = true
        error = nil
        generation += 1
        let request = generation
        defer { if request == generation { starting = false } }
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let allowed = permission == .notDetermined ? await AVCaptureDevice.requestAccess(for: .video)
            : permission == .authorized
        guard request == generation else { return }
        guard allowed else {
            error = L("請在系統設定允許 Daydeck 使用相機。")
            return
        }
        let captured = await engine.start()
        guard request == generation else { return }
        active = captured
        if !captured { error = L("找不到可使用的相機。") }
    }

    func stop() {
        generation += 1
        starting = false
        active = false
        engine.stop()
    }
}

