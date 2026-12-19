import AppKit
import SwiftUI

/// Watches for a long press on a card, then reports the drag that follows.
/// A normal click still reaches the buttons, sliders and lists inside the card.
struct CardMover: NSViewRepresentable {
    let frames: [DashboardPanel: CGRect]
    let enabled: Bool
    let lifted: (DashboardPanel) -> Void
    let moved: (CGSize) -> Void
    let dropped: () -> Void

    static let hold: TimeInterval = 0.4
    /// Replaced by the layout test, which has no real mouse.
    @MainActor static var isPressed: () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }

    final class Tracker: NSView {
        var settings: CardMover?
        private var monitor: Any?
        private var timer: Timer?
        private var pressed: (id: DashboardPanel, point: NSPoint)?
        private var carrying = false

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                guard let self else { return event }
                let swallow = MainActor.assumeIsolated { self.handle(event) == nil }
                return swallow ? nil : event
            }
            if window == nil { cancel() }
        }

        private func cancel() {
            timer?.invalidate()
            timer = nil
            pressed = nil
            carrying = false
        }

        /// Returns nil, which swallows the event, only while a card is being carried.
        private func handle(_ event: NSEvent) -> NSEvent? {
            guard let settings, event.window === window else { return event }
            let point = convert(event.locationInWindow, from: nil)
            switch event.type {
            case .leftMouseDown:
                if carrying { settings.dropped() }
                cancel()
                guard settings.enabled, event.clickCount == 1, window?.attachedSheet == nil,
                      let hit = settings.frames.first(where: { $0.value.contains(point) }), !Self.isCorner(point, of: hit.value) else { break }
                pressed = (hit.key, point)
                // Default mode only: a slider or menu that tracks the mouse itself keeps the timer from firing.
                let timer = Timer(timeInterval: CardMover.hold, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.lift() }
                }
                RunLoop.main.add(timer, forMode: .default)
                self.timer = timer
            case .leftMouseDragged:
                guard let pressed else { break }
                let distance = CGSize(width: point.x - pressed.point.x, height: point.y - pressed.point.y)
                if carrying {
                    settings.moved(distance)
                    return nil
                }
                if hypot(distance.width, distance.height) > 5 { cancel() }
            case .leftMouseUp:
                let wasCarrying = carrying
                cancel()
                if wasCarrying {
                    settings.dropped()
                    return nil
                }
            default: break
            }
            return event
        }

        private static func isCorner(_ point: NSPoint, of frame: CGRect) -> Bool {
            (point.x < frame.minX + 14 || point.x > frame.maxX - 14) && (point.y < frame.minY + 14 || point.y > frame.maxY - 14)
        }

        private func lift() {
            guard let pressed, let window, let settings, settings.enabled, CardMover.isPressed() else { cancel(); return }
            carrying = true
            // Ends the press for whatever control is underneath, far outside it, so it does not act on release.
            if let release = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000), modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 0) {
                window.sendEvent(release)
            }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            settings.lifted(pressed.id)
        }
    }

    func makeNSView(context: Context) -> Tracker { Tracker() }
    func updateNSView(_ view: Tracker, context: Context) { view.settings = self }
}
