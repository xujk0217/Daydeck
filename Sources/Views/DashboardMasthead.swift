import SwiftUI

extension DashboardView {
    func masthead(calmHeight: CGFloat) -> some View {
        HStack(alignment: calm ? .top : .center, spacing: calm ? 26 : 12) {
            HStack(alignment: calm ? .center : .firstTextBaseline, spacing: calm ? 26 : 11) {
                // Formatted first: Text would replace the locale with the system's and could drop to a 12-hour clock.
                Text(model.clock.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB"))))
                    .font(.system(size: calm ? min(190, calmHeight * 0.9) : 40, weight: calm ? .medium : .semibold, design: .rounded).monospacedDigit())
                    .tracking(calm ? -4 : 0)
                    .fixedSize()
                if calm {
                    calmDetails
                } else {
                    Text(model.clock, format: .dateTime.month(.defaultDigits).day().weekday(.wide).locale(AppLanguage.locale))
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(subdued).fixedSize()
                }
            }
            .frame(maxHeight: calm ? .infinity : nil)
            if !calm { statusStrip }
            Spacer(minLength: 4)
            // Removed rather than faded: glass keeps drawing at zero opacity and would spill past the edge.
            if !calm { HStack(spacing: 8) {
                if preferences.pages.count > 1 {
                    pageMenu.padding(.horizontal, 7).frame(height: 38).modifier(GlassSurface(shape: Capsule()))
                }
                HStack(spacing: 2) {
                    addMenu
                    settingsMenu
                    barButton("arrow.up.left.and.arrow.down.right", L("切換全螢幕"), action: toggleFullscreen)
                }
                .padding(.horizontal, 5).frame(height: 38)
                .modifier(GlassSurface(shape: Capsule()))
            }
            .fixedSize()
            .transition(.opacity) }
        }
        .frame(height: calm ? calmHeight : nil)
        .padding(.horizontal, calm ? 14 : 6)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }

    /// Beside the big clock: only what is worth reading from across the room.
    var calmDetails: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(model.clock, format: .dateTime.month(.defaultDigits).day().weekday(.wide).locale(AppLanguage.locale))
                .font(.system(size: 25, weight: .semibold))
            if let report = weather.report {
                let rain = report.rain.map { AppLanguage.comma + L("降雨機率 \($0)%") } ?? ""
                Label("\(Int(report.temperature.rounded()))° \(report.summary)" + rain + (report.age(at: model.clock).map(AppLanguage.bracketed) ?? ""), systemImage: report.symbol)
            }
            if let next = nextCountdown {
                Label("\(next.name) \(CountdownPicker.label(next.day, today: model.today))", systemImage: "flag.fill")
            }
            if let event = agenda.next(after: model.clock) {
                Label("\(event.start.formatted(date: .omitted, time: .shortened)) \(event.title)", systemImage: "calendar")
            }
        }
        .font(.system(size: 18, weight: .medium)).foregroundStyle(subdued)
        .lineLimit(1)
    }

    var countdownRows: [CountdownPicker.Row] {
        var rows: [CountdownPicker.Row] = []
        if includeNotion {
            rows += model.openTasks.compactMap { task in task.day.map { .init(id: "notion:" + task.id, name: task.Name, day: $0) } }
        }
        if includeReminders {
            rows += reminders.items.compactMap { item in
                item.due.map { .init(id: "reminders:" + item.id, name: item.title, day: Calendar.current.startOfDay(for: $0)) }
            }
        }
        return rows.filter { $0.day >= model.today }.sorted { $0.day < $1.day }
    }

    var nextCountdown: CountdownPicker.Row? {
        guard !model.countdownIDs.isEmpty else { return nil }
        return countdownRows.first { model.countdownIDs.contains($0.id) }
    }

    struct StatusItem: Identifiable {
        let id: String
        let symbol: String
        let text: String
        let label: String
        var action: (() -> Void)?
    }

    /// Most useful first, because a narrow window drops items from the end.
    /// CPU and battery appear only when the system card is hidden.
    var statusItems: [StatusItem] {
        var items: [StatusItem] = []
        if system.microphoneInUse || system.cameraInUse {
            let text = system.cameraInUse ? (system.microphoneInUse ? L("相機、麥克風使用中") : L("相機使用中")) : L("麥克風使用中")
            items.append(.init(id: "air", symbol: system.cameraInUse ? "video.fill" : "mic.fill", text: text, label: text))
        }
        if let release = updater.available {
            items.append(.init(id: "update", symbol: "arrow.down.circle.fill", text: L("有新版"), label: L("有新版 Daydeck \(release.version)")) { showUpdate = true })
        }
        if let report = weather.report {
            let rain = report.rain.map { " · \($0)%" } ?? ""
            items.append(.init(id: "weather", symbol: report.symbol, text: "\(Int(report.temperature.rounded()))°\(rain)\(report.age(at: model.clock).map(AppLanguage.bracketed) ?? "")",
                               label: [weather.place?.shownName, report.summary, "\(Int(report.temperature.rounded()))°", report.rain.map { L("降雨機率 \($0)%") },
                                       report.age(at: model.clock).map { L("\($0) 的資料") }].compactMap { $0 }.joined(separator: ", ")) { showWeather = true })
        } else {
            items.append(.init(id: "weather", symbol: "cloud.sun", text: weather.place == nil ? L("設定天氣") : L("天氣 —"),
                               label: weather.error ?? L("設定天氣")) { showWeather = true })
        }
        if let next = nextCountdown {
            let days = CountdownPicker.label(next.day, today: model.today)
            items.append(.init(id: "countdown", symbol: "flag.fill", text: "\(next.name) \(days)", label: next.name + AppLanguage.comma + days) { showCountdowns = true })
        }
        if let next = agenda.next(after: model.clock) {
            let time = next.start.formatted(date: .omitted, time: .shortened)
            items.append(.init(id: "event", symbol: "calendar", text: "\(time) \(next.title)", label: L("下一個行程 \(time) \(next.title)")))
        }
        if preferences.mode(.system) == .hidden {
            items.append(.init(id: "cpu", symbol: "cpu", text: percentage(system.cpu.last), label: "CPU \(percentage(system.cpu.last))"))
            if let power = system.power {
                items.append(.init(id: "power", symbol: power.connected ? "battery.100percent.bolt" : "battery.75percent",
                                   text: "\(power.percent)%", label: L("電池 \(power.percent)%")))
            }
        }
        if let network = system.network {
            let down = SystemMonitor.rate(network.down), up = SystemMonitor.rate(network.up)
            items.append(.init(id: "down", symbol: "arrow.down", text: down, label: L("下載 \(down)")))
            items.append(.init(id: "up", symbol: "arrow.up", text: up, label: L("上傳 \(up)")))
        }
        return items
    }

    var statusStrip: some View {
        let items = statusItems
        return ViewThatFits(in: .horizontal) {
            ForEach(0..<items.count, id: \.self) { skip in statusCapsule(Array(items.dropLast(skip))) }
        }
        .popover(isPresented: $showWeather, arrowEdge: .bottom) { WeatherPopover(weather: weather) }
    }

    func statusCapsule(_ items: [StatusItem]) -> some View {
        HStack(spacing: 14) {
            ForEach(items) { item in
                if let action = item.action {
                    Button(action: action) { statusLabel(item) }.buttonStyle(.plain)
                        .accessibilityLabel(item.label).help(item.label)
                } else {
                    statusLabel(item).accessibilityElement(children: .ignore).accessibilityLabel(item.label).help(item.label)
                }
            }
        }
        .padding(.horizontal, 14).frame(height: 38)
        .modifier(GlassSurface(shape: Capsule()))
    }

    func statusLabel(_ item: StatusItem) -> some View {
        HStack(spacing: 5) {
            Image(systemName: item.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(item.id == "air" ? warning : accent)
            Text(item.text).font(.system(size: 13, weight: .medium, design: .rounded).monospacedDigit()).lineLimit(1)
                .frame(maxWidth: item.id == "event" || item.id == "countdown" ? 170 : nil)
                .frame(minWidth: item.id == "down" || item.id == "up" ? 60 : nil, alignment: .leading)
        }
        .fixedSize()
        .contentShape(Rectangle())
    }

    func barButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    var pageMenu: some View {
        Menu {
            ForEach(Array(preferences.pages.enumerated()), id: \.element.id) { index, page in
                Toggle(page.name, isOn: Binding(get: { preferences.current == index }, set: { _ in turn(to: index) }))
            }
            Divider()
            Button("下一頁") { turn(by: 1) }
            Button("上一頁") { turn(by: -1) }
            Divider()
            Button("新增或管理頁面…") { showPanelSettings = true }
        } label: {
            Label(preferences.pages[preferences.current].name, systemImage: "rectangle.stack").font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 7).frame(height: 34)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("切換頁面")
    }

    func turn(by step: Int) {
        let count = preferences.pages.count
        if count > 1 { turn(to: (preferences.current + step + count) % count) }
    }

    func turn(to index: Int) {
        guard carried == nil else { return }
        resizedTiles = nil
        withAnimation(.snappy(duration: 0.35)) { preferences.show(index) }
    }

    var videoMenu: some View {
        Menu {
            Button("顯示 Dia 或其他視窗", systemImage: "rectangle.inset.filled") {
                if prepare(.video) { preview.chooseWindow() }
            }
            Button("開啟本機影片", systemImage: "film") {
                if prepare(.video) { choosingVideo = true }
            }
            .disabled(loadingVideo)
            if preview.isShowing {
                Button("停止分享", systemImage: "stop.fill") { preview.stop() }
            }
        } label: {
            Label("影片", systemImage: "film").font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 7).frame(height: 34)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    /// Puts something on screen. Settings and page switching live elsewhere.
    var addMenu: some View {
        Menu {
            Section("播放與鏡像") {
                Button("本機影片…", systemImage: "film") { if prepare(.video) { choosingVideo = true } }.disabled(loadingVideo)
                Button("Dia 或其他視窗…", systemImage: "rectangle.inset.filled") { if prepare(.video) { preview.chooseWindow() } }
                Button(mirror.active ? "關閉相機鏡像" : "相機鏡像", systemImage: "video") {
                    if mirror.active { mirror.stop() }
                    else if prepare(.camera) { Task { await mirror.start() } }
                }
            }
            let missing = DashboardPanel.allCases.filter { preferences.mode($0) == .hidden && $0 != .video && $0 != .camera }
            if !missing.isEmpty {
                Section("加入「\(preferences.pages[preferences.current].name)」") {
                    ForEach(missing) { panel in Button(panel.title, systemImage: panel.symbol) { addCard(panel) } }
                }
            }
        } label: { barIcon("plus") }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("加入影片或卡片").accessibilityLabel("加入")
    }

    var settingsMenu: some View {
        Menu {
            Button("螢幕布局", systemImage: "square.grid.2x2") { showPanelSettings = true }
            Button("外觀", systemImage: "paintpalette") { showAppearance = true }
            Divider()
            Button("天氣地點", systemImage: "cloud.sun") { showWeather = true }
            Button("重要日期倒數", systemImage: "flag") { showCountdowns = true }
            Button("Notion 連線", systemImage: "link") { showNotionSettings = true }
            Button("Claude Code 權限請求", systemImage: "hand.raised") { showPermissions = true }
            Divider()
            Button("檢查更新…", systemImage: "arrow.down.circle") { showUpdate = true }
        } label: { barIcon("gearshape") }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("設定").accessibilityLabel("設定")
        .popover(isPresented: $showAppearance, arrowEdge: .bottom) { AppearancePicker() }
    }

    func barIcon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 32).contentShape(Rectangle())
    }

    func addCard(_ panel: DashboardPanel) {
        resizedTiles = nil
        withAnimation(.snappy(duration: 0.3)) { preferences.setMode(.always, for: panel) }
        // No room even at the smallest sizes: the layout editor shows why.
        if preferences.mode(panel) == .hidden { showPanelSettings = true }
    }
}
