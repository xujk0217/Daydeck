import SwiftUI

struct NewTaskForm: View {
    let destination: String
    let submitTitle: String
    let submit: (String, Date) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var name = ""
    @State private var date = Date()
    @State private var error: String?
    @State private var saving = false

    private var canCreate: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            name.utf16.count <= 2000 && !saving
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("新增任務").font(.title2.weight(.semibold))
            Text(destination).foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 7) {
                Text("任務名稱").font(.system(size: 13, weight: .semibold))
                TextField("輸入任務名稱", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
            }
            DatePicker("到期日", selection: $date, displayedComponents: .date)
            if let error {
                Text(error).font(.callout).foregroundStyle(warning)
            } else if name.utf16.count > 2000 {
                Text("任務名稱最多 2,000 字元。").font(.callout).foregroundStyle(warning)
            }
            HStack {
                Spacer()
                if saving { ProgressView().controlSize(.small) }
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(saving)
                Button(submitTitle) {
                    error = nil
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            try await submit(name, date)
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canCreate)
            }
        }
        .padding(22)
        .frame(width: 400)
        .defaultFocus($nameFocused, true)
        .interactiveDismissDisabled(saving)
    }
}
