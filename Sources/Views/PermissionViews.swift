import AppKit
import SwiftUI

/// Shows one waiting request over the dashboard. Nothing is decided until the user presses a button.
struct PermissionOverlay: View {
    let request: PermissionRequest
    let more: Int
    let answer: (PermissionAnswer) -> Void
    @State private var armed = false
    @State private var confirming = false
    @State private var refused = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).contentShape(Rectangle())
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "hand.raised.fill").font(.system(size: 18)).foregroundStyle(accent)
                    Text("Claude Code 想使用 \(request.tool)").font(.system(size: 21, weight: .semibold)).lineLimit(1)
                    Spacer()
                    if more > 0 { Text("後面還有 \(more) 個").font(.system(size: 12, weight: .medium)).foregroundStyle(subdued) }
                }
                Text(request.folder.isEmpty ? request.project : request.folder).font(.system(size: 12)).foregroundStyle(subdued)
                    .lineLimit(1).truncationMode(.head).help(request.folder)
                if let note = request.note {
                    // Written by Claude, so it is labelled as its own words rather than as a fact.
                    Text("Claude 的說明：\(note)").font(.system(size: 13)).foregroundStyle(subdued).lineLimit(2)
                }
                ScrollView([.vertical]) {
                    Text(request.detail.isEmpty ? L("（沒有附加內容）") : request.detail)
                        .font(.system(size: 14, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(11)
                }
                .scrollIndicators(.visible)
                .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 12))
                if !request.risks.isEmpty {
                    Label(L("請留意：") + AppLanguage.list(request.risks), systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(warning).lineLimit(2)
                }
                if !request.complete {
                    Text("內容太長，這裡只顯示前面一部分。要允許的話，請到 Claude Code 看完整內容。").font(.system(size: 13)).foregroundStyle(warning)
                } else if refused {
                    Text("「允許」只接受實體滑鼠或觸控板的點按。也可以直接在 Claude Code 回答。").font(.system(size: 13)).foregroundStyle(warning)
                }
                HStack(spacing: 10) {
                    Button { answer(.pass) } label: { Text("在 Claude Code 回答").font(.system(size: 13, weight: .medium)).foregroundStyle(subdued).frame(height: 40) }
                        .buttonStyle(.plain)
                    Spacer()
                    Button { answer(.deny) } label: { pill(L("拒絕"), fill: .white.opacity(0.15), text: .white) }.buttonStyle(.plain)
                    if request.complete {
                        pill(confirming ? L("再按一次確認允許") : L("允許這一次"), fill: confirming ? warning : accent, text: ink)
                            .opacity(armed ? 1 : 0.45)
                            .overlay { PhysicalClick(pressed: allow) { refused = true } }
                            .accessibilityLabel("允許這一次，只能用滑鼠點按")
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 700, maxHeight: 430)
            .background(ink.opacity(0.97), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.22)) }
            .shadow(color: .black.opacity(0.5), radius: 30)
            .padding(24)
        }
        .ignoresSafeArea()
        .accessibilityAddTraits(.isModal)
        .task {
            // A card that has just appeared under the pointer must not catch a click meant for something else.
            try? await Task.sleep(for: .milliseconds(900))
            armed = true
        }
    }

    private func allow() {
        guard armed else { return }
        if !request.risks.isEmpty && !confirming { confirming = true } else { answer(.allow) }
    }

    private func pill(_ title: String, fill: Color, text: Color) -> some View {
        Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(text)
            .padding(.horizontal, 22).frame(height: 40).background(fill, in: Capsule())
    }
}

/// Reports only clicks that come from real input hardware. Events another program posts carry that program's process id,
/// and accessibility actions never arrive here, so an agent that can control the screen cannot approve its own request.
struct PhysicalClick: NSViewRepresentable {
    let pressed: () -> Void
    let refused: () -> Void

    static func isPhysical(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == 0
    }

    final class Target: NSView {
        var settings: PhysicalClick?
        private var down = false
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
        override func mouseDown(with event: NSEvent) {
            down = PhysicalClick.isPhysical(event)
            if !down { settings?.refused() }
        }
        override func mouseUp(with event: NSEvent) {
            defer { down = false }
            guard down, PhysicalClick.isPhysical(event), bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            settings?.pressed()
        }
    }

    func makeNSView(context: Context) -> Target { Target() }
    func updateNSView(_ view: Target, context: Context) { view.settings = self }
}

struct PermissionSetup: View {
    @ObservedObject var bridge: PermissionBridge
    @Environment(\.dismiss) private var dismiss
    @State private var installed = ClaudeSettings.installed()
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Claude Code 權限請求").font(.title2.weight(.semibold))
            Text("Claude Code 想做需要你同意的事（例如安裝套件或推送程式）時，這裡會跳出它要執行的內容，你可以直接允許或拒絕，不用切回 Claude Code。平常不會出現任何東西。")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                Text("• Claude Code 裡原本的詢問仍然保留，先回答的算數。")
                Text("• 每次只允許那一個請求，不會加入永久規則。")
                Text("• Daydeck 沒開、5 分鐘沒回答或發生錯誤時，不會替你決定。")
                Text("• 「允許」只接受實體滑鼠或觸控板的點按。")
                Text("• 沙箱的網路詢問不會經過這裡，仍要在 Claude Code 回答。")
            }
            .font(.callout).foregroundStyle(subdued)
            Text("會在 ~/.claude/settings.json 加入一個 PermissionRequest hook，其他設定保留，並留一份 settings.json.daydeck.bak 備份。")
                .font(.caption).foregroundStyle(subdued).fixedSize(horizontal: false, vertical: true)
            if let text = message ?? bridge.problem { Text(text).font(.callout).foregroundStyle(warning).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Label(installed ? "已連接" : "尚未連接", systemImage: installed ? "checkmark.circle.fill" : "circle").foregroundStyle(installed ? accent : subdued)
                Spacer()
                Button("試一次") { dismiss(); bridge.showSample() }
                Button("關閉") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(installed ? "移除連接" : "連接 Claude Code") { change(!installed) }
            }
        }
        .padding(22).frame(width: 470)
    }

    private func change(_ on: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app", let executable = Bundle.main.executablePath else { return }
        do {
            try ClaudeSettings.set(on, executable: executable)
            message = on ? L("已連接。新開的 Claude Code 工作階段一定會生效，已經開著的可能要重新開啟。") : L("已移除。")
        } catch { message = error.localizedDescription }
        installed = ClaudeSettings.installed()
    }
}
