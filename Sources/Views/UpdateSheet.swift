import SwiftUI

struct UpdateSheet: View {
    @ObservedObject var updater: Updater
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let release = updater.available {
                Text("有新版 Daydeck \(release.version)").font(.title2.weight(.semibold))
                Text("目前是 \(updater.current)").foregroundStyle(subdued)
                if !release.notes.isEmpty {
                    ScrollView {
                        Text(verbatim: release.notes).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    }
                    .frame(height: 190).background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
                }
                if !updater.canInstall { Text("這份 Daydeck 不能自動安裝，請從 GitHub 下載。").font(.callout).foregroundStyle(subdued) }
            } else {
                Text("軟體更新").font(.title2.weight(.semibold))
                Text("目前是 \(updater.current)").foregroundStyle(subdued)
            }
            if let message = updater.message { Text(message).font(.callout).foregroundStyle(updater.available == nil ? subdued : warning) }
            Toggle("每天自動檢查", isOn: $updater.automatic)
            HStack {
                if let release = updater.available { Link("在 GitHub 查看 ↗", destination: release.page).foregroundStyle(accent) }
                Spacer()
                if updater.phase != .idle { ProgressView().controlSize(.small) }
                Button("關閉") { dismiss() }.keyboardShortcut(.cancelAction)
                if updater.available != nil && updater.canInstall {
                    Button(updater.phase == .downloading ? "下載中…" : updater.phase == .installing ? "安裝中…" : "更新並重新打開") { Task { await updater.install() } }
                        .keyboardShortcut(.defaultAction).disabled(updater.phase != .idle)
                } else if updater.available == nil {
                    Button("立即檢查") { Task { await updater.check() } }.disabled(updater.phase != .idle)
                }
            }
        }
        .padding(22).frame(width: 440)
    }
}
