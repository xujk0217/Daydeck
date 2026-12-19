import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct DashboardView: View {
    @StateObject var model = DashboardModel()
    @StateObject var system = SystemMonitor()
    @StateObject var preview = WindowPreview()
    @StateObject var preferences = DashboardPreferences()
    @StateObject var quick = QuickControls()
    @StateObject var reminders = RemindersStore()
    @StateObject var agenda = CalendarAgenda()
    @StateObject var utilityTimer = UtilityTimer()
    @StateObject var mirror = CameraMirror()
    @StateObject var weather = WeatherStore()
    @StateObject var watcher = IdleWatcher()
    @StateObject var usage = AIUsage()
    @StateObject var desk = DeskStore()
    @StateObject var permissions = PermissionBridge()
    @State var showPermissions = false
    @ObservedObject var updater = Updater.shared
    @State var showUpdate = false
    @AppStorage("daydeck.idle.minutes") var idleMinutes = 3
    @State var showWeather = false
    @State var showCountdowns = false
    @State var resizedTiles: [DashboardTile]?
    @State var carried: Carried?
    @State var clipboardText: String?
    @AppStorage("daydeck.tasks.notion") var includeNotion = true
    @AppStorage("daydeck.tasks.reminders") var includeReminders = true
    @State var createReminder = false
    @State var showPanelSettings = false
    @State var showAppearance = false
    @ObservedObject var theme = ThemeStore.shared
    @State var showNotionSettings = false
    @State var showNewTask = false
    @State var dateTask: NotionTask?
    @State var draftDate = Date()
    @State var choosingVideo = false
    @State var localVideo: LocalVideo?
    @State var loadingVideo = false
    @State var videoError = false
    let toggleFullscreen: () -> Void

    struct LocalVideo {
        let title: String
        let player: AVPlayer
    }

    struct Carried {
        let id: DashboardPanel
        let frame: CGRect
        let start: [DashboardTile]
        var offset = CGSize.zero
    }

    var isVideoVisible: Bool { preview.isShowing || localVideo != nil }

    /// Nothing is running and no window is open over the dashboard.
    var restful: Bool {
        model.deadline == nil && model.alert == nil && permissions.waiting.isEmpty && !utilityTimer.running && !isVideoVisible && !mirror.active
            && dateTask == nil
            && ![showPanelSettings, showAppearance, showNotionSettings, showNewTask, showWeather, showCountdowns, showPermissions, showUpdate, choosingVideo].contains(true)
    }
    var calm: Bool { watcher.idle && restful }

    // In four steps. As a single expression this takes the compiler longer than some machines allow.
    private var screen: some View {
        GeometryReader { bounds in
            GlassGroup {
                VStack(spacing: 9) {
                    masthead(calmHeight: bounds.size.height * 0.37)
                    widgetGrid
                }
            }
            .animation(.smooth(duration: 0.7), value: calm)
        }
        .padding(.horizontal, 14)
        .padding(.top, 22)
        .padding(.bottom, 10)
        .background {
            BackdropView(palette: theme.palette)
                .animation(.easeInOut(duration: 0.6), value: theme.palette)
            .ignoresSafeArea()
        }
        .foregroundStyle(.white)
        .overlay {
            if let alert = model.alert {
                AlertOverlay(alert: alert, startNext: { model.dismissAlert(startNext: true) }, dismiss: { model.dismissAlert() })
                    .id(alert.id)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: model.alert)
        .overlay {
            if let request = permissions.waiting.first {
                PermissionOverlay(request: request, more: permissions.waiting.count - 1) { permissions.answer(request.id, $0) }
                    .id(request.id)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: permissions.waiting.map(\.id))
        .preferredColorScheme(.dark)
    }

    private var screenWithSheets: some View {
        screen
        .onChange(of: preview.isShowing) { _, showing in
            if showing {
                localVideo?.player.pause()
                localVideo = nil
            }
        }
        .sheet(isPresented: $showNotionSettings) { notionSettings }
        .sheet(isPresented: $showNewTask) {
            if createReminder {
                NewTaskForm(destination: reminders.currentListTitle ?? L("提醒事項"), submitTitle: L("新增提醒事項")) { name, date in
                    try reminders.create(name: name, date: date)
                }
            } else {
                NewTaskForm(destination: model.database?.title ?? "Notion", submitTitle: L("新增到 Notion")) { name, date in
                    try await model.createTask(name: name, date: date)
                }
            }
        }
        .sheet(isPresented: $showUpdate) { UpdateSheet(updater: updater) }
        .onReceive(NotificationCenter.default.publisher(for: .init("daydeck.update.show"))) { _ in showUpdate = true }
        .sheet(isPresented: $showPermissions) { PermissionSetup(bridge: permissions) }
        .sheet(isPresented: $showCountdowns) {
            CountdownPicker(rows: countdownRows, today: model.today, model: model)
        }
        .onAppear {
            watcher.onSwipe = turn(by:)
            permissions.start()
            utilityTimer.onFinish = { [model] in model.announce(L("時間到"), L("倒數計時結束了。")) }
        }
        .sheet(isPresented: $showPanelSettings) { PanelSettings(layout: preferences, reminders: reminders) }
    }

    private var screenWithReactions: some View {
        screenWithSheets
        .onChange(of: includeReminders) { _, enabled in if enabled { reminders.reload() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if includeReminders { reminders.reload() }
            agenda.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("daydeck.page.show"))) { note in
            if let index = note.object as? Int { turn(to: index) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("daydeck.page.turn"))) { note in
            if let step = note.object as? Int { turn(by: step) }
        }
        .onChange(of: preferences.mode(.video)) { _, mode in
            if mode == .hidden {
                preview.stop()
                localVideo?.player.pause()
                localVideo = nil
            }
        }
        .onChange(of: preferences.mode(.audio)) { _, mode in
            if mode == .hidden { quick.endAwake() }
        }
        .onChange(of: preferences.mode(.camera)) { _, mode in
            if mode == .hidden { mirror.stop() }
        }
        .onChange(of: preferences.mode(.clipboard)) { _, mode in
            if mode == .hidden { clipboardText = nil }
        }
        .onChange(of: preferences.visible(active: panelIsActive).map(\.id)) { previous, shown in
            if previous.contains(.camera), !shown.contains(.camera) { mirror.stop() }
            if previous.contains(.video), !shown.contains(.video) {
                preview.stop()
                localVideo?.player.pause()
                localVideo = nil
            }
        }
    }

    var body: some View {
        screenWithReactions
        .fileImporter(isPresented: $choosingVideo, allowedContentTypes: [.movie]) { picked in
            if let url = try? picked.get() { Task { await openVideo(url) } }
        }
        .alert("無法播放這個影片", isPresented: $videoError) {
            Button("好", role: .cancel) {}
        } message: {
            Text("請選擇 macOS 可播放的影片檔，例如 MP4 或 MOV。")
        }
        .alert("無法分享視窗", isPresented: Binding(get: { preview.error != nil }, set: { if !$0 { preview.dismissError() } })) {
            Button("好", role: .cancel) { preview.dismissError() }
        } message: {
            Text(preview.error ?? "")
        }
        .task {
            while !Task.isCancelled {
                system.sample()
                if preferences.mode(.audio) != .hidden { quick.refresh() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .task {
            while !Task.isCancelled {
                model.tick()
                theme.tick(model.clock)
                utilityTimer.tick()
                watcher.tick(busy: !restful, minutes: idleMinutes)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        .task {
            while !Task.isCancelled {
                await model.refreshMedia()
                try? await Task.sleep(for: .seconds(2.5))
            }
        }
        .task {
            while !Task.isCancelled {
                await model.refreshAgents()
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .task {
            while !Task.isCancelled {
                if includeNotion { await model.refresh() }
                if includeReminders { reminders.reload() }
                agenda.refresh()
                Task { await weather.refresh() }
                Task { await updater.checkDaily() }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    @discardableResult
    func prepare(_ panel: DashboardPanel, always: Bool = false) -> Bool {
        if preferences.mode(panel) == .hidden, let page = preferences.page(showing: panel) {
            turn(to: page)
            return true
        }
        if preferences.mode(panel) == .hidden || always {
            preferences.setMode(always ? .always : .whenActive, for: panel)
        }
        if preferences.mode(panel) == .hidden ||
            !preferences.visible(active: { $0 == panel || panelIsActive($0) }).contains(where: { $0.id == panel }) {
            showPanelSettings = true
            return false
        }
        return true
    }

    func readClipboard() {
        clipboardText = NSPasteboard.general.string(forType: .string).map { String($0.prefix(3000)) } ?? L("目前沒有文字。")
    }

    func panelIsActive(_ section: DashboardPanel) -> Bool {
        switch section {
        case .tasks, .focus, .system, .usage, .history, .note, .checklist, .keys, .loads, .clocks, .progress, .batteries, .forecast: true
        case .video: isVideoVisible
        case .media: model.media != nil && localVideo == nil
        case .agents: !model.agents.isEmpty
        case .audio: model.media != nil || quick.awake
        case .calendar: !agenda.entries.isEmpty || agenda.error != nil
        case .timer: utilityTimer.inUse
        case .clipboard: clipboardText != nil
        case .camera: mirror.active || mirror.starting || mirror.error != nil
        }
    }

    var widgetGrid: some View {
        GeometryReader { bounds in
            let metrics = GridMetrics(cells: preferences.grid.canvas.cells, size: bounds.size, spacing: 8)
            let arranged = preferences.visible(active: panelIsActive)
            // A card may appear or leave during a drag. The half-finished sizes then no longer apply.
            let visible = resizedTiles.flatMap { DashboardGrid.key($0.map(\.id)) == DashboardGrid.key(arranged.map(\.id)) ? $0 : nil } ?? arranged
            let calmFrames = calm ? CalmLayout.frames(visible.map(\.id), in: bounds.size) : [:]
            let tiles = calmFrames.isEmpty ? visible : visible.filter { calmFrames[$0.id] != nil }

            ZStack(alignment: .topLeading) {
                Color.clear
                if tiles.isEmpty {
                    ContentUnavailableView {
                        Label("沒有正在顯示的卡片", systemImage: "square.grid.2x2")
                    } description: {
                        Text("在螢幕布局中加入卡片。")
                    } actions: {
                        Button("螢幕布局") { showPanelSettings = true }
                    }
                }
                if let carried, let slot = tiles.first(where: { $0.id == carried.id }) {
                    let frame = metrics.rect(slot.position)
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(.white.opacity(0.08))
                        .strokeBorder(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
                ForEach(tiles) { tile in
                    let lifted = carried?.id == tile.id
                    let frame = lifted ? carried!.frame.offsetBy(dx: carried!.offset.width, dy: carried!.offset.height)
                        : calmFrames[tile.id] ?? metrics.rect(tile.position)
                    widget(tile.id, size: frame.size)
                        .environment(\.gridCardContent, true)
                        .frame(width: frame.width, height: frame.height)
                        .clipped()
                        .modifier(Card())
                        .contextMenu {
                            Button("從這一頁移除「\(tile.id.title)」", systemImage: "minus.circle") {
                                resizedTiles = nil
                                withAnimation(.snappy(duration: 0.3)) { preferences.setMode(.hidden, for: tile.id) }
                            }
                            Button("螢幕布局", systemImage: "square.grid.2x2") { showPanelSettings = true }
                        }
                        .scaleEffect(lifted ? 1.03 : 1)
                        .shadow(color: .black.opacity(lifted ? 0.45 : 0), radius: 22, y: 10)
                        .offset(x: frame.minX, y: frame.minY)
                        .zIndex(lifted ? 2 : 0)
                }
                if !calm && carried == nil {
                    CornerHandles(tiles: tiles, metrics: metrics, preview: { resizedTiles = $0 }, commit: {
                        preferences.remember($0)
                        resizedTiles = nil
                    }, reset: {
                        resizedTiles = nil
                        preferences.forget(tiles.map(\.id))
                    })
                }
            }
            .frame(width: bounds.size.width, height: bounds.size.height, alignment: .topLeading)
            .background {
                CardMover(frames: Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, metrics.rect($0.position)) }),
                          enabled: !calm && model.alert == nil && permissions.waiting.isEmpty,
                          lifted: { id in lift(id, tiles: tiles, metrics: metrics) },
                          moved: { carry(by: $0, metrics: metrics) }, dropped: drop)
            }
            .animation(.snappy(duration: 0.3), value: tiles)
        }
    }

    func lift(_ id: DashboardPanel, tiles: [DashboardTile], metrics: GridMetrics) {
        guard let tile = tiles.first(where: { $0.id == id }) else { return }
        withAnimation(.snappy(duration: 0.2)) {
            carried = Carried(id: id, frame: metrics.rect(tile.position), start: tiles)
        }
    }

    func carry(by distance: CGSize, metrics: GridMetrics) {
        guard var now = carried, let origin = now.start.first(where: { $0.id == now.id })?.position else { return }
        now.offset = distance
        carried = now
        let step = metrics.offset(distance)
        var target = origin
        target.column = min(max(0, origin.column + step.columns), metrics.cells.columns - origin.span.columns)
        target.row = min(max(0, origin.row + step.rows), metrics.cells.rows - origin.span.rows)
        // Always worked out from the starting layout, so cards that made room go back when the card moves on.
        if let next = preferences.grid.carrying(now.id, to: target, among: now.start) { resizedTiles = next }
    }

    func drop() {
        guard let finished = carried else { return }
        withAnimation(.snappy(duration: 0.3)) { carried = nil }
        if let resizedTiles, resizedTiles != finished.start { preferences.remember(resizedTiles) }
        resizedTiles = nil
    }

    @ViewBuilder
    func widget(_ section: DashboardPanel, size: CGSize) -> some View {
        let shape = CardShape(size)
        switch section {
        case .tasks:
            taskPanel(compact: size.width < 415, short: size.height < 220)
        case .video:
            if preview.isShowing {
                sharedWindowPanel
            } else if let localVideo {
                videoPanel(localVideo)
            } else {
                VStack(spacing: 8) {
                    Text("尚未選擇影片").font(.system(size: 13, weight: .medium)).foregroundStyle(subdued)
                    videoMenu
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(Card())
            }
        case .focus:
            // A roomy card gets the tall arrangement with a clock to match.
            focusPanel(shape: shape == .standard && size.height > 190 ? .portrait : shape, clock: min(84, size.width * 0.19))
        case .system:
            systemPanel(compact: shape == .wide || size.height < 158, narrow: shape == .portrait || size.width < 226,
                        tight: size.height < 100)
        case .agents:
            if size.height < 118 { compactAgents } else { agentPanel(narrow: size.width < 250).frame(maxHeight: .infinity) }
        case .media:
            if shape == .portrait { portraitMediaPanel } else if size.width < 320 { stackedMediaPanel(size) } else { mediaPanel }
        case .audio:
            quickPanel(shape: shape)
        case .calendar:
            AgendaCard(agenda: agenda, size: size, now: model.clock)
        case .timer:
            UtilityTimerCard(timer: utilityTimer, shape: shape)
        case .clipboard:
            ClipboardCard(text: clipboardText, shape: shape, read: readClipboard) { clipboardText = nil }
        case .camera:
            CameraCard(mirror: mirror, shape: shape)
        case .usage:
            AIUsageCard(usage: usage, size: size, now: model.clock)
        case .history:
            FocusHistoryCard(minutes: model.focusDays, today: model.today)
        case .note:
            NoteCard(desk: desk)
        case .checklist:
            ChecklistCard(desk: desk, today: model.today)
        case .keys:
            KeysCard(desk: desk)
        case .loads:
            LoadsCard(size: size)
        case .clocks:
            WorldClockCard(desk: desk, now: model.clock, size: size)
        case .progress:
            TimeProgressCard(now: model.clock, size: size)
        case .batteries:
            BatteriesCard(size: size)
        case .forecast:
            ForecastCard(weather: weather, size: size, now: model.clock) { showWeather = true }
        }
    }

    var notionSettings: some View {
        NotionSettings(model: model)
    }

    func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 31, height: 31)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(subdued)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
