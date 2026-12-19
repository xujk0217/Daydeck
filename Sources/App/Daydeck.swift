import AppKit
import SwiftUI

@main
enum Daydeck {
    static func main() {
        // Started by Claude Code as a hook: pass the question on and leave, without opening a window.
        if CommandLine.arguments.contains(PermissionSocket.flag) { PermissionHook.run(); return }
        EarlierSettings.move(from: "local.daydeck.dashboard")
        let app = NSApplication.shared
        let delegate = DashboardWindow()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class DashboardWindow: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L("檢查更新…"), action: #selector(showUpdate), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("結束 Daydeck"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editMenu = NSMenu(title: L("編輯"))
        editMenu.addItem(withTitle: L("剪下"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("複製"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("貼上"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L("全選"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let windowMenu = NSMenu(title: L("視窗"))
        windowMenu.addItem(withTitle: L("移到小螢幕"), action: #selector(moveToSmallDisplay), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L("切換全螢幕"), action: #selector(toggleFullscreen), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]
        let pageMenu = NSMenu(title: L("頁面"))
        pageMenu.addItem(withTitle: L("下一頁"), action: #selector(turnPage), keyEquivalent: "]").tag = 1
        pageMenu.addItem(withTitle: L("上一頁"), action: #selector(turnPage), keyEquivalent: "[").tag = -1
        pageMenu.addItem(.separator())
        for number in 1...9 {
            pageMenu.addItem(withTitle: L("第 \(number) 頁"), action: #selector(showPage), keyEquivalent: "\(number)").tag = number - 1
        }
        let pageItem = NSMenuItem(title: L("頁面"), action: nil, keyEquivalent: "")
        pageItem.submenu = pageMenu
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let editItem = NSMenuItem(title: L("編輯"), action: nil, keyEquivalent: "")
        let windowItem = NSMenuItem(title: L("視窗"), action: nil, keyEquivalent: "")
        appItem.submenu = appMenu
        editItem.submenu = editMenu
        windowItem.submenu = windowMenu
        menu.addItem(appItem)
        menu.addItem(editItem)
        menu.addItem(pageItem)
        menu.addItem(windowItem)
        NSApp.mainMenu = menu
        NSApp.windowsMenu = windowMenu

        let target = smallDisplay ?? NSScreen.main
        let visible = target?.visibleFrame ?? NSRect(x: 0, y: 0, width: 960, height: 540)
        let size = NSSize(width: min(visible.width, 960), height: min(visible.height, 540))
        let frame = NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height)
        let window = NSWindow(contentRect: frame,
                              styleMask: [.titled, .fullSizeContentView, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Daydeck"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 710, height: 410)
        window.collectionBehavior = [.fullScreenPrimary]
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: DashboardView { [weak self] in self?.toggleFullscreen() })
        self.window = window
        window.setFrame(frame, display: false)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let smallDisplay {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak window] in
                guard let self, let window, !window.styleMask.contains(.fullScreen) else { return }
                self.moveToSmallDisplay()
                if window.screen == smallDisplay { window.toggleFullScreen(nil) }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private var smallDisplay: NSScreen? {
        let screens = NSScreen.screens
        guard screens.count > 1 else { return nil }
        let candidates = screens.filter { $0.frame.width <= 1280 && $0.frame.height <= 800 }
        return candidates.first { $0.localizedName.contains("HDMI") }
            ?? candidates.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    static let showPageNote = Notification.Name("daydeck.page.show")
    static let turnPageNote = Notification.Name("daydeck.page.turn")

    @objc private func showUpdate() { NotificationCenter.default.post(name: .init("daydeck.update.show"), object: nil) }
    @objc private func showPage(_ item: NSMenuItem) { NotificationCenter.default.post(name: Self.showPageNote, object: item.tag) }
    @objc private func turnPage(_ item: NSMenuItem) { NotificationCenter.default.post(name: Self.turnPageNote, object: item.tag) }

    @objc private func toggleFullscreen() {
        window?.toggleFullScreen(nil)
    }

    @objc private func moveToSmallDisplay() {
        guard let window, !window.styleMask.contains(.fullScreen), let target = smallDisplay else { return }
        let visible = target.visibleFrame
        let width = min(960, visible.width)
        let height = min(540, visible.height)
        window.setFrame(NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height),
                        display: true, animate: false)
    }
}

