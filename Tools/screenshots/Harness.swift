import AppKit
import SwiftUI

/// Draws each picture in an off-screen window.
@main @MainActor
enum Harness {
    static func main() {
        let out = CommandLine.arguments[1]
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let request = PermissionRequest(try! JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "tool_name": "Bash", "cwd": "/Users/demo/Projects/website",
            "tool_input": ["command": "npm run build && git push origin main", "description": "Build the site and publish it"]]))!
        let scenes: [(name: String, page: Int, backdrop: Backdrop)] = [
            ("home", 0, .night), ("focus", 1, .dusk), ("coding", 2, .graphite), ("today", 3, .sea), ("control", 4, .wine),
            ("idle", 0, .dusk), ("permission", 0, .night), ("layout", 0, .night)]
        for scene in scenes {
            ThemeStore.shared.select(scene.backdrop)
            Fixture.page = scene.page
            Fixture.calm = scene.name == "idle"
            let root: AnyView = switch scene.name {
            case "permission": AnyView(ZStack { DashboardView {}; PermissionOverlay(request: request, more: 0) { _ in }.foregroundStyle(.white) })
            case "layout": AnyView(PanelSettings(layout: DashboardPreferences(), reminders: RemindersStore()).background(Color(white: 0.16)).foregroundStyle(.white))
            default: AnyView(DashboardView {})
            }
            let size = scene.name == "layout" ? NSSize(width: 724, height: 442) : NSSize(width: 960, height: 540)
            let view = NSHostingView(rootView: root)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = view
            view.frame = NSRect(origin: .zero, size: size)
            RunLoop.main.run(until: Date().addingTimeInterval(scene.name == "coding" ? 5 : 2.4))
            view.layoutSubtreeIfNeeded()
            let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            image.size = view.bounds.size
            view.cacheDisplay(in: view.bounds, to: image)
            try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(scene.name).png"))
        }
    }
}
