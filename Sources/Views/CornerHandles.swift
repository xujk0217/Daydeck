import AppKit
import SwiftUI

/// Resize handles on the corners of every card, like the controls in Control Center.
/// One corner changes the width and height of one card. Shared by the dashboard and the layout editor.
struct CornerHandles: View {
    let tiles: [DashboardTile]
    let metrics: GridMetrics
    var radius: CGFloat = 22
    let preview: ([DashboardTile]) -> Void
    let commit: ([DashboardTile]) -> Void
    var reset: (() -> Void)?

    private struct Grip: Hashable {
        let id: DashboardPanel
        let corner: DashboardGrid.Corner
    }

    private struct Drag {
        let grip: Grip
        let start: [DashboardTile]
        var tiles: [DashboardTile]
    }

    @State private var drag: Drag?
    @State private var hovered: Grip?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            ForEach(tiles) { tile in
                let frame = metrics.rect(tile.position)
                ForEach(DashboardGrid.Corner.allCases, id: \.self) { corner in
                    let grip = Grip(id: tile.id, corner: corner)
                    let active = drag.map { $0.grip == grip } ?? (hovered == grip)
                    let reach = radius + 4
                    CornerArc(corner: corner, radius: radius)
                        .stroke(.white.opacity(active ? 0.95 : 0), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .frame(width: reach, height: reach)
                        .allowsHitTesting(false)
                        .offset(x: corner.leading ? frame.minX - 4 : frame.maxX - radius,
                                y: corner.top ? frame.minY - 4 : frame.maxY - radius)
                    CornerGrip(corner: corner, changed: { change(grip, by: $0) }, ended: finish, doubleClicked: { reset?() })
                        .frame(width: 17, height: 17)
                        .onHover { hovered = $0 ? grip : (hovered == grip ? nil : hovered) }
                        .offset(x: corner.leading ? frame.minX - 4 : frame.maxX - 13,
                                y: corner.top ? frame.minY - 4 : frame.maxY - 13)
                        .help(reset == nil ? "拖曳調整這張卡片" : "拖曳調整這張卡片，按兩下恢復自動布局")
                        .accessibilityHidden(true)
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: hovered)
    }

    private func change(_ grip: Grip, by distance: CGSize) {
        var current = drag ?? Drag(grip: grip, start: tiles, tiles: tiles)
        let step = metrics.offset(distance)
        let next = DashboardGrid.dragging(grip.id, grip.corner, columns: step.columns, rows: step.rows, in: current.start, cells: metrics.cells)
        let moved = next != current.tiles
        current.tiles = next
        drag = current
        if moved { preview(next) }
    }

    private func finish() {
        guard let finished = drag else { return }
        drag = nil
        if finished.tiles != finished.start { commit(finished.tiles) } else { preview(finished.start) }
    }
}

/// Follows the rounded corner of the card.
private struct CornerArc: Shape {
    let corner: DashboardGrid.Corner
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: corner.leading ? rect.maxX : rect.minX, y: corner.top ? rect.maxY : rect.minY)
        let start: Double = switch corner { case .bottomRight: 0; case .bottomLeft: 90; case .topLeft: 180; case .topRight: 270 }
        var path = Path()
        path.addArc(center: center, radius: radius + 1, startAngle: .degrees(start + 12), endAngle: .degrees(start + 78), clockwise: false)
        return path
    }
}

/// An AppKit view, so dragging a corner never moves the window behind it.
private struct CornerGrip: NSViewRepresentable {
    let corner: DashboardGrid.Corner
    let changed: (CGSize) -> Void
    let ended: () -> Void
    let doubleClicked: () -> Void

    final class Grip: NSView {
        var settings: CornerGrip?
        private var origin: NSPoint?
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            guard let corner = settings?.corner else { return }
            let position: NSCursor.FrameResizePosition = switch corner {
            case .topLeft: .topLeft
            case .topRight: .topRight
            case .bottomLeft: .bottomLeft
            case .bottomRight: .bottomRight
            }
            addCursorRect(bounds, cursor: .frameResize(position: position, directions: .all))
        }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { origin = nil; settings?.doubleClicked() } else { origin = event.locationInWindow }
        }
        override func mouseDragged(with event: NSEvent) {
            guard let origin else { return }
            let now = event.locationInWindow
            // Window coordinates grow upwards, the grid grows downwards.
            settings?.changed(CGSize(width: now.x - origin.x, height: origin.y - now.y))
        }
        override func mouseUp(with event: NSEvent) {
            origin = nil
            settings?.ended()
        }
    }

    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) { view.settings = self }
}
