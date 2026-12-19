import AppKit
import Combine

/// Notices when nobody has touched Daydeck for a while. It only looks at its own window.
@MainActor
final class IdleWatcher: ObservableObject {
    @Published private(set) var idle = false
    private var last = ProcessInfo.processInfo.systemUptime
    private var pointer = NSEvent.mouseLocation
    private var monitor: Any?
    /// Called with 1 or -1 after a sideways two-finger swipe.
    var onSwipe: ((Int) -> Void)?
    private var swipe: CGSize?

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.wake()
                if event.type == .scrollWheel { self?.follow(event) }
            }
            return event
        }
    }

    private func follow(_ event: NSEvent) {
        guard event.hasPreciseScrollingDeltas, event.window?.title == "Daydeck", event.window?.attachedSheet == nil else { return }
        if event.phase == .began { swipe = .zero }
        guard var total = swipe, event.momentumPhase.isEmpty else { return }
        total.width += event.scrollingDeltaX
        total.height += event.scrollingDeltaY
        swipe = total
        // Clearly sideways only, and one page per swipe, so scrolling a list never turns the page.
        if abs(total.width) > 70, abs(total.width) > abs(total.height) * 2.5 {
            swipe = nil
            onSwipe?(total.width < 0 ? 1 : -1)
        }
    }

    func wake() {
        last = ProcessInfo.processInfo.systemUptime
        if idle { idle = false }
    }

    /// `minutes` of 0 turns the idle layout off. `busy` restarts the wait.
    func tick(busy: Bool, minutes: Int) {
        let location = NSEvent.mouseLocation
        let moved = location != pointer
        pointer = location
        let overDeck = NSApp.windows.contains { $0.isVisible && $0.title == "Daydeck" && $0.frame.contains(location) }
        if busy || minutes == 0 || (moved && overDeck) { wake(); return }
        if !idle, ProcessInfo.processInfo.systemUptime - last >= Double(minutes) * 60 { idle = true }
    }
}
