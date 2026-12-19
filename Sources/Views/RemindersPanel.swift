import SwiftUI

struct ReminderTaskRow: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var reminders: RemindersStore
    let item: RemindersStore.Item
    let today: Date
    let compact: Bool
    let overdue: Bool
    let focusing: Bool
    let focus: () -> Void
    @State private var editing = false
    @State private var draft = Date()

    private var source: String {
        let time = item.hasTime ? item.due.map { $0.formatted(date: .omitted, time: .shortened) } : nil
        return [time, "提醒事項", item.list.isEmpty ? nil : item.list].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 7) {
            Button { reminders.complete(item) } label: {
                Image(systemName: "circle").font(.system(size: 17)).foregroundStyle(accent)
                    .frame(width: 27, height: 32)
            }
            .buttonStyle(.plain).disabled(!item.writable)
            .accessibilityLabel("完成 \(item.title)")
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: compact ? 16 : 18, weight: .semibold)).lineLimit(2)
                if overdue, let due = item.due {
                    OverdueLabel(day: due, today: today, source: source)
                } else {
                    Text(source).font(.system(size: 10, weight: .medium)).foregroundStyle(subdued).lineLimit(1)
                }
            }
            Spacer(minLength: 3)
            FocusButton(name: item.title, active: focusing, action: focus)
            Button {
                draft = item.due ?? today
                editing = true
            } label: {
                Image(systemName: "calendar.badge.clock").foregroundStyle(accent)
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain).disabled(!item.writable)
            .accessibilityLabel("編輯 \(item.title) 的日期")
            .popover(isPresented: $editing) {
                VStack(alignment: .trailing, spacing: 8) {
                    DatePicker("到期日", selection: $draft, displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().frame(width: 244)
                    Button("儲存") {
                        reminders.reschedule(item, to: draft)
                        editing = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .padding(12)
            }
        }
        .padding(.horizontal, 8).frame(minHeight: 48)
        .background(well, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// macOS only shows its permission prompt once. After a refusal the only way back is System Settings.
struct ReminderAccessButton: View {
    @ObservedObject var reminders: RemindersStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if reminders.denied {
                Button("到系統設定允許提醒事項", action: reminders.openSystemSettings)
                Text("打開 Daydeck 的開關後，回到這裡會自動更新。").font(.caption2).foregroundStyle(subdued)
            } else {
                Button("連接 Apple 提醒事項") { Task { await reminders.requestAccess() } }
            }
            if let error = reminders.error { Text(error).font(.caption2).foregroundStyle(warning) }
        }
        .font(.caption)
    }
}

struct OverdueLabel: View {
    let day: Date
    let today: Date
    let source: String?

    var body: some View {
        let start = Calendar.current.startOfDay(for: day)
        let late = Calendar.current.dateComponents([.day], from: start, to: today).day ?? 0
        let date = start.formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh_TW")))
        Text(["\(date)，過期 \(late) 天", source].compactMap { $0 }.joined(separator: " · "))
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(warning).lineLimit(1)
    }
}

/// Starts the pomodoro on one task.
struct FocusButton: View {
    let name: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "timer")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 33)
                .foregroundStyle(active ? ink : accent)
                .background(active ? accent : .white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help(active ? "番茄鐘正綁定這項任務" : "用番茄鐘專注這項任務")
        .accessibilityLabel("專注 \(name)")
    }
}
