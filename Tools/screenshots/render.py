"""Renders the dashboard with made-up data, for the pictures in Docs/images.

Usage: python3 Tools/screenshots/render.py <output folder> [en]
Reads no account, calendar, reminder or token. System glass cannot be captured off screen, so a plain
translucent fill stands in for it.
"""
import pathlib, shutil, subprocess, sys, os
here = pathlib.Path(__file__).resolve().parent; src = here.parents[1]; out = pathlib.Path(sys.argv[1])
tmp = pathlib.Path(os.environ.get("TMPDIR", "/tmp")) / ("daydeck-snap" + ""); shutil.rmtree(tmp, ignore_errors=True)
shutil.copytree(src / "Sources", tmp); (tmp / "App/Daydeck.swift").unlink(); out.mkdir(parents=True, exist_ok=True)
def sub(f, *pairs):
    p = tmp / f; s = p.read_text()
    for a, b in pairs:
        assert a in s, (f, a); s = s.replace(a, b)
    p.write_text(s)
sub("Services/Notion.swift", ("static func read() -> String? {", "static func read() -> String? { return nil }\n    static func unusedRead() -> String? {"))
sub("Models/DashboardModel.swift",
    ("tasks: [NotionTask] = []", "tasks: [NotionTask] = Fixture.tasks"), ("connected = false\n    @Pub", "connected = true\n    @Pub"),
    ("media: NowPlaying?\n", "media: NowPlaying? = Fixture.live ? Fixture.media : nil\n"), ("agents: [AgentSession] = []", "agents: [AgentSession] = Fixture.live ? Fixture.agents : []"),
    ('if let cache = defaults.data(forKey: "tasks") {', 'if let cache = Data?.none {'), ("updated = defaults.object(forKey: \"tasksUpdated\") as? Date", "updated = Date()"),
    ("func refreshMedia(force: Bool = false) async {", "func refreshMedia(force: Bool = false) async { if Fixture.on { return }"),
    ("func refreshAgents() async {", "func refreshAgents() async { if Fixture.on { return }"))
sub("Models/DashboardModel.swift", ('focusTarget = stored("focusTarget")', 'focusTarget = Fixture.focus; alert = Fixture.alert; focusCount = 2; if Fixture.focus != nil { remaining = 1103 }'),
    ('focusDays = stored("focusDays") ?? [:]', 'focusDays = Dictionary(uniqueKeysWithValues: [75, 0, 120, 50, 25, 100, 50].enumerated().map { (TaskDate.string(Fixture.day(-$0.offset)), $0.element) })'),
    ('focusMinutes = stored("focusMinutes") ?? [:]', 'focusMinutes = ["notion:x": 75]'), ('countdownIDs = stored("countdownTasks") ?? []', 'countdownIDs = Fixture.pins'))
sub("Services/Weather.swift", ("report: Report?\n", "report: Report? = Fixture.weather\n"), ("if place != nil { report =", "place = Fixture.place\n        if false { report ="), ("func refresh(manual: Bool = false) async {", "func refresh(manual: Bool = false) async { if Fixture.on { return }"))
sub("Views/DashboardView.swift", ("calm: Bool { ", "calm: Bool { Fixture.calm || "))
sub("Models/GridLayout.swift", ("defaults.data(forKey: Self.storageKey)", "Data?.none"), ("defaults.data(forKey: Self.earlierKey)", "Fixture.grid"), ('defaults.integer(forKey: "daydeck.page")', "Fixture.page"), ('defaults.bool(forKey: "daydeck.pages.fuller")', "Fixture.old"), ("        current = 0\n        defaults.set(0", "        current = Fixture.page\n        defaults.set(0"))
sub("Services/RemindersStore.swift", ("authorized = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess\n    @", "authorized = true\n    @"),
    ("items: [Item] = []", "items: [Item] = Fixture.reminders"), ("func reload() {", "func reload() { if Fixture.on { return }"))
sub("Services/OptionalTools.swift", ("entries: [Entry] = []", "entries: [Entry] = Fixture.events"),
    ("authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess\n    @", "authorized = true\n    @"),
    ("func refresh() {", "func refresh() { if Fixture.on { return }"))
sub("Services/AIUsage.swift", ("func refresh() async { report = await reader.read(now: Date()) }", "func refresh() async { report = Report(codex: [.init(minutes: 300, used: 62, resets: Date().addingTimeInterval(7200)), .init(minutes: 10080, used: 88, resets: Date().addingTimeInterval(200000))], codexRead: Date(), claude: [.init(minutes: 300, used: 35, resets: Date().addingTimeInterval(9000)), .init(minutes: 10080, used: 22, resets: Date().addingTimeInterval(300000))], claudeRead: Date(), codexTokens: 812_000, claudeTokens: 1_940_000) }"))
sub("Services/DeskTools.swift", ('note = defaults.string(forKey: "daydeck.note") ?? ""', 'note = "週五前把簡報寄給組員\\n\\n想買：檯燈、延長線"'),
    ('guard let result = await LocalServices.run(URL(fileURLWithPath: "/usr/bin/pmset")', 'if await Fixture.on { return [Battery(name: "這台 Mac", percent: 82, charging: true, isMac: true), Battery(name: "滑鼠", percent: 64, charging: false, isMac: false)] }\n        guard let result = await LocalServices.run(URL(fileURLWithPath: "/usr/bin/pmset")'),
    ('checks = load("daydeck.checklist") ?? []', 'checks = [Check(title: "喝八杯水", doneOn: TaskDate.string(Date())), Check(title: "背二十個單字"), Check(title: "運動三十分鐘")]'),
    ('keys = load("daydeck.keys") ?? []', 'keys = [Key(kind: .app, title: "備忘錄", target: "/System/Applications/Notes.app"), Key(kind: .app, title: "行事曆", target: "/System/Applications/Calendar.app"), Key(kind: .web, title: "github.com", target: "https://github.com"), Key(kind: .shortcut, title: "開始工作", target: "x")]'),
    ('guard let result = await LocalServices.run(URL(fileURLWithPath: "/bin/ps")', 'if Fixture.on { return (1...12).map { Load(id: $0, name: "Example App \\($0)", cpu: 140 / Double($0), memory: 4e8 / Double($0)) } }\n        guard let result = await LocalServices.run(URL(fileURLWithPath: "/bin/ps")'))
sub("Services/QuickControls.swift", ("var volume: Double?", "var volume: Double? = 0.6"), ("func refresh() {", "func refresh() { if Fixture.on { return }"))
sub("Views/DashboardView.swift", ("localVideo: LocalVideo?\n", "localVideo: LocalVideo? = Fixture.video ? LocalVideo(title: \"demo.mp4\", player: AVPlayer()) : nil\n"))
sub("Services/PermissionBridge.swift", ("    func start() {", "    func start() { if Fixture.on { return }"))
sub("Views/Theme.swift", ("#available(macOS 26, *)", "#available(macOS 99, *)"))
(tmp / "Fixture.swift").write_text('''
import Foundation
@MainActor enum Fixture {
    static let on = true
    static var page = 0; static var old = false; static var grid: Data?; static var live = true; static var video = false
    static var calm = false; static var focus: FocusTarget?; static var alert: DeckAlert?
    static let pins: Set<String> = ["notion:" + tasks[2].id]
    static let weather = WeatherStore.Report(temperature: 18.4, high: 21, low: 15, rain: 30, summary: "雨", symbol: "cloud.rain.fill", source: "Open-Meteo", fetched: Date(), days: zip(0..., [(21.0, 15.0, 30, "cloud.rain.fill"), (19, 14, 80, "cloud.heavyrain.fill"), (18, 13, 60, "cloud.rain.fill"), (20, 14, 20, "cloud.sun.fill"), (23, 15, 10, "sun.max.fill"), (24, 17, 10, "sun.max.fill"), (22, 16, 40, "cloud.fill")]).map { WeatherStore.Day(date: day($0), high: $1.0, low: $1.1, rain: $1.2, summary: "", symbol: $1.3) })
    static let place = WeatherStore.Place(name: "臺北市", region: "台灣", latitude: 25, longitude: 121.5)
    static func day(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: Calendar.current.startOfDay(for: Date()))! }
    static func task(_ n: String, _ s: String, _ d: Int) -> NotionTask { NotionTask(Name: n, Status: s, due: TaskDate.string(day(d)), url: "https://example.com/" + n, pageID: UUID().uuidString, dueEnd: nil, dueZone: nil) }
    static let tasks = [task("整理讀書會筆記", "In progress", 0), task("回覆實習面試信", "Not started", 0), task("期末報告", "Not started", 5), task("歸還圖書館的書", "Not started", -1), task("訂回家的車票", "Not started", 2)]
    static let reminders = [RemindersStore.Item(id: "r1", title: "買貓飼料", due: day(0).addingTimeInterval(52200), hasTime: true, list: "個人", writable: true), RemindersStore.Item(id: "r2", title: "想看的電影清單", due: nil, list: "購物", writable: true)]
    static let events = [CalendarAgenda.Entry(id: "e1", title: "小組討論", start: Date().addingTimeInterval(5400), allDay: false), CalendarAgenda.Entry(id: "e2", title: "校慶", start: day(2), allDay: true), CalendarAgenda.Entry(id: "e3", title: "資料結構", start: day(2).addingTimeInterval(36000), allDay: false), CalendarAgenda.Entry(id: "e4", title: "和家人吃飯", start: day(4).addingTimeInterval(66600), allDay: false)]
    static let media = try? JSONDecoder().decode(NowPlaying.self, from: Data(#"{"title":"Morning Light","artist":"Demo Artist","playing":true}"#.utf8))
    static let agents = try! JSONDecoder().decode([AgentSession].self, from: Data(#"[{"key":"a","agent":"claude","project":"daydeck","status":"thinking"},{"key":"b","agent":"codex","project":"website","status":"waiting"}]"#.utf8))
}
''')
shutil.copy(here / "Harness.swift", tmp)
english = "en" in sys.argv[2:]
if english:
    words = {"整理讀書會筆記": "Tidy up reading notes", "回覆實習面試信": "Reply about the interview", "期末報告": "Final report", "歸還圖書館的書": "Return library books",
             "訂回家的車票": "Book the train home", "買貓飼料": "Buy cat food", "想看的電影清單": "Films to watch", "小組討論": "Group meeting", "校慶": "Open day", "資料結構": "Data structures",
             "和家人吃飯": "Dinner with family", "喝八杯水": "Drink eight glasses of water", "背二十個單字": "Learn twenty words", "運動三十分鐘": "Exercise for 30 minutes",
             "開始工作": "Start work", 'summary: "雨"': 'summary: "Rain"', "週五前把簡報寄給組員": "Send the slides by Friday", "想買：檯燈、延長線": "To buy: desk lamp, extension cord",
             'name: "這台 Mac"': 'name: "This Mac"', 'name: "滑鼠"': 'name: "Mouse"', 'title: "備忘錄"': 'title: "Notes"', 'title: "行事曆"': 'title: "Calendar"'}
    for name in ["Fixture.swift", "Services/DeskTools.swift"]:
        text = (tmp / name).read_text()
        for chinese, word in words.items(): text = text.replace(chinese, word)
        (tmp / name).write_text(text)
exe = tmp / "snap"
subprocess.run(["xcrun", "swiftc", *os.environ.get("DAYDECK_SWIFT_FLAGS", "").split(), "-swift-version", "5", "-target", os.uname().machine + "-apple-macosx15.0", "-module-cache-path", str(tmp / "mc"), "-Onone", "-o", str(exe), *map(str, tmp.rglob("*.swift"))], check=True)
# A bare program looks for translations beside itself.
for folder in (src / "Resources").glob("*.lproj"): shutil.copytree(folder, tmp / folder.name)
subprocess.run([str(exe), str(out), "-AppleLanguages", "(en)" if english else "(zh-Hant)"], check=True, timeout=90)
