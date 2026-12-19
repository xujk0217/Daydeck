import Foundation

@main
struct VerifyGrid {
    static func tile(_ id: DashboardPanel, _ c: Int, _ r: Int, _ w: Int, _ h: Int, _ v: PanelVisibility) -> DashboardTile {
        DashboardTile(id: id, position: GridPlacement(column: c, row: r, span: GridSpan(columns: w, rows: h)), visibility: v)
    }
    static func empty(_ t: [DashboardTile], _ cells: GridSpan) -> Int { cells.area - t.reduce(0) { $0 + $1.position.span.area } }

    static func main() throws {
        let base = DashboardGrid(), cells = base.canvas.cells
        precondition(cells == GridSpan(columns: 16, rows: 10))
        precondition(DashboardGrid.isSound(base.enabled, in: cells) && empty(base.enabled, cells) == 0)
        precondition(base.normalized() == base, "a sound layout is left alone")

        // An older layout in which the video and the calendar overlapped.
        var mine = DashboardGrid()
        mine.tiles = [tile(.tasks, 0, 0, 8, 10, .always), tile(.focus, 8, 0, 4, 2, .always), tile(.system, 12, 0, 4, 2, .always),
                      tile(.video, 8, 2, 8, 4, .whenActive), tile(.agents, 8, 6, 4, 2, .whenActive), tile(.media, 12, 6, 4, 2, .whenActive),
                      tile(.audio, 8, 8, 4, 2, .always), tile(.calendar, 8, 2, 4, 3, .always)]
        let fixed = mine.normalized()
        precondition(fixed.enabled.count == 8 && DashboardGrid.isSound(fixed.enabled, in: cells))
        precondition(fixed.tile(.tasks)!.position == mine.tile(.tasks)!.position)
        print("migrated:", fixed.enabled.map { "\($0.id.rawValue) \($0.position.column),\($0.position.row) \($0.position.span.label)" }, "empty", empty(fixed.enabled, cells))

        // Every combination of on-demand cards: sound, nobody below their full-layout size.
        for grid in [base, fixed] {
            let dynamic = grid.enabled.filter { $0.visibility == .whenActive }.map(\.id)
            var worst = 0
            for mask in 0..<(1 << dynamic.count) {
                let on = Set(dynamic.indices.filter { mask & (1 << $0) != 0 }.map { dynamic[$0] })
                let shown = grid.arrange { on.contains($0) }
                precondition(shown.count == grid.enabled.count - dynamic.count + on.count && DashboardGrid.isSound(shown, in: cells))
                for t in shown { let b = grid.tile(t.id)!.position.span; precondition(t.position.span.columns >= b.columns && t.position.span.rows >= b.rows) }
                worst = max(worst, empty(shown, cells))
            }
            print("combinations:", 1 << dynamic.count, "most empty cells:", worst)
        }

        // With no video, the calendar takes the space beside it.
        var now = DashboardGrid()
        now.tiles = [tile(.focus, 8, 0, 4, 2, .always), tile(.system, 12, 0, 4, 2, .always), tile(.agents, 8, 5, 4, 3, .whenActive),
                     tile(.media, 12, 5, 4, 3, .whenActive), tile(.audio, 8, 8, 8, 2, .always), tile(.calendar, 12, 2, 4, 3, .always),
                     tile(.tasks, 0, 0, 8, 10, .always), tile(.video, 8, 2, 4, 3, .whenActive)]
        let wide = now.arrange { $0 != .video }
        precondition(wide.first { $0.id == .calendar }!.position == GridPlacement(column: 8, row: 2, span: GridSpan(columns: 8, rows: 3)) && empty(wide, cells) == 0)
        precondition(now.arrange { _ in true }.first { $0.id == .calendar }!.position.span.columns == 4)

        // Adding every card still fits the canvas.
        var all = fixed
        let original: [DashboardPanel] = [.tasks, .video, .focus, .system, .agents, .media, .audio, .calendar, .timer, .clipboard, .camera]
        for id in original where all.tile(id) == nil {
            precondition(all.insert(tile(id, 0, 0, id.minimum.columns, id.minimum.rows, .whenActive)), id.rawValue)
            precondition(DashboardGrid.isSound(all.enabled, in: cells), id.rawValue)
        }
        precondition(all.enabled.count == original.count)

        // Templates: complete on the usual canvas, and sound on every preset size.
        for template in PageTemplate.allCases { for canvas in GridCanvas.presets {
            let page = template.page(on: canvas)
            precondition(DashboardGrid.isSound(page.grid.enabled, in: canvas.cells), "\(template) \(canvas)")
            if canvas.width == 960 && template != .blank { precondition(empty(page.grid.enabled, canvas.cells) == 0, "\(template)") }
        } }
        MainActor.assumeIsolated {
            let d = UserDefaults.standard
            for key in ["daydeck.pages.v1", "daydeck.page", "daydeck.grid.v2", "daydeck.pages.fuller", "daydeck.pages.forecast"] { d.removeObject(forKey: key) }
            d.set(try! JSONEncoder().encode(now), forKey: "daydeck.grid.v2")
            let p = DashboardPreferences()
            precondition(p.pages.map(\.name) == ["主頁", "專注", "AI 工作", "今日", "控制台", "影音", "原本的主頁"] && p.current == 0 && p.pages[6].grid == now, "the earlier layout is kept, unchanged")
            precondition(p.grid.enabled.count == 10 && p.page(showing: .video) == 5)
            // An untouched Today page from before the forecast gains it. One the user changed stays as it is.
            let canvas = GridCanvas()
            func today(_ cards: [(DashboardPanel, Int, Int, Int, Int)]) -> DashboardPage {
                var grid = DashboardGrid(); grid.canvas = canvas
                grid.tiles = cards.map { tile($0.0, $0.1, $0.2, $0.3, $0.4, .always) }
                return DashboardPage(name: "今日", grid: grid)
            }
            let came: [(DashboardPanel, Int, Int, Int, Int)] = [(.calendar, 0, 0, 8, 6), (.checklist, 8, 0, 4, 6), (.note, 12, 0, 4, 6), (.clocks, 0, 6, 5, 4), (.progress, 5, 6, 5, 4), (.batteries, 10, 6, 6, 4)]
            for (cards, gains) in [(came, true), (Array(came.dropLast()), false)] {
                d.set(try! JSONEncoder().encode([today(cards)]), forKey: "daydeck.pages.v1"); d.removeObject(forKey: "daydeck.pages.forecast"); d.set(true, forKey: "daydeck.pages.fuller")
                let q = DashboardPreferences()
                precondition((q.grid.tile(.forecast) != nil) == gains && q.pages[0].name == "今日")
                precondition((DashboardPreferences().grid.tile(.forecast) != nil) == gains)
            }
            p.show(2); p.setMode(.hidden, for: .timer); p.rename("程式"); p.add(.blank); precondition(p.current == 7 && p.grid.enabled.isEmpty)
            p.removePage(); precondition(p.pages.count == 7 && p.current == 6)
            p.show(0); p.removePage(); precondition(p.pages.count == 6 && p.current == 0)
            let again = DashboardPreferences()
            precondition(again.pages == p.pages && again.pages[1].name == "程式" && again.pages[1].grid.tile(.timer)!.visibility == .hidden)
            again.turn(-1); precondition(again.current == 5); again.turn(1); precondition(again.current == 0)
            precondition(d.data(forKey: "daydeck.grid.v2") != nil)
            for key in ["daydeck.pages.v1", "daydeck.page", "daydeck.grid.v2", "daydeck.pages.fuller", "daydeck.pages.forecast"] { d.removeObject(forKey: key) }
        }

        // Random corner drags: sound, and only the dragged card and cards it lands on ever change.
        var seed = SystemRandomNumberGenerator(), drags = 0, moves = 0
        for start in [base, fixed, all] {
            var tiles = start.enabled
            for _ in 0..<500 {
                let id = tiles.randomElement(using: &seed)!.id, corner = DashboardGrid.Corner.allCases.randomElement(using: &seed)!
                let next = DashboardGrid.dragging(id, corner, columns: Int.random(in: -8...8, using: &seed), rows: Int.random(in: -8...8, using: &seed), in: tiles, cells: cells)
                precondition(next.map(\.id) == tiles.map(\.id) && DashboardGrid.isSound(next, in: cells))
                let was = tiles.first { $0.id == id }!.position, now = next.first { $0.id == id }!.position
                precondition(corner.leading ? was.column + was.span.columns == now.column + now.span.columns : was.column == now.column, "opposite side stays")
                precondition(corner.top ? was.row + was.span.rows == now.row + now.span.rows : was.row == now.row)
                for (x, y) in zip(tiles, next) where x.id != id && !x.position.overlaps(now) { precondition(x == y, "untouched card moved") }
                if next != tiles { drags += 1 }
                tiles = next
            }
            var grid = start
            for _ in 0..<300 {
                let t = grid.enabled.randomElement(using: &seed)!
                let target = GridPlacement(column: Int.random(in: 0...(16 - t.position.span.columns), using: &seed), row: Int.random(in: 0...(10 - t.position.span.rows), using: &seed), span: t.position.span)
                if let next = grid.moving(t.id, to: target) {
                    precondition(DashboardGrid.isSound(next.enabled, in: cells) && next.enabled.count == grid.enabled.count)
                    grid = next; moves += 1
                }
            }
        }
        precondition(drags > 100 && moves > 100)
        // Carrying a card across the dashboard.
        var carries = 0
        for grid in [base, fixed, all] {
            let shown = grid.arrange { $0 != .video }
            for tile in shown { for column in 0...(16 - tile.position.span.columns) { for row in 0...(10 - tile.position.span.rows) {
                guard let next = grid.carrying(tile.id, to: GridPlacement(column: column, row: row, span: tile.position.span), among: shown) else { continue }
                precondition(next.map(\.id) == shown.map(\.id) && DashboardGrid.isSound(next, in: cells)); if next != shown { carries += 1 }
            } } }
            for tile in shown { precondition(grid.carrying(tile.id, to: tile.position, among: shown) == shown, "back home restores") }
        }
        let pair = base.arrange { _ in false }, focus = pair.first { $0.id == .focus }!, system = pair.first { $0.id == .system }!
        let swapped = base.carrying(.focus, to: system.position, among: pair)!
        precondition(swapped.first { $0.id == .focus }!.position == system.position && swapped.first { $0.id == .system }!.position == focus.position, "swap")
        print("carries", carries)
        precondition(base.moving(.tasks, to: GridPlacement(column: 8, row: 0, span: GridSpan(columns: 8, rows: 10))) != nil, "tasks can move to the other side")

        // A remembered combination is used only for that combination.
        var saved = base
        let idle = base.arrange { _ in false }
        let changed = DashboardGrid.dragging(.tasks, .bottomRight, columns: -2, rows: -3, in: idle, cells: cells)
        precondition(changed.first { $0.id == .tasks }!.position.span == GridSpan(columns: 6, rows: 7) && changed.filter { $0.id != .tasks } == idle.filter { $0.id != .tasks })
        saved.arrangements = [DashboardGrid.key(idle.map(\.id)): changed]
        saved = try JSONDecoder().decode(DashboardGrid.self, from: JSONEncoder().encode(saved))
        precondition(saved.arrange { _ in false } == changed, "exactly as left")
        // A card appears: the adjusted card keeps its size, and leaving restores the layout exactly.
        let withMedia = saved.arrange { $0 == .media }
        precondition(withMedia.first { $0.id == .tasks } == changed.first { $0.id == .tasks } && DashboardGrid.isSound(withMedia, in: cells) && withMedia.contains { $0.id == .media })
        precondition(saved.arrange { _ in false } == changed)
        for mask in 0..<8 { let on = [DashboardPanel.video, .agents, .media].enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
            let shown = saved.arrange { on.contains($0) }; precondition(shown.count == 4 + on.count && DashboardGrid.isSound(shown, in: cells)) }

        precondition(!DashboardPanel.camera.valid(GridSpan(columns: 5, rows: 4)))
        let grown = DashboardGrid.resizing(.focus, to: GridSpan(columns: 5, rows: 3), tiles: base.enabled, in: cells)
        precondition(grown.first { $0.id == .focus }!.position.span == GridSpan(columns: 5, rows: 3) && DashboardGrid.isSound(grown, in: cells))
        print("PASS: migration, combinations, all cards, \(drags) drags, \(moves) moves, remembered sizes")
    }
}
