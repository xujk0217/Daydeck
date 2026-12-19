import SwiftUI

struct NotionSettings: View {
    @ObservedObject var model: DashboardModel
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var link = ""
    @State private var changing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("連接 Notion").font(.title2.weight(.semibold))
            if let database = model.database, !changing { connected(database) } else { form }
            if let error = model.syncError {
                Text(error).font(.callout).foregroundStyle(warning).fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .padding(23)
        .frame(width: 480)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 11) {
            step(1, L("在 Notion 建立內部連線，開啟讀取、更新和新增內容的權限，複製它的權杖。"))
            Link("開啟 Notion 連線設定 ↗", destination: Notion.settings).foregroundStyle(accent).padding(.leading, 24)
            step(2, L("打開你的任務資料庫，從「⋯ → 連線」加入剛才的連線，再複製資料庫連結。"))
            step(3, L("貼到下面。權杖只存在這台 Mac 的鑰匙圈。"))
            SecureField(model.hasToken ? "權杖（留空就沿用已儲存的）" : "權杖", text: $token).textFieldStyle(.roundedBorder)
            TextField("資料庫連結", text: $link).textFieldStyle(.roundedBorder)
            Text("資料庫需要一個日期欄位，和一個狀態或選項欄位。").font(.caption).foregroundStyle(subdued)
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)").font(.callout.weight(.semibold)).foregroundStyle(accent).frame(width: 16)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func connected(_ database: NotionDatabase) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(database.title).font(.headline)
                Spacer()
                if let url = URL(string: database.link), url.scheme == "https" { Link("在 Notion 開啟 ↗", destination: url).foregroundStyle(accent) }
            }
            Text("Daydeck 會這樣對應欄位，不對的話可以改。").font(.callout).foregroundStyle(subdued)
            Form {
                picker(L("日期"), database.dates.map(\.name), \.dateProperty)
                Picker("狀態", selection: Binding(get: { database.statusProperty }, set: { name in
                    var next = database
                    next.chooseStatus(name)
                    Task { await model.remap(next) }
                })) { ForEach(database.statuses) { Text($0.name).tag($0.name) } }
                picker(L("未完成"), database.statusOptions, \.pending)
                picker(L("進行中"), database.statusOptions, \.active)
                picker(L("已完成"), database.statusOptions, \.done)
            }
            .disabled(model.syncing)
        }
    }

    private func picker(_ title: String, _ options: [String], _ path: WritableKeyPath<NotionDatabase, String>) -> some View {
        Picker(title, selection: Binding(get: { model.database?[keyPath: path] ?? "" }, set: { value in
            guard var next = model.database else { return }
            next[keyPath: path] = value
            Task { await model.remap(next) }
        })) { ForEach(options, id: \.self) { Text($0).tag($0) } }
    }

    private var buttons: some View {
        HStack {
            if model.database != nil && !changing {
                Button("中斷連線", role: .destructive) { model.disconnect() }.disabled(model.syncing)
                Button("換資料庫") { changing = true }
            } else if changing {
                Button("返回") { changing = false }
            }
            Spacer()
            if model.syncing { ProgressView().controlSize(.small) }
            Button("關閉") { dismiss() }.keyboardShortcut(.cancelAction)
            if model.database == nil || changing {
                Button("連接") {
                    Task {
                        await model.connect(token, link: link)
                        guard model.syncError == nil else { return }
                        token = ""
                        link = ""
                        changing = false
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.syncing || link.trimmingCharacters(in: .whitespaces).isEmpty || (token.isEmpty && !model.hasToken))
            }
        }
    }
}
