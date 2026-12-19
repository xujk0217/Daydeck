import Foundation
import Combine

enum PanelVisibility: String, Codable, CaseIterable, Identifiable {
    case always, whenActive, hidden
    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: L("一直顯示")
        case .whenActive: L("使用時顯示")
        case .hidden: L("隱藏")
        }
    }
}

struct GridSpan: Codable, Equatable, Hashable {
    var columns: Int
    var rows: Int
    var area: Int { columns * rows }
    var label: String { "\(columns) × \(rows)" }
}

struct GridPlacement: Codable, Equatable, Hashable {
    var column: Int
    var row: Int
    var span: GridSpan

    func overlaps(_ other: GridPlacement) -> Bool {
        column < other.column + other.span.columns && other.column < column + span.columns
            && row < other.row + other.span.rows && other.row < row + span.rows
    }

    func fits(_ grid: GridSpan) -> Bool {
        column >= 0 && row >= 0 && column + span.columns <= grid.columns && row + span.rows <= grid.rows
    }
}

struct GridCanvas: Codable, Equatable {
    var width = 960
    var height = 540

    var cells: GridSpan {
        // Reserve approximately 90 points for the title, menu, and outer gutters.
        GridSpan(columns: max(6, width / 60), rows: max(4, (height - 90) / 45))
    }

    static let presets = [
        Self(width: 800, height: 480), Self(width: 960, height: 540),
        Self(width: 1280, height: 720), Self(width: 1920, height: 1080)
    ]
}

enum DashboardPanel: String, Codable, CaseIterable, Identifiable {
    case tasks, video, focus, system, agents, media, audio, calendar, timer, clipboard, camera,
         usage, history, note, checklist, keys, loads, clocks, progress, batteries, forecast
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tasks: L("任務")
        case .video: L("影片")
        case .focus: L("番茄鐘")
        case .system: L("電腦狀態")
        case .agents: "Agent"
        case .media: L("媒體遙控")
        case .audio: L("音量與螢幕")
        case .calendar: L("行事曆")
        case .timer: L("倒數與碼錶")
        case .clipboard: L("剪貼簿")
        case .camera: L("相機鏡像")
        case .usage: L("AI 用量")
        case .history: L("專注紀錄")
        case .note: L("便條")
        case .checklist: L("每日清單")
        case .keys: L("捷徑鍵")
        case .loads: L("最耗資源")
        case .clocks: L("世界時鐘")
        case .progress: L("時間進度")
        case .batteries: L("裝置電量")
        case .forecast: L("天氣預報")
        }
    }

    var symbol: String {
        switch self {
        case .tasks: "checklist"
        case .video: "film"
        case .focus: "timer"
        case .system: "gauge.medium"
        case .agents: "waveform.path"
        case .media: "music.note"
        case .audio: "speaker.wave.2"
        case .calendar: "calendar"
        case .timer: "stopwatch"
        case .clipboard: "list.clipboard"
        case .camera: "video"
        case .usage: "chart.bar.fill"
        case .history: "chart.bar.xaxis"
        case .note: "note.text"
        case .checklist: "checkmark.circle"
        case .keys: "square.grid.3x2.fill"
        case .loads: "flame"
        case .clocks: "globe.asia.australia"
        case .progress: "hourglass"
        case .batteries: "battery.75percent"
        case .forecast: "cloud.sun"
        }
    }

    var detail: String {
        switch self {
        case .tasks: L("Notion 和 Apple 提醒事項")
        case .video: L("本機影片、Dia 或其他視窗")
        case .focus: L("25 分鐘專注與休息")
        case .system: L("CPU、記憶體、磁碟、電池")
        case .agents: L("Codex 和 Claude Code 工作")
        case .media: L("播放、暫停和換曲")
        case .audio: L("控制目前輸出音量、靜音及螢幕常亮")
        case .calendar: L("接下來七天的行程")
        case .timer: L("自訂分鐘倒數和碼錶")
        case .clipboard: L("按一下預覽目前的剪貼簿文字")
        case .camera: L("即時預覽前方相機")
        case .usage: L("Codex 額度、重置時間和今日 token")
        case .history: L("最近七天的專注分鐘數")
        case .note: L("隨手記，自動儲存")
        case .checklist: L("每天重新開始的待辦")
        case .keys: L("一鍵開啟 App、網址或捷徑")
        case .loads: L("目前最耗 CPU 的程式")
        case .clocks: L("其他城市的時間")
        case .progress: L("今天、本週、本月和今年過了多少")
        case .batteries: L("Mac、滑鼠、鍵盤和耳機的電量")
        case .forecast: L("今天起七天的天氣")
        }
    }

    var minimum: GridSpan {
        switch self {
        case .tasks: .init(columns: 5, rows: 4)
        case .video: .init(columns: 4, rows: 3)
        case .focus, .system, .media, .audio, .timer, .clipboard: .init(columns: 3, rows: 2)
        case .calendar: .init(columns: 4, rows: 3)
        case .agents: .init(columns: 3, rows: 2)
        case .camera: .init(columns: 4, rows: 4)
        case .usage, .history, .loads, .forecast: .init(columns: 4, rows: 3)
        case .checklist: .init(columns: 3, rows: 3)
        case .note, .keys, .clocks, .progress, .batteries: .init(columns: 3, rows: 2)
        }
    }

    var supportsActivity: Bool {
        self == .video || self == .agents || self == .media || self == .audio || self == .timer
            || self == .calendar || self == .clipboard || self == .camera
    }

    var allowedVisibility: [PanelVisibility] { supportsActivity ? PanelVisibility.allCases : [.always, .hidden] }

    var presets: [GridSpan] {
        if self == .camera { return [minimum, .init(columns: 6, rows: 6), .init(columns: 8, rows: 8)] }
        return [minimum, .init(columns: minimum.columns + 2, rows: minimum.rows),
                .init(columns: minimum.columns + 4, rows: minimum.rows + 2),
                .init(columns: max(4, minimum.columns), rows: max(6, minimum.rows))]
    }

    func valid(_ span: GridSpan) -> Bool {
        span.columns >= minimum.columns && span.rows >= minimum.rows
            && (self != .camera || span.columns == span.rows)
    }
}

struct DashboardTile: Codable, Equatable, Identifiable {
    let id: DashboardPanel
    var position: GridPlacement
    var visibility: PanelVisibility
    var expands: Bool?

    var canExpand: Bool { expands ?? true }
}

struct DashboardGrid: Codable, Equatable {
    var canvas = GridCanvas()
    var compactActive = true
    /// The layout with every enabled card on screen at once. Enabled cards never overlap here.
    var tiles: [DashboardTile] = Self.defaults
    /// Sizes dragged on the dashboard, remembered for each combination of visible cards.
    var arrangements: [String: [DashboardTile]]?

    private static let defaults: [DashboardTile] = [
        tile(.tasks, 0, 0, 8, 10, .always),
        tile(.focus, 8, 0, 4, 2, .always),
        tile(.system, 12, 0, 4, 2, .always),
        tile(.video, 8, 2, 8, 4, .whenActive),
        tile(.agents, 8, 6, 4, 2, .whenActive),
        tile(.media, 12, 6, 4, 2, .whenActive),
        tile(.audio, 8, 8, 8, 2, .always)
    ]

    private static func tile(_ panel: DashboardPanel, _ x: Int, _ y: Int, _ w: Int, _ h: Int,
                             _ visibility: PanelVisibility) -> DashboardTile {
        DashboardTile(id: panel, position: GridPlacement(column: x, row: y, span: GridSpan(columns: w, rows: h)),
                      visibility: visibility)
    }

    var enabled: [DashboardTile] { tiles.filter { $0.visibility != .hidden } }
    var reserved: Int { enabled.reduce(0) { $0 + $1.position.span.area } }

    func tile(_ id: DashboardPanel) -> DashboardTile? { tiles.first { $0.id == id } }

    func canPlace(_ id: DashboardPanel, _ frame: GridPlacement) -> Bool {
        id.valid(frame.span) && frame.fits(canvas.cells)
            && !enabled.contains { $0.id != id && $0.position.overlaps(frame) }
    }

    static func firstFree(_ span: GridSpan, within grid: GridSpan, occupied: [GridPlacement]) -> GridPlacement? {
        guard grid.rows >= span.rows, grid.columns >= span.columns else { return nil }
        for row in 0...(grid.rows - span.rows) {
            for column in 0...(grid.columns - span.columns) {
                let position = GridPlacement(column: column, row: row, span: span)
                if !occupied.contains(where: position.overlaps) { return position }
            }
        }
        return nil
    }

    static func packed(_ tiles: [DashboardTile], on canvas: GridCanvas) -> [DashboardTile]? {
        // Keep the reading order when it fits. Otherwise place the largest cards first, which packs tighter.
        pack(tiles.sorted { ($0.position.row, $0.position.column) < ($1.position.row, $1.position.column) }, on: canvas)
            ?? pack(tiles.sorted { ($0.position.span.rows, $0.position.span.area) > ($1.position.span.rows, $1.position.span.area) }, on: canvas)
    }

    private static func pack(_ ordered: [DashboardTile], on canvas: GridCanvas) -> [DashboardTile]? {
        var placed: [DashboardTile] = []
        for var tile in ordered {
            guard let position = firstFree(tile.position.span, within: canvas.cells, occupied: placed.map(\.position))
            else { return nil }
            tile.position = position
            placed.append(tile)
        }
        return placed
    }

    static func key(_ ids: [DashboardPanel]) -> String { ids.map(\.rawValue).sorted().joined(separator: ",") }

    func arrange(active: (DashboardPanel) -> Bool) -> [DashboardTile] {
        var shown = enabled.filter { $0.visibility == .always || active($0.id) }
        if let saved = arrangements?[Self.key(shown.map(\.id))], Self.isSound(saved, in: canvas.cells) {
            for index in shown.indices {
                if let position = saved.first(where: { $0.id == shown[index].id })?.position { shown[index].position = position }
            }
            return shown
        }
        if let related = related(to: shown) { return related }
        // Every card already has its own place, so hidden cards only leave room for the others to grow.
        if compactActive { Self.fill(&shown, in: canvas.cells) }
        return shown
    }

    /// For a combination that was never adjusted: start from the most similar one that was, so cards stay where the user
    /// left them when another appears or goes away. Nil when the full layout is at least as close.
    private func related(to shown: [DashboardTile]) -> [DashboardTile]? {
        let ids = Set(shown.map(\.id))
        func distance(_ tiles: [DashboardTile]) -> Int { ids.symmetricDifference(tiles.map(\.id)).count }
        let saved = (arrangements ?? [:]).sorted { $0.key < $1.key }.map(\.value).filter { Self.isSound($0, in: canvas.cells) }
        guard let closest = saved.min(by: { distance($0) < distance($1) }), distance(closest) <= distance(enabled) else { return nil }
        var placed: [DashboardTile] = []
        for var tile in shown {
            guard let position = closest.first(where: { $0.id == tile.id })?.position else { continue }
            tile.position = position
            placed.append(tile)
        }
        for tile in shown where !closest.contains(where: { $0.id == tile.id }) {
            guard let next = Self.placing(tile, at: tile.position, among: placed, in: canvas.cells) else { return nil }
            placed = next
        }
        // Only a card that left frees space. Gaps the user made on purpose stay.
        if compactActive && closest.contains(where: { !ids.contains($0.id) }) {
            Self.fill(&placed, in: canvas.cells)
        }
        return placed
    }

    static func isSound(_ tiles: [DashboardTile], in cells: GridSpan) -> Bool {
        tiles.indices.allSatisfy { index in
            let tile = tiles[index]
            return tile.id.valid(tile.position.span) && tile.position.fits(cells)
                && !tiles[(index + 1)...].contains { $0.position.overlaps(tile.position) }
        }
    }

    /// Lists gain the most from extra room, so tasks and the calendar grow first. Then the two core cards, then the rest.
    private static func fill(_ tiles: inout [DashboardTile], in cells: GridSpan) {
        let lists: Set<DashboardPanel> = [.tasks, .calendar], core: Set<DashboardPanel> = [.focus, .system]
        fillGaps(&tiles, in: cells) { lists.contains($0) }
        fillGaps(&tiles, in: cells) { core.contains($0) }
        fillGaps(&tiles, in: cells) { _ in true }
    }

    /// Finds a place for a card: its own spot, a smaller empty spot, or half of the largest card that can be split.
    /// As a last resort every card shrinks to its minimum and the layout grows again.
    mutating func insert(_ tile: DashboardTile) -> Bool {
        tiles.removeAll { $0.id == tile.id }
        var tile = tile
        if let slot = Self.slot(for: tile, in: canvas.cells, occupied: enabled.map(\.position)) {
            tile.position = slot
            tiles.append(tile)
            return true
        }
        let need = tile.id.minimum
        for host in enabled.sorted(by: { $0.position.span.area > $1.position.span.area }) {
            guard let index = tiles.firstIndex(where: { $0.id == host.id }) else { continue }
            let old = host.position
            let options: [(GridSpan, GridPlacement)] = [
                (GridSpan(columns: old.span.columns, rows: old.span.rows - need.rows),
                 GridPlacement(column: old.column, row: old.row + old.span.rows - need.rows, span: GridSpan(columns: old.span.columns, rows: need.rows))),
                (GridSpan(columns: old.span.columns - need.columns, rows: old.span.rows),
                 GridPlacement(column: old.column + old.span.columns - need.columns, row: old.row, span: GridSpan(columns: need.columns, rows: old.span.rows)))
            ]
            for (rest, place) in options where host.id.valid(rest) {
                var place = place
                guard place.span.columns >= need.columns, place.span.rows >= need.rows else { continue }
                if tile.id == .camera { place.span = need }
                tiles[index].position.span = rest
                tile.position = place
                tiles.append(tile)
                return true
            }
        }
        let smallest = (enabled + [tile]).map { item -> DashboardTile in
            var item = item
            item.position.span = item.id.minimum
            return item
        }
        guard var packed = Self.packed(smallest, on: canvas) else { return false }
        Self.fill(&packed, in: canvas.cells)
        tiles = tiles.filter { $0.visibility == .hidden } + packed
        return true
    }

    /// Older layouts let cards that appear on demand share space. Gives each one its own place.
    func normalized() -> DashboardGrid {
        guard !Self.isSound(enabled, in: canvas.cells) else { return self }
        var next = self
        next.arrangements = nil
        next.tiles = tiles.filter { $0.visibility == .hidden }
        var waiting: [DashboardTile] = []
        for tile in enabled.filter({ $0.visibility == .always }) + enabled.filter({ $0.visibility == .whenActive }) {
            if next.canPlace(tile.id, tile.position) { next.tiles.append(tile) } else { waiting.append(tile) }
        }
        for tile in waiting where !next.insert(tile) {
            var tile = tile
            tile.visibility = .hidden
            next.tiles.append(tile)
        }
        if compactActive {
            var shown = next.enabled
            Self.fill(&shown, in: canvas.cells)
            next.tiles = next.tiles.filter { $0.visibility == .hidden } + shown
        }
        return next
    }

    /// Moves a card in the full layout. Cards in the way swap with it, slide to the side it came from, or find a new spot.
    func moving(_ id: DashboardPanel, to target: GridPlacement) -> DashboardGrid? {
        guard let mover = tile(id), id.valid(target.span), target.fits(canvas.cells) else { return nil }
        func placing(_ changes: [DashboardPanel: GridPlacement]) -> DashboardGrid? {
            var next = self
            for index in next.tiles.indices { if let place = changes[next.tiles[index].id] { next.tiles[index].position = place } }
            return Self.isSound(next.enabled, in: canvas.cells) ? next : nil
        }
        if let next = placing([id: target]) { return next }
        let blocked = enabled.filter { $0.id != id && $0.position.overlaps(target) }
        if blocked.count == 1, let next = placing([id: blocked[0].position, blocked[0].id: mover.position]) { return next }
        for (x, y) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
            var changes = [id: target]
            for tile in blocked {
                var place = tile.position
                place.column += x * target.span.columns
                place.row += y * target.span.rows
                changes[tile.id] = place
            }
            if let next = placing(changes) { return next }
        }
        var next = self
        next.tiles.removeAll { tile in tile.id == id || blocked.contains { $0.id == tile.id } }
        var moved = mover
        moved.position = target
        next.tiles.append(moved)
        for tile in blocked {
            guard let slot = Self.slot(for: tile, in: canvas.cells, occupied: next.enabled.map(\.position)) else { return nil }
            var tile = tile
            tile.position = slot
            next.tiles.append(tile)
        }
        return Self.isSound(next.enabled, in: canvas.cells) ? next : nil
    }

    /// Puts a card at `target` and changes only the cards it lands on: each is trimmed on the covered side,
    /// or moved to a free spot when too little of it is left. Returns nil when one of them has nowhere to go.
    static func placing(_ tile: DashboardTile, at target: GridPlacement, among tiles: [DashboardTile], in cells: GridSpan) -> [DashboardTile]? {
        guard tile.id.valid(target.span), target.fits(cells) else { return nil }
        var moved = tile
        moved.position = target
        var settled = [moved] + tiles.filter { $0.id != tile.id && !$0.position.overlaps(target) }
        var homeless: [DashboardTile] = []
        for var other in tiles where other.id != tile.id && other.position.overlaps(target) {
            if let rest = remainder(of: other, outside: target) {
                other.position = rest
                settled.append(other)
            } else {
                homeless.append(other)
            }
        }
        for var other in homeless {
            guard let slot = slot(for: other, in: cells, occupied: settled.map(\.position)) else { return nil }
            other.position = slot
            settled.append(other)
        }
        // Keep the original order, so views keep their identity while dragging.
        let order = tiles.contains { $0.id == tile.id } ? tiles.map(\.id) : tiles.map(\.id) + [tile.id]
        return order.compactMap { id in settled.first { $0.id == id } }
    }

    /// Where the visible cards go while one of them is carried to `target`. Nil until it clearly covers another card,
    /// so cards do not jump aside at the first touch, or when there is no room.
    func carrying(_ id: DashboardPanel, to target: GridPlacement, among shown: [DashboardTile]) -> [DashboardTile]? {
        guard let tile = shown.first(where: { $0.id == id }) else { return nil }
        let covered = shown.filter { $0.id != id && $0.position.overlaps(target) }
        func share(_ other: GridPlacement) -> Double {
            let width = min(other.column + other.span.columns, target.column + target.span.columns) - max(other.column, target.column)
            let height = min(other.row + other.span.rows, target.row + target.span.rows) - max(other.row, target.row)
            return Double(width * height) / Double(min(other.span.area, target.span.area))
        }
        guard covered.isEmpty || covered.contains(where: { share($0.position) >= 0.35 }) else { return nil }
        var visible = self
        visible.tiles = shown
        guard let next = visible.moving(id, to: target)?.tiles ?? Self.placing(tile, at: target, among: shown, in: canvas.cells) else { return nil }
        return shown.compactMap { old in next.first { $0.id == old.id } }
    }

    private static func remainder(of tile: DashboardTile, outside cover: GridPlacement) -> GridPlacement? {
        let old = tile.position
        let right = old.column + old.span.columns, bottom = old.row + old.span.rows
        let coverRight = cover.column + cover.span.columns, coverBottom = cover.row + cover.span.rows
        func part(_ column: Int, _ row: Int, _ columns: Int, _ rows: Int) -> GridPlacement? {
            let side = min(columns, rows)
            let span = tile.id == .camera ? GridSpan(columns: side, rows: side) : GridSpan(columns: columns, rows: rows)
            return tile.id.valid(span) ? GridPlacement(column: column, row: row, span: span) : nil
        }
        return [part(old.column, old.row, cover.column - old.column, old.span.rows),
                part(coverRight, old.row, right - coverRight, old.span.rows),
                part(old.column, old.row, old.span.columns, cover.row - old.row),
                part(old.column, coverBottom, old.span.columns, bottom - coverBottom)]
            .compactMap { $0 }.max { $0.span.area < $1.span.area }
    }

    enum Corner: CaseIterable { case topLeft, topRight, bottomLeft, bottomRight
        var leading: Bool { self == .topLeft || self == .bottomLeft }
        var top: Bool { self == .topLeft || self == .topRight }
    }

    /// Drags one corner of one card by whole cells. The opposite corner stays put.
    /// Stops at the closest size that still leaves room for every other card.
    static func dragging(_ id: DashboardPanel, _ corner: Corner, columns: Int, rows: Int,
                         in tiles: [DashboardTile], cells: GridSpan) -> [DashboardTile] {
        guard let tile = tiles.first(where: { $0.id == id }) else { return tiles }
        let old = tile.position
        let right = old.column + old.span.columns, bottom = old.row + old.span.rows
        func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int { min(max(value, low), max(low, high)) }
        var width = clamp(old.span.columns + (corner.leading ? -columns : columns), id.minimum.columns, corner.leading ? right : cells.columns - old.column)
        var height = clamp(old.span.rows + (corner.top ? -rows : rows), id.minimum.rows, corner.top ? bottom : cells.rows - old.row)
        if id == .camera {
            let side = min(abs(width - old.span.columns) >= abs(height - old.span.rows) ? width : height,
                           corner.leading ? right : cells.columns - old.column, corner.top ? bottom : cells.rows - old.row)
            (width, height) = (side, side)
        }
        while width != old.span.columns || height != old.span.rows {
            let target = GridPlacement(column: corner.leading ? right - width : old.column, row: corner.top ? bottom - height : old.row,
                                       span: GridSpan(columns: width, rows: height))
            if let next = placing(tile, at: target, among: tiles, in: cells) { return next }
            let wide = old.span.columns - width, tall = old.span.rows - height
            if id == .camera { width += wide.signum(); height += tall.signum() }
            else if abs(wide) >= abs(tall) { width += wide.signum() } else { height += tall.signum() }
        }
        return tiles
    }

    /// Reaches a typed size from whichever corner gets closest to it.
    static func resizing(_ id: DashboardPanel, to span: GridSpan, tiles: [DashboardTile], in cells: GridSpan) -> [DashboardTile] {
        guard let old = tiles.first(where: { $0.id == id })?.position.span else { return tiles }
        func missed(_ result: [DashboardTile]) -> Int {
            let got = result.first { $0.id == id }!.position.span
            return abs(got.columns - span.columns) + abs(got.rows - span.rows)
        }
        let wide = span.columns - old.columns, tall = span.rows - old.rows
        return [Corner.bottomRight, .bottomLeft, .topRight, .topLeft].map {
            dragging(id, $0, columns: $0.leading ? -wide : wide, rows: $0.top ? -tall : tall, in: tiles, cells: cells)
        }.min { missed($0) < missed($1) }!
    }

    private static func slot(for tile: DashboardTile, in limits: GridSpan, occupied: [GridPlacement]) -> GridPlacement? {
        let preferred = tile.position
        if preferred.fits(limits), !occupied.contains(where: preferred.overlaps) { return preferred }
        let minimum = tile.id.minimum
        let maxColumns = min(preferred.span.columns, limits.columns)
        let maxRows = min(preferred.span.rows, limits.rows)
        guard maxColumns >= minimum.columns, maxRows >= minimum.rows else { return nil }
        let sizes = (minimum.columns...maxColumns).flatMap { columns in
            (minimum.rows...maxRows).map { GridSpan(columns: columns, rows: $0) }
        }
        .filter(tile.id.valid)
        .sorted { ($0.area, $0.columns) > ($1.area, $1.columns) }
        return sizes.lazy.compactMap { firstFree($0, within: limits, occupied: occupied) }.first
    }

    private static func fillGaps(_ tiles: inout [DashboardTile], in cells: GridSpan, where included: (DashboardPanel) -> Bool) {
        var grew = true
        while grew {
            grew = false
            for index in tiles.indices where tiles[index].canExpand && included(tiles[index].id) {
                let tile = tiles[index]
                let original = tile.position
                let occupied = tiles.indices.filter { $0 != index }.map { tiles[$0].position }
                let directions = tile.id == .camera ? [(0, 0, 1, 1), (-1, 0, 1, 1), (0, -1, 1, 1), (-1, -1, 1, 1)]
                    : [(0, 0, 0, 1), (0, 0, 1, 0), (0, -1, 0, 1), (-1, 0, 1, 0)]
                let candidates = directions.map { x, y, width, height in
                    GridPlacement(column: original.column + x, row: original.row + y,
                                  span: GridSpan(columns: original.span.columns + width,
                                                 rows: original.span.rows + height))
                }
                if let added = candidates.first(where: { $0.fits(cells) && !occupied.contains(where: $0.overlaps) }) {
                    tiles[index].position = added
                    grew = true
                }
            }
        }
    }
}

struct DashboardPage: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var grid: DashboardGrid
}

/// Ready-made pages. Each is an ordinary layout afterwards, free to change.
enum PageTemplate: String, CaseIterable, Identifiable {
    case home, focus, coding, today, control, theatre, blank
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: L("主頁")
        case .focus: L("專注")
        case .coding: L("AI 工作")
        case .today: L("今日")
        case .control: L("控制台")
        case .theatre: L("影音")
        case .blank: L("空白頁")
        }
    }

    private var cards: [(DashboardPanel, Int, Int, Int, Int)] {
        switch self {
        case .home: [(.tasks, 0, 0, 6, 10), (.focus, 6, 0, 4, 2), (.system, 10, 0, 3, 2), (.batteries, 13, 0, 3, 2), (.usage, 6, 2, 5, 4),
                     (.agents, 11, 2, 5, 2), (.media, 11, 4, 5, 2), (.calendar, 6, 6, 5, 4), (.progress, 11, 6, 5, 2), (.audio, 11, 8, 5, 2)]
        case .theatre: [(.video, 0, 0, 10, 7), (.media, 0, 7, 5, 3), (.audio, 5, 7, 5, 3), (.tasks, 10, 0, 6, 6), (.focus, 10, 6, 6, 2), (.system, 10, 8, 6, 2)]
        case .focus: [(.focus, 0, 0, 5, 6), (.tasks, 5, 0, 7, 10), (.history, 0, 6, 5, 4), (.note, 12, 0, 4, 6), (.progress, 12, 6, 4, 4)]
        case .coding: [(.usage, 0, 0, 5, 6), (.agents, 5, 0, 6, 6), (.loads, 11, 0, 5, 6), (.system, 0, 6, 5, 4), (.timer, 5, 6, 6, 4), (.media, 11, 6, 5, 4)]
        case .today: [(.calendar, 0, 0, 8, 6), (.checklist, 8, 0, 4, 6), (.note, 12, 0, 4, 6), (.clocks, 0, 6, 4, 4), (.forecast, 4, 6, 8, 4), (.batteries, 12, 6, 4, 4)]
        case .control: [(.keys, 0, 0, 10, 6), (.media, 10, 0, 6, 3), (.audio, 10, 3, 6, 3), (.batteries, 0, 6, 5, 4), (.system, 5, 6, 5, 4), (.clipboard, 10, 6, 6, 4)]
        case .blank: []
        }
    }

    func page(on canvas: GridCanvas) -> DashboardPage {
        var grid = DashboardGrid()
        grid.canvas = canvas
        grid.tiles = cards.map { id, column, row, columns, rows in
            DashboardTile(id: id, position: GridPlacement(column: column, row: row, span: GridSpan(columns: columns, rows: rows)), visibility: .always)
        }
        return DashboardPage(name: title, grid: grid.normalized())
    }
}

@MainActor
final class DashboardPreferences: ObservableObject {
    private static let storageKey = "daydeck.pages.v1"
    /// The single layout from before pages existed. Read once and left as it was.
    private static let earlierKey = "daydeck.grid.v2"
    @Published private(set) var pages: [DashboardPage]
    @Published private(set) var current: Int
    @Published private(set) var error: String?

    /// The layout of the page on screen.
    var grid: DashboardGrid { pages[current].grid }

    init() {
        let defaults = UserDefaults.standard
        if var saved = defaults.data(forKey: Self.storageKey).flatMap({ try? JSONDecoder().decode([DashboardPage].self, from: $0) }), !saved.isEmpty {
            for index in saved.indices { saved[index].grid = saved[index].grid.normalized() }
            pages = saved
        } else {
            let first = (defaults.data(forKey: Self.earlierKey)
                .flatMap { try? JSONDecoder().decode(DashboardGrid.self, from: $0) } ?? DashboardGrid()).normalized()
            let home = defaults.data(forKey: Self.earlierKey) == nil ? PageTemplate.home.page(on: first.canvas) : DashboardPage(name: L("主頁"), grid: first)
            pages = [home]
                + [PageTemplate.focus, .coding, .today, .control].map { $0.page(on: first.canvas) }
        }
        current = 0
        current = min(max(0, defaults.integer(forKey: "daydeck.page")), pages.count - 1)
        addForecast()
        guard !defaults.bool(forKey: "daydeck.pages.fuller") else { return }
        // Once: a fuller first page and a page for video. The layout used so far moves to the end, unchanged.
        defaults.set(true, forKey: "daydeck.pages.fuller")
        let canvas = pages[0].grid.canvas
        let home = PageTemplate.home.page(on: canvas)
        if pages[0].grid != home.grid {
            var old = pages.removeFirst()
            if old.name == home.name { old.name = L("原本的主頁") }
            pages = [home] + pages + [PageTemplate.theatre.page(on: canvas), old]
        } else {
            pages.append(PageTemplate.theatre.page(on: canvas))
        }
        current = 0
        defaults.set(0, forKey: "daydeck.page")
        store()
    }

    func show(_ index: Int) {
        guard pages.indices.contains(index), index != current else { return }
        error = nil
        current = index
        UserDefaults.standard.set(index, forKey: "daydeck.page")
    }

    /// Once: puts the forecast on the Today page, but only if that page is still as it came.
    private func addForecast() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "daydeck.pages.forecast") else { return }
        defaults.set(true, forKey: "daydeck.pages.forecast")
        let before: [DashboardPanel: GridPlacement] = [
            .calendar: .init(column: 0, row: 0, span: .init(columns: 8, rows: 6)), .checklist: .init(column: 8, row: 0, span: .init(columns: 4, rows: 6)),
            .note: .init(column: 12, row: 0, span: .init(columns: 4, rows: 6)), .clocks: .init(column: 0, row: 6, span: .init(columns: 5, rows: 4)),
            .progress: .init(column: 5, row: 6, span: .init(columns: 5, rows: 4)), .batteries: .init(column: 10, row: 6, span: .init(columns: 6, rows: 4))]
        guard let index = pages.firstIndex(where: { page in
            page.grid.arrangements?.isEmpty != false && Dictionary(page.grid.enabled.map { ($0.id, $0.position) }, uniquingKeysWith: { first, _ in first }) == before
        }) else { return }
        pages[index].grid = PageTemplate.today.page(on: pages[index].grid.canvas).grid
        store()
    }

    func page(showing panel: DashboardPanel) -> Int? {
        pages.firstIndex { page in page.grid.tile(panel).map { $0.visibility != .hidden } ?? false }
    }

    /// Wraps around at both ends.
    func turn(_ step: Int) { show((current + step + pages.count) % pages.count) }

    func add(_ template: PageTemplate) {
        var page = template.page(on: grid.canvas)
        let names = Set(pages.map(\.name))
        if names.contains(page.name) { page.name = (2...).lazy.map { "\(template.title) \($0)" }.first { !names.contains($0) }! }
        pages.append(page)
        store()
        show(pages.count - 1)
    }

    func rename(_ name: String) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(12))
        guard !name.isEmpty else { return }
        pages[current].name = name
        store()
    }

    func removePage() {
        guard pages.count > 1 else { return }
        let gone = current
        let next = max(0, gone - 1)
        // Move away first, so the page on screen always exists.
        if gone == 0 { pages.remove(at: 0) } else { show(next); pages.remove(at: gone) }
        UserDefaults.standard.set(current, forKey: "daydeck.page")
        store()
    }

    private func store() {
        if let data = try? JSONEncoder().encode(pages) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
    }

    func mode(_ id: DashboardPanel) -> PanelVisibility { grid.tile(id)?.visibility ?? .hidden }

    func setMode(_ mode: PanelVisibility, for id: DashboardPanel) {
        guard id.allowedVisibility.contains(mode) else { return }
        var next = grid
        if let index = next.tiles.firstIndex(where: { $0.id == id }), mode == .hidden || next.tiles[index].visibility != .hidden {
            next.tiles[index].visibility = mode
        } else if mode != .hidden {
            let old = next.tile(id)
            let place = old?.position ?? GridPlacement(column: 0, row: 0, span: id.presets.first { $0 != id.minimum } ?? id.minimum)
            guard next.insert(DashboardTile(id: id, position: place, visibility: mode, expands: old?.expands)) else {
                error = L("畫布放不下 \(id.title)。請先隱藏其他卡片，或把畫布加大。")
                return
            }
        }
        save(next)
    }

    func move(_ id: DashboardPanel, to position: GridPlacement) {
        guard let next = grid.moving(id, to: position) else {
            error = L("這個位置放不下，其他卡片已經是最小尺寸。")
            return
        }
        save(next)
    }

    func resize(_ id: DashboardPanel, to span: GridSpan) {
        guard id.valid(span), let current = grid.tile(id) else { return }
        if id == .camera {
            move(id, to: GridPlacement(column: current.position.column, row: current.position.row, span: span))
            return
        }
        setFullLayout(DashboardGrid.resizing(id, to: span, tiles: grid.enabled, in: grid.canvas.cells))
        if let reached = grid.tile(id)?.position.span, reached != span {
            error = L("目前只能到 \(reached.label)，旁邊的卡片已經是最小尺寸。")
        }
    }

    func setFullLayout(_ shown: [DashboardTile]) {
        var next = grid
        next.tiles = next.tiles.filter { $0.visibility == .hidden } + shown
        save(next)
    }

    /// Keeps sizes dragged on the dashboard for exactly this combination of cards.
    func remember(_ shown: [DashboardTile]) {
        var next = grid
        let key = DashboardGrid.key(shown.map(\.id))
        if key == DashboardGrid.key(grid.enabled.map(\.id)) {
            next.arrangements?[key] = nil
            next.tiles = next.tiles.filter { $0.visibility == .hidden } + shown
        } else {
            next.arrangements = (next.arrangements ?? [:]).merging([key: shown]) { $1 }
        }
        save(next)
    }

    func forget(_ ids: [DashboardPanel]) {
        var next = grid
        next.arrangements?[DashboardGrid.key(ids)] = nil
        save(next)
    }

    func forgetAll() {
        var next = grid
        next.arrangements = nil
        save(next)
    }

    func setExpansion(_ id: DashboardPanel, enabled: Bool) {
        guard let index = grid.tiles.firstIndex(where: { $0.id == id }) else { return }
        var next = grid
        next.tiles[index].expands = enabled
        save(next)
    }

    func resizeCanvas(_ canvas: GridCanvas) {
        guard (480...2560).contains(canvas.width), (300...1440).contains(canvas.height) else {
            error = L("寬度請輸入 480–2560，高度請輸入 300–1440。")
            return
        }
        var next = grid
        next.canvas = canvas
        next.arrangements = nil
        if !next.enabled.allSatisfy({ $0.position.fits(canvas.cells) }) {
            let smallest = next.enabled.map { tile -> DashboardTile in
                var tile = tile
                tile.position.span = tile.id.minimum
                return tile
            }
            guard let repacked = DashboardGrid.packed(next.enabled, on: canvas) ?? DashboardGrid.packed(smallest, on: canvas) else {
                error = L("現有卡片放不進 \(canvas.cells.label) 格，請先隱藏幾張卡片。")
                return
            }
            next.tiles = next.tiles.filter { $0.visibility == .hidden } + repacked
        }
        save(next)
    }

    func setAutoCompact(_ on: Bool) {
        var next = grid
        next.compactActive = on
        save(next)
    }

    func reset() {
        let template = PageTemplate.allCases.first { $0.title == pages[current].name } ?? .home
        save(template.page(on: grid.canvas).grid)
    }

    func visible(active: (DashboardPanel) -> Bool) -> [DashboardTile] {
        grid.arrange(active: active)
    }

    private func save(_ next: DashboardGrid) {
        error = nil
        pages[current].grid = next
        store()
    }
}

