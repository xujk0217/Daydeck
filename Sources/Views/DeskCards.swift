import SwiftUI
import UniformTypeIdentifiers

/// Shared frame of the smaller cards: a title row, then content that fills the rest.
private struct DeskCard<Trailing: View, Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Label(title, systemImage: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(accent).lineLimit(1)
                Spacer(minLength: 2)
                trailing
            }
            .frame(minHeight: 20)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(Card())
    }
}

private struct SmallButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(subdued)
                .frame(width: 24, height: 20).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

private struct Bar: View {
    let share: Double
    var tint: Color = accent

    var body: some View {
        Capsule().fill(.white.opacity(0.12))
            .overlay(alignment: .leading) {
                GeometryReader { Capsule().fill(tint).frame(width: max(0, min(1, share)) * $0.size.width) }
            }
            .frame(height: 6).accessibilityHidden(true)
    }
}

struct AIUsageCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var usage: AIUsage
    let size: CGSize
    let now: Date

    var body: some View {
        DeskCard(title: L("AI 用量"), symbol: "chart.bar.fill") {
            if usage.report == nil { ProgressView().controlSize(.small) }
        } content: {
            if let report = usage.report {
                // One line each when the card is too low for the details, so both tools are always in view.
                let short = CGFloat(report.claude.count + report.codex.count) * 52 > size.height - 50
                ScrollView {
                    VStack(alignment: .leading, spacing: short ? 8 : 9) {
                        ForEach(report.claude) { quota("Claude", $0, short: short) }
                        ForEach(report.codex) { quota("Codex", $0, short: short) }
                        HStack(spacing: 8) {
                            tokens(L("Claude 今日"), report.claudeTokens)
                            tokens(L("Codex 今日"), report.codexTokens)
                        }
                        if report.claude.isEmpty { missing("Claude Code") }
                        if report.codex.isEmpty { missing("Codex") }
                        if !report.claude.isEmpty { age("Claude", report.claudeRead) }
                        if !report.codex.isEmpty { age("Codex", report.codexRead) }
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                await usage.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func missing(_ name: String) -> some View {
        Text("\(name) 最近沒有留下額度資料，用過一次後就會出現。").font(.system(size: 11)).foregroundStyle(subdued)
    }

    @ViewBuilder private func age(_ name: String, _ read: Date?) -> some View {
        if let read, now.timeIntervalSince(read) > 3600 {
            Text("\(name) 額度讀於 \(read.formatted(.relative(presentation: .named).locale(AppLanguage.locale)))").font(.system(size: 10)).foregroundStyle(subdued)
        }
    }

    private func quota(_ name: String, _ window: AIUsage.Window, short: Bool) -> some View {
        let percent = window.percent(at: now)
        let tint = percent >= 85 ? warning : accent
        let details = window.resets.flatMap { resets -> String? in
            guard resets > now else { return nil }
            let reset = Self.moment(resets)
            return window.full(at: now).map { L("照目前速度，\(Self.moment($0)) 會用完，\(reset) 重置") } ?? L("\(reset) 重置")
        }
        let value = Text("已用 \(Int(percent.rounded()))%").font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(percent >= 85 ? warning : .white)
        return VStack(alignment: .leading, spacing: 4) {
            if short {
                HStack(spacing: 8) {
                    Text("\(name) \(window.title)").font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(width: 100, alignment: .leading)
                    Bar(share: percent / 100, tint: tint)
                    value.fixedSize()
                }
            } else {
                HStack {
                    Text("\(name) \(window.title)").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    value
                }
                Bar(share: percent / 100, tint: tint)
                if let details { Text(details).font(.system(size: 11)).foregroundStyle(subdued).lineLimit(2) }
            }
        }
        .help(details ?? "")
        .accessibilityElement(children: .combine)
    }

    private static func moment(_ date: Date) -> String {
        date.formatted(.dateTime.month(.defaultDigits).day().hour().minute().locale(AppLanguage.locale))
    }

    private func tokens(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(subdued)
            Text(value.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)).locale(Locale(identifier: "en_US"))))
                .font(.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit())
        }
        .lineLimit(1).padding(.horizontal, 9).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
        .background(well, in: RoundedRectangle(cornerRadius: 9))
        .help("今天的 token 數，不含從快取讀取的部分")
    }
}

struct FocusHistoryCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    let minutes: [String: Int]
    let today: Date

    private var week: [(day: Date, minutes: Int)] {
        (0..<7).reversed().compactMap { back in
            Calendar.current.date(byAdding: .day, value: -back, to: today).map { ($0, minutes[TaskDate.string($0)] ?? 0) }
        }
    }

    var body: some View {
        let week = week
        let most = max(60, week.map(\.minutes).max() ?? 0)
        DeskCard(title: L("專注紀錄"), symbol: "chart.bar.xaxis") {
            Text("七天 \(Self.label(week.reduce(0) { $0 + $1.minutes }))").font(.system(size: 11)).foregroundStyle(subdued).lineLimit(1)
        } content: {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(week, id: \.day) { entry in
                    let isToday = entry.day == today
                    VStack(spacing: 4) {
                        Text(entry.minutes > 0 ? "\(entry.minutes)" : " ").font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit()).foregroundStyle(subdued)
                        GeometryReader { space in
                            RoundedRectangle(cornerRadius: 5).fill(isToday ? accent : .white.opacity(0.32))
                                .frame(height: max(3, space.size.height * Double(entry.minutes) / Double(most)))
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                        Text(isToday ? L("今天") : entry.day.formatted(.dateTime.weekday(.narrow).locale(AppLanguage.locale)))
                            .font(.system(size: 11, weight: isToday ? .semibold : .regular)).foregroundStyle(isToday ? .white : subdued).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(entry.day.formatted(.dateTime.month().day())) 專注 \(entry.minutes) 分鐘")
                }
            }
        }
    }

    static func label(_ minutes: Int) -> String {
        minutes < 60 ? L("\(minutes) 分鐘") : minutes % 60 == 0 ? L("\(minutes / 60) 小時") : L("\(minutes / 60) 小時 \(minutes % 60) 分")
    }
}

struct NoteCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var desk: DeskStore

    var body: some View {
        DeskCard(title: L("便條"), symbol: "note.text") {
            if !desk.note.isEmpty { SmallButton(symbol: "doc.on.doc", label: L("複製便條")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(desk.note, forType: .string) } }
        } content: {
            TextEditor(text: $desk.note)
                .font(.system(size: 15)).scrollContentBackground(.hidden)
                .padding(5).background(well, in: RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topLeading) {
                    if desk.note.isEmpty {
                        Text("在這裡寫點什麼").font(.system(size: 15)).foregroundStyle(subdued)
                            .padding(.leading, 10).padding(.top, 5).allowsHitTesting(false)
                    }
                }
                .accessibilityLabel("便條內容")
        }
    }
}

struct ChecklistCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var desk: DeskStore
    let today: Date
    @State private var adding = false
    @State private var title = ""

    var body: some View {
        let day = TaskDate.string(today)
        DeskCard(title: L("每日清單"), symbol: "checkmark.circle") {
            if !desk.checks.isEmpty {
                Text("\(desk.checks.filter { $0.doneOn == day }.count)/\(desk.checks.count)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(subdued)
            }
            SmallButton(symbol: "plus", label: L("新增每日項目")) { adding = true }
                .popover(isPresented: $adding, arrowEdge: .bottom) {
                    HStack {
                        TextField("例如：喝水、背單字", text: $title).textFieldStyle(.roundedBorder).frame(width: 190).onSubmit(add)
                        Button("新增", action: add).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(13)
                }
        } content: {
            if desk.checks.isEmpty {
                Text("按 ＋ 加入每天要做的事。勾選每天凌晨會自動清空。").font(.system(size: 12)).foregroundStyle(subdued)
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(desk.checks) { check in
                            let done = check.doneOn == day
                            Button { desk.toggle(check, today: today) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 16)).foregroundStyle(accent)
                                    Text(check.title).font(.system(size: 14, weight: .medium)).strikethrough(done).opacity(done ? 0.55 : 1).lineLimit(2)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 6)
                                .background(well, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu { Button("移除", role: .destructive) { desk.remove(check) } }
                            .accessibilityAddTraits(done ? .isSelected : [])
                        }
                    }
                }
            }
        }
    }

    private func add() {
        desk.addCheck(title)
        title = ""
    }
}

struct KeysCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var desk: DeskStore
    @State private var adding = false
    @State private var choosingApp = false
    @State private var address = ""
    @State private var shortcut = ""
    @State private var badAddress = false

    var body: some View {
        DeskCard(title: L("捷徑鍵"), symbol: "square.grid.3x2.fill") {
            SmallButton(symbol: "plus", label: L("新增捷徑鍵")) { adding = true }
                .popover(isPresented: $adding, arrowEdge: .bottom) { form }
        } content: {
            VStack(alignment: .leading, spacing: 5) {
                if let error = desk.keyError { Text(error).font(.system(size: 11)).foregroundStyle(warning).lineLimit(2) }
                if desk.keys.isEmpty {
                    Text("按 ＋ 加入常用的 App、網址或捷徑，點一下就開啟。").font(.system(size: 12)).foregroundStyle(subdued)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 7)], spacing: 7) {
                            ForEach(desk.keys) { key in
                                Button { desk.press(key) } label: {
                                    VStack(spacing: 4) {
                                        icon(key).frame(width: 32, height: 32)
                                        Text(key.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                    }
                                    .padding(.vertical, 7).padding(.horizontal, 4).frame(maxWidth: .infinity)
                                    .background(well, in: RoundedRectangle(cornerRadius: 11)).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).help(key.title)
                                .contextMenu { Button("移除", role: .destructive) { desk.remove(key) } }
                            }
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: $choosingApp, allowedContentTypes: [.application]) { picked in
            if let url = try? picked.get() { desk.addApp(url) }
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
    }

    @ViewBuilder
    private func icon(_ key: DeskStore.Key) -> some View {
        switch key.kind {
        case .app: Image(nsImage: NSWorkspace.shared.icon(forFile: key.target)).resizable()
        case .web: Image(systemName: "globe").font(.system(size: 21, weight: .medium)).foregroundStyle(accent)
        case .shortcut: Image(systemName: "square.2.layers.3d.fill").font(.system(size: 20, weight: .medium)).foregroundStyle(accent)
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 11) {
            Button("選擇 App…") { adding = false; choosingApp = true }
            HStack {
                TextField("網址，例如 github.com", text: $address).textFieldStyle(.roundedBorder)
                Button("新增") {
                    badAddress = !desk.addWeb(address)
                    if !badAddress { address = "" }
                }
                .disabled(address.isEmpty)
            }
            if badAddress { Text("請輸入完整的網址。").font(.caption).foregroundStyle(.secondary) }
            HStack {
                TextField("「捷徑」App 裡的名稱", text: $shortcut).textFieldStyle(.roundedBorder)
                Button("新增") { desk.addShortcut(shortcut); shortcut = "" }.disabled(shortcut.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("在按鍵上按右鍵可以移除。").font(.caption).foregroundStyle(.secondary)
        }
        .padding(14).frame(width: 290)
    }
}

struct LoadsCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    let size: CGSize
    @State private var loads: [DeskReadings.Load] = []

    var body: some View {
        let count = max(1, Int((size.height - 46) / 25))
        DeskCard(title: L("最耗資源"), symbol: "flame") {
            Text("CPU").font(.system(size: 11)).foregroundStyle(subdued)
        } content: {
            VStack(spacing: 5) {
                ForEach(loads.prefix(count)) { load in
                    HStack(spacing: 8) {
                        Text(load.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 2)
                        if size.width > 250 {
                            Text(Int64(load.memory).formatted(.byteCount(style: .memory))).foregroundStyle(subdued)
                        }
                        Text("\(Int(load.cpu.rounded()))%").foregroundStyle(load.cpu >= 80 ? warning : .white).frame(width: 46, alignment: .trailing)
                    }
                    .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                    .frame(height: 20)
                }
            }
        }
        .help("單一核心為 100%，用到多個核心的程式會超過 100%")
        .task {
            while !Task.isCancelled {
                loads = await DeskReadings.loads()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }
}

struct WorldClockCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var desk: DeskStore
    let now: Date
    let size: CGSize
    @State private var choosing = false

    var body: some View {
        let shown = DeskStore.zones.filter { desk.clocks.contains($0.zone) }
        DeskCard(title: L("世界時鐘"), symbol: "globe.asia.australia") {
            SmallButton(symbol: "slider.horizontal.3", label: L("選擇城市")) { choosing = true }
                .popover(isPresented: $choosing, arrowEdge: .bottom) {
                    LazyVGrid(columns: [GridItem(.fixed(100), alignment: .leading), GridItem(.fixed(100), alignment: .leading)], spacing: 7) {
                        ForEach(DeskStore.zones, id: \.zone) { item in
                            Toggle(localizedName(item.name), isOn: Binding(get: { desk.clocks.contains(item.zone) }, set: { desk.setClock(item.zone, $0) }))
                        }
                    }
                    .padding(14)
                }
        } content: {
            if shown.isEmpty {
                Text("按右上角選擇城市。").font(.system(size: 12)).foregroundStyle(subdued)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: max(1, Int((size.width - 20) / 150))), spacing: 6) {
                        ForEach(shown, id: \.zone) { item in
                            if let zone = TimeZone(identifier: item.zone) { row(localizedName(item.name), zone) }
                        }
                    }
                }
            }
        }
    }

    private func row(_ name: String, _ zone: TimeZone) -> some View {
        var there = Calendar(identifier: .gregorian)
        there.timeZone = zone
        let parts = there.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let here = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
        let a = DateComponents(calendar: Calendar(identifier: .gregorian), year: parts.year, month: parts.month, day: parts.day).date ?? now
        let b = DateComponents(calendar: Calendar(identifier: .gregorian), year: here.year, month: here.month, day: here.day).date ?? now
        let hour = parts.hour ?? 0
        return HStack(spacing: 6) {
            Image(systemName: (6..<18).contains(hour) ? "sun.max.fill" : "moon.fill").font(.system(size: 10)).foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.system(size: 13, weight: .medium))
                if a != b { Text(a > b ? "明天" : "昨天").font(.system(size: 10)).foregroundStyle(subdued) }
            }
            Spacer(minLength: 2)
            Text(String(format: "%02d:%02d", hour, parts.minute ?? 0)).font(.system(size: 19, weight: .medium, design: .rounded).monospacedDigit())
        }
        .lineLimit(1).padding(.horizontal, 9).frame(height: 35).background(well, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
    }
}

struct TimeProgressCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    let now: Date
    let size: CGSize

    static func share(_ unit: Calendar.Component, at now: Date) -> Double {
        Calendar.current.dateInterval(of: unit, for: now).map { now.timeIntervalSince($0.start) / $0.duration } ?? 0
    }

    var body: some View {
        let units: [(String, Calendar.Component)] = [(L("今天"), .day), (L("本週"), .weekOfYear), (L("本月"), .month), (L("今年"), .year)]
        let count = max(2, min(4, Int((size.height - 40) / 22)))
        DeskCard(title: L("時間進度"), symbol: "hourglass") {
        } content: {
            VStack(spacing: 0) {
                ForEach(units.prefix(count), id: \.0) { name, unit in
                    let share = Self.share(unit, at: now)
                    HStack(spacing: 9) {
                        Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(subdued).fixedSize()
                            .frame(width: AppLanguage.isChinese ? nil : 40, alignment: .leading)
                        Bar(share: share)
                        Text("\(Int(share * 100))%").font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit()).frame(width: 38, alignment: .trailing)
                    }
                    .frame(maxHeight: 34)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

struct BatteriesCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    let size: CGSize
    @State private var batteries: [DeskReadings.Battery]?

    var body: some View {
        DeskCard(title: L("裝置電量"), symbol: "battery.75percent") {
        } content: {
            if size.height < 110, let batteries, !batteries.isEmpty {
                // Two plain lines fit where the bars do not.
                VStack(spacing: 3) {
                    ForEach(batteries.sorted { $0.percent < $1.percent }.prefix(2)) { item in
                        HStack(spacing: 4) {
                            Text(item.isMac ? "Mac" : item.name).foregroundStyle(subdued).lineLimit(1)
                            Spacer(minLength: 2)
                            if item.charging { Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(accent) }
                            Text("\(item.percent)%").fontWeight(.semibold).foregroundStyle(item.percent <= 20 && !item.charging ? warning : .white).fixedSize()
                        }
                        .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                    }
                }
            } else if let batteries, batteries.isEmpty {
                Text("沒有會回報電量的裝置。").font(.system(size: 12)).foregroundStyle(subdued)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: max(1, Int((size.width - 20) / 170))), spacing: 6) {
                        ForEach(batteries ?? []) { item in
                            HStack(spacing: 8) {
                                Image(systemName: item.isMac ? "laptopcomputer" : "dot.radiowaves.left.and.right").font(.system(size: 13)).foregroundStyle(accent).frame(width: 20)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                    Bar(share: Double(item.percent) / 100, tint: item.percent <= 20 && !item.charging ? warning : accent)
                                }
                                if item.charging { Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(accent) }
                                Text("\(item.percent)%").font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit()).fixedSize()
                            }
                            .padding(.horizontal, 9).frame(height: 38).background(well, in: RoundedRectangle(cornerRadius: 9))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                batteries = await DeskReadings.batteries()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

struct ForecastCard: View {
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var weather: WeatherStore
    let size: CGSize
    let now: Date
    let choosePlace: () -> Void

    var body: some View {
        // Days that have passed since the last reading are dropped, so the first one is always today.
        let today = Calendar.current.startOfDay(for: now)
        let days = (weather.report?.days ?? []).filter { $0.date >= today }
        DeskCard(title: weather.place?.shownName ?? L("天氣預報"), symbol: "cloud.sun") {
            WeatherSource(report: weather.report)
        } content: {
            if weather.place == nil {
                Button("設定天氣", action: choosePlace).font(.caption)
            } else if days.isEmpty {
                Text(weather.refreshing ? L("正在取得天氣…") : L("目前沒有預報資料。")).font(.system(size: 12)).foregroundStyle(subdued)
            } else if size.width >= 330 {
                HStack(spacing: 5) { ForEach(days) { column($0, isToday: $0.date == today) } }
            } else {
                rows(days, today: today)
            }
        }
    }

    private func column(_ day: WeatherStore.Day, isToday: Bool) -> some View {
        VStack(spacing: size.height < 150 ? 2 : 5) {
            Text(name(day, isToday)).font(.system(size: 12, weight: isToday ? .semibold : .medium)).foregroundStyle(isToday ? .white : subdued).minimumScaleFactor(0.7)
            Image(systemName: day.symbol).font(.system(size: size.height < 150 ? 17 : 21)).foregroundStyle(accent).frame(height: size.height < 150 ? 20 : 27)
            Text("\(Int(day.high.rounded()))°").font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
            Text("\(Int(day.low.rounded()))°").font(.system(size: 13, weight: .medium, design: .rounded).monospacedDigit()).foregroundStyle(subdued)
            if let rain = day.rain, size.height >= 150 { Text("\(rain)%").font(.system(size: 11, design: .rounded).monospacedDigit()).foregroundStyle(rain >= 50 ? accent : subdued) }
        }
        .lineLimit(1).padding(.horizontal, 2).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isToday ? Color.white.opacity(0.14) : well, in: RoundedRectangle(cornerRadius: 10))
        .help(day.summary)
        .accessibilityElement(children: .ignore).accessibilityLabel(describe(day, isToday))
    }

    private func rows(_ days: [WeatherStore.Day], today: Date) -> some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(days) { day in
                    HStack(spacing: 7) {
                        Text(name(day, day.date == today)).font(.system(size: 13, weight: .medium)).frame(width: 40, alignment: .leading)
                        Image(systemName: day.symbol).font(.system(size: 14)).foregroundStyle(accent).frame(width: 22)
                        Spacer(minLength: 0)
                        if let rain = day.rain { Text("\(rain)%").font(.system(size: 11, design: .rounded)).foregroundStyle(subdued) }
                        Text("\(Int(day.low.rounded()))°").foregroundStyle(subdued).frame(width: 30, alignment: .trailing)
                        Text("\(Int(day.high.rounded()))°").fontWeight(.semibold).frame(width: 30, alignment: .trailing)
                    }
                    .font(.system(size: 14, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8).frame(height: 24)
                    .help(day.summary)
                    .accessibilityElement(children: .ignore).accessibilityLabel(describe(day, day.date == today))
                }
            }
        }
    }

    private func name(_ day: WeatherStore.Day, _ isToday: Bool) -> String {
        isToday ? L("今天") : day.date.formatted(.dateTime.weekday(.abbreviated).locale(AppLanguage.locale))
    }

    private func describe(_ day: WeatherStore.Day, _ isToday: Bool) -> String {
        [name(day, isToday), day.summary, L("最高 \(Int(day.high.rounded()))°"), L("最低 \(Int(day.low.rounded()))°"), day.rain.map { L("降雨機率 \($0)%") }]
            .compactMap { $0 }.joined(separator: AppLanguage.comma)
    }
}
