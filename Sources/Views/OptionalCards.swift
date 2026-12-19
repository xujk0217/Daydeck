import AVFoundation
import SwiftUI

enum CardShape {
    case wide, standard, portrait

    init(_ size: CGSize) {
        if size.height > size.width * 1.06 { self = .portrait }
        else if size.width > size.height * 2.05 || size.height < 100 { self = .wide }
        else { self = .standard }
    }
}

struct AgendaCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var agenda: CalendarAgenda
    let size: CGSize
    let now: Date

    private struct Day: Identifiable {
        let id: Date
        let events: [CalendarAgenda.Entry]
    }

    private var days: [Day] {
        let today = Calendar.current.startOfDay(for: now)
        // An event that began earlier and is still running belongs to today.
        return Dictionary(grouping: agenda.entries) { max(today, Calendar.current.startOfDay(for: $0.start)) }
            .map { Day(id: $0.key, events: $0.value) }.sorted { $0.id < $1.id }
    }

    /// A column needs about 210 points before titles stop getting cut off.
    private var columns: Int { max(1, Int((size.width - 20) / 210)) }
    private var roomy: Bool { size.width >= 300 && size.height >= 150 }

    var body: some View {
        VStack(alignment: .leading, spacing: size.height < 110 ? 5 : 8) {
            HStack {
                Label("行事曆", systemImage: "calendar").font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                Spacer(minLength: 4)
                if agenda.authorized && !agenda.entries.isEmpty {
                    Text("未來七天 \(agenda.entries.count) 項").font(.system(size: 11)).foregroundStyle(subdued).lineLimit(1)
                }
            }
            if !agenda.authorized {
                Button(agenda.denied ? "到系統設定允許行事曆" : "連接行事曆") {
                    if agenda.denied { agenda.openSystemSettings() } else { Task { await agenda.request() } }
                }
                .font(.caption)
                if let error = agenda.error { Text(error).font(.caption2).foregroundStyle(warning) }
            } else if agenda.entries.isEmpty {
                Text("未來七天沒有行程").font(.system(size: 13, weight: .medium)).foregroundStyle(subdued)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if size.height < 110 {
                // Too short for a list: the next events sit side by side, as many as the width allows.
                HStack(spacing: 8) {
                    ForEach(agenda.entries.prefix(max(1, Int((size.width - 18) / 150)))) { event in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(dayName(event.start)) \(time(event))").font(.system(size: 11, weight: .medium)).foregroundStyle(subdued)
                            Text(event.title).font(.system(size: 14, weight: .semibold))
                        }
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                ScrollView { dayColumns }
            }
        }
        .padding(size.height < 110 ? 9 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).modifier(Card())
        .onAppear { agenda.refresh() }
    }

    /// Days flow into as many equal columns as fit, so a wide card fills its width.
    private var dayColumns: some View {
        let days = days
        let count = min(columns, days.count)
        return HStack(alignment: .top, spacing: 10) {
            ForEach(0..<count, id: \.self) { column in
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(days.enumerated()).filter { $0.offset % count == column }.map(\.element)) { day in section(day) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func section(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(dayName(day.id)).font(.system(size: roomy ? 13 : 12, weight: .semibold))
                .foregroundStyle(Calendar.current.isDate(day.id, inSameDayAs: now) ? accent : subdued)
            ForEach(day.events) { event in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(time(event)).font(.system(size: roomy ? 13 : 12, weight: .medium, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(subdued).frame(width: roomy ? 42 : 38, alignment: .leading)
                    Text(event.title).font(.system(size: roomy ? 15 : 13, weight: .semibold)).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(well, in: RoundedRectangle(cornerRadius: 9))
                .help(event.title)
            }
        }
    }

    private func time(_ event: CalendarAgenda.Entry) -> String {
        event.allDay ? L("全天") : event.start.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB")))
    }

    private func dayName(_ date: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days <= 0 { return L("今天") }
        if days == 1 { return L("明天") }
        return date.formatted(.dateTime.month(.defaultDigits).day().weekday(.abbreviated).locale(AppLanguage.locale))
    }
}

struct UtilityTimerCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var timer: UtilityTimer
    let shape: CardShape
    @State private var chooseMinutes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Label("計時器", systemImage: "stopwatch").font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                Spacer(minLength: 2)
                Menu(timer.mode.title) {
                    ForEach(UtilityTimer.Mode.allCases) { mode in
                        Button(mode.title) { timer.select(mode) }
                    }
                }
                .menuStyle(.borderlessButton).fixedSize()
            }
            if shape == .portrait {
                VStack(spacing: 8) { clock; controls }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 6) { clock; Spacer(minLength: 3); controls }
            }
        }
        .padding(9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center).modifier(Card())
    }

    private var clock: some View {
        Text(String(format: "%02d:%02d", timer.seconds / 60, timer.seconds % 60))
            .font(.system(size: shape == .portrait ? 32 : 23, weight: .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.65)
    }

    private var controls: some View {
        HStack(spacing: 5) {
            if timer.mode == .countdown {
                Button { chooseMinutes = true } label: {
                    Image(systemName: "pencil")
                }
                .disabled(timer.running)
                .help("設定倒數時間")
                .popover(isPresented: $chooseMinutes) {
                    HStack {
                        Text("倒數分鐘")
                        TextField("分鐘", value: Binding(get: { timer.minutes }, set: timer.setMinutes), format: .number)
                            .frame(width: 54)
                        Stepper("分鐘", value: Binding(get: { timer.minutes }, set: timer.setMinutes), in: 1...180)
                            .labelsHidden()
                        Button("完成") { chooseMinutes = false }.keyboardShortcut(.defaultAction)
                    }
                    .padding(12)
                }
            }
            Button { timer.toggle() } label: { Image(systemName: timer.running ? "pause.fill" : "play.fill") }
                .accessibilityLabel(timer.running ? "暫停計時" : "開始計時")
            Button { timer.reset() } label: { Image(systemName: "arrow.counterclockwise") }
                .accessibilityLabel("重設計時器")
        }
        .controlSize(.small)
    }
}

struct ClipboardCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    let text: String?
    let shape: CardShape
    let read: () -> Void
    let clear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Label("剪貼簿", systemImage: "list.clipboard").font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                Spacer(minLength: 2)
                Button(text == nil ? "查看" : "更新", action: read).controlSize(.small)
                if text != nil {
                    Button(action: clear) { Image(systemName: "eye.slash") }.controlSize(.small).help("收起預覽")
                }
            }
            if let text {
                ScrollView {
                    Text(text).font(.system(size: 12, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineLimit(shape == .wide ? 3 : nil)
                        .textSelection(.enabled)
                }
            } else {
                Text("按「查看」讀取目前的文字。").font(.caption2).foregroundStyle(subdued)
            }
        }
        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).modifier(Card())
    }
}

struct CameraCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var mirror: CameraMirror
    let shape: CardShape

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Label("相機鏡像", systemImage: "video").font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                Spacer()
                if mirror.active { Button("關閉") { mirror.stop() }.controlSize(.small) }
            }
            if mirror.active {
                CameraPreview(session: mirror.session)
                    .aspectRatio(4 / 3.0, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            } else {
                VStack(spacing: 7) {
                    if mirror.starting { ProgressView().controlSize(.small) }
                    else { Button("開啟相機") { Task { await mirror.start() } } }
                    if let error = mirror.error { Text(error).font(.caption2).foregroundStyle(warning) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(9).frame(maxWidth: .infinity, maxHeight: .infinity).modifier(Card())
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        view.wantsLayer = true
        view.layer = preview
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

