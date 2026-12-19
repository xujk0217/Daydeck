import SwiftUI

struct GridMetrics {
    let cells: GridSpan
    let size: CGSize
    let spacing: CGFloat

    var unitX: CGFloat { size.width / CGFloat(cells.columns) }
    var unitY: CGFloat { size.height / CGFloat(cells.rows) }

    func rect(_ placement: GridPlacement) -> CGRect {
        CGRect(x: CGFloat(placement.column) * unitX + spacing / 2,
               y: CGFloat(placement.row) * unitY + spacing / 2,
               width: max(0, CGFloat(placement.span.columns) * unitX - spacing),
               height: max(0, CGFloat(placement.span.rows) * unitY - spacing))
    }

    func offset(_ delta: CGSize) -> (columns: Int, rows: Int) {
        (Int((delta.width / max(unitX, 1)).rounded()), Int((delta.height / max(unitY, 1)).rounded()))
    }
}

struct PanelSettings: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject var layout: DashboardPreferences
    @ObservedObject var reminders: RemindersStore
    @AppStorage("daydeck.tasks.notion") private var includeNotion = true
    @AppStorage("daydeck.tasks.reminders") private var includeReminders = true
    @State private var selected: DashboardPanel = .tasks
    @State private var renaming = false
    @State private var removing = false
    @State private var pageName = ""
    @State private var width = 960
    @State private var height = 540
    @State private var draft: GridPlacement?
    @State private var resized: [DashboardTile]?
    @State private var isEditingSpan = false
    @State private var spanColumns = 4
    @State private var spanRows = 2
    @State private var editingTaskSources = false

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("螢幕布局").font(.title2.weight(.semibold))
                Picker("頁面", selection: Binding(get: { layout.current }, set: { layout.show($0); draft = nil; resized = nil; loadSize() })) {
                    ForEach(Array(layout.pages.enumerated()), id: \.element.id) { Text($0.element.name).tag($0.offset) }
                }
                .labelsHidden().fixedSize()
                Menu("新增頁面") {
                    ForEach(PageTemplate.allCases) { template in Button(template.title) { layout.add(template); loadSize() } }
                }
                .fixedSize()
                Button("重新命名") { pageName = layout.pages[layout.current].name; renaming = true }
                    .popover(isPresented: $renaming) {
                        HStack {
                            TextField("頁面名稱", text: $pageName).textFieldStyle(.roundedBorder).frame(width: 130).onSubmit(rename)
                            Button("完成", action: rename)
                        }
                        .padding(12)
                    }
                Button("刪除頁面") { removing = true }.disabled(layout.pages.count < 2)
                    .confirmationDialog("刪除「\(layout.pages[layout.current].name)」？", isPresented: $removing) {
                        Button("刪除頁面", role: .destructive) { layout.removePage(); loadSize() }
                    } message: { Text("只會刪除這一頁的排法。任務、便條和清單內容都會保留。") }
                Spacer()
                Text("\(layout.grid.canvas.cells.label) 格 · 已排 \(layout.grid.reserved) / \(layout.grid.canvas.cells.area)")
                    .font(.system(.callout, design: .monospaced)).foregroundStyle(accent)
            }
            HStack(spacing: 6) {
                Text("畫布")
                TextField("寬", value: $width, format: .number.grouping(.never)).frame(width: 56).accessibilityLabel("螢幕寬度")
                Text("×")
                TextField("高", value: $height, format: .number.grouping(.never)).frame(width: 56).accessibilityLabel("螢幕高度")
                Text("pt")
                Button("套用") { layout.resizeCanvas(GridCanvas(width: width, height: height)); loadSize() }
                Menu("預設尺寸") {
                    ForEach(GridCanvas.presets, id: \.width) { canvas in
                        Button("\(canvas.width) × \(canvas.height)") { layout.resizeCanvas(canvas); loadSize() }
                    }
                }
                Spacer()
                Toggle("填滿空間", isOn: Binding(get: { layout.grid.compactActive }, set: layout.setAutoCompact))
                    .toggleStyle(.switch).controlSize(.mini)
            }
            .font(.callout)

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    editorCanvas
                        .aspectRatio(CGFloat(layout.grid.canvas.width) / CGFloat(layout.grid.canvas.height), contentMode: .fit)
                    Text("這是所有卡片同時出現的樣子，也是每張卡片的最小尺寸。拖卡片換位置，拖角落調整大小。首頁也能直接拖角落，每種卡片組合會各自記住。")
                        .font(.caption).foregroundStyle(subdued)
                    if let count = layout.grid.arrangements?.count, count > 0 {
                        Button("清除首頁調整過的大小（\(count) 種組合）", action: layout.forgetAll).font(.caption)
                    }
                    if let error = layout.error {
                        Text(error).font(.caption).foregroundStyle(warning)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                VStack(alignment: .leading, spacing: 7) {
                    Text("卡片庫").font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(DashboardPanel.allCases) { id in
                                Button {
                                    selected = id
                                } label: {
                                    HStack(spacing: 6) {
                                        Label(id.title, systemImage: id.symbol)
                                        Spacer()
                                        Text(layout.mode(id) == .hidden ? "＋" : "已加入")
                                            .font(.caption).foregroundStyle(layout.mode(id) == .hidden ? accent : subdued)
                                    }
                                    .font(.system(size: 12, weight: selected == id ? .semibold : .medium))
                                    .padding(.horizontal, 7).frame(height: 24)
                                    .background(selected == id ? accent.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 6))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    Divider()
                    inspector
                }
                .frame(width: 206)
            }
            HStack {
                Button("恢復預設") { layout.reset(); loadSize() }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(17)
        .frame(width: 724, height: 442)
        .onAppear(perform: loadSize)
    }

    private func rename() {
        layout.rename(pageName)
        renaming = false
    }

    private func loadSize() {
        width = layout.grid.canvas.width
        height = layout.grid.canvas.height
    }

    private var editorCanvas: some View {
        GeometryReader { geometry in
            let metrics = GridMetrics(cells: layout.grid.canvas.cells, size: geometry.size, spacing: 3)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.22))
                Canvas { context, size in
                    var guides = Path()
                    for column in 1..<metrics.cells.columns {
                        let x = CGFloat(column) * metrics.unitX
                        guides.move(to: .init(x: x, y: 0))
                        guides.addLine(to: .init(x: x, y: size.height))
                    }
                    for row in 1..<metrics.cells.rows {
                        let y = CGFloat(row) * metrics.unitY
                        guides.move(to: .init(x: 0, y: y))
                        guides.addLine(to: .init(x: size.width, y: y))
                    }
                    context.stroke(guides, with: .color(.white.opacity(0.10)), lineWidth: 1)
                }.allowsHitTesting(false)
                ForEach(resized ?? layout.grid.enabled) { tile in
                    editorTile(tile, metrics: metrics)
                }
                if draft == nil {
                    CornerHandles(tiles: resized ?? layout.grid.enabled, metrics: metrics, radius: 5, preview: { resized = $0 }) { tiles in
                        layout.setFullLayout(tiles)
                        resized = nil
                    }
                    .zIndex(2)
                }
            }
            .coordinateSpace(name: "daydeck-editor")
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
    }

    private func editorTile(_ tile: DashboardTile, metrics: GridMetrics) -> some View {
        let position = selected == tile.id ? (draft ?? tile.position) : tile.position
        let frame = metrics.rect(position)
        let valid = position == tile.position || layout.grid.moving(tile.id, to: position) != nil
        let tint = valid ? accent : warning
        return ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 3) {
                Label(tile.id.title, systemImage: tile.id.symbol).lineLimit(1)
                Text(position.span.label)
                    .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { selected = tile.id }
            .gesture(DragGesture(coordinateSpace: .named("daydeck-editor"))
                .onChanged { value in
                    selected = tile.id
                    let step = metrics.offset(value.translation)
                    draft = GridPlacement(column: min(metrics.cells.columns - tile.position.span.columns,
                                                       max(0, tile.position.column + step.columns)),
                                          row: min(metrics.cells.rows - tile.position.span.rows,
                                                   max(0, tile.position.row + step.rows)),
                                          span: tile.position.span)
                }
                .onEnded { _ in
                    if let draft { layout.move(tile.id, to: draft) }
                    draft = nil
                })
        }
        .frame(width: frame.width, height: frame.height)
        .foregroundStyle(tint)
        .background(tint.opacity(selected == tile.id ? 0.24 : 0.13), in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(tint.opacity(selected == tile.id ? 0.85 : 0.32),
                              style: StrokeStyle(lineWidth: 1, dash: tile.visibility == .whenActive ? [4, 3] : []))
                .allowsHitTesting(false)
        }
        .offset(x: frame.minX, y: frame.minY)
        .zIndex(selected == tile.id ? 1 : 0)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(selected.detail).font(.caption).foregroundStyle(subdued).lineLimit(2)
            if selected == .tasks {
                Button("選擇任務來源") {
                    reminders.reload()
                    editingTaskSources = true
                }
                .popover(isPresented: $editingTaskSources) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("任務來源").font(.headline)
                        Toggle("Notion", isOn: $includeNotion)
                        Toggle("Apple 提醒事項", isOn: $includeReminders)
                        if includeReminders {
                            if !reminders.lists.isEmpty {
                                Text("顯示這些列表").font(.subheadline)
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 5) {
                                        ForEach(reminders.lists) { list in
                                            Toggle(list.title, isOn: Binding(get: { !reminders.hiddenLists.contains(list.id) },
                                                                             set: { reminders.setList(list.id, shown: $0) }))
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(height: min(130, CGFloat(reminders.lists.count) * 23))
                                Picker("新增到", selection: Binding(get: { reminders.selectedList ?? "" }, set: reminders.select)) {
                                    ForEach(reminders.lists) { Text($0.title).tag($0.id) }
                                }
                            } else if !reminders.authorized {
                                ReminderAccessButton(reminders: reminders)
                            }
                        }
                        Text("有勾選的來源會一起按日期顯示。").font(.caption).foregroundStyle(subdued)
                    }
                    .padding(14)
                    .frame(width: 257)
                }
            }
            Picker("顯示", selection: Binding(get: { layout.mode(selected) }, set: { layout.setMode($0, for: selected) })) {
                ForEach(selected.allowedVisibility) { Text($0.title).tag($0) }
            }
            if let tile = layout.grid.tile(selected), tile.visibility != .hidden {
                Toggle("自由拓展", isOn: Binding(get: { tile.canExpand }, set: { layout.setExpansion(tile.id, enabled: $0) }))
                    .toggleStyle(.switch).controlSize(.mini)
                    .help("有空位時，允許這張卡片超過偏好尺寸。")
                HStack {
                    Text("最小 \(selected.minimum.label)").font(.caption2).foregroundStyle(subdued)
                    Spacer()
                    Button("尺寸") {
                        spanColumns = tile.position.span.columns
                        spanRows = tile.position.span.rows
                        isEditingSpan = true
                    }
                    .popover(isPresented: $isEditingSpan) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("尺寸（寬 × 高）").font(.headline)
                            HStack(spacing: 5) {
                                ForEach(selected.presets, id: \.self) { span in
                                    Button(span.label) { spanColumns = span.columns; spanRows = span.rows }
                                }
                            }
                            HStack {
                                TextField("寬（格）", value: $spanColumns, format: .number)
                                    .frame(width: 50).accessibilityLabel("卡片寬度")
                                Text("×")
                                TextField("高（格）", value: $spanRows, format: .number)
                                    .frame(width: 50).accessibilityLabel("卡片高度")
                                Button("套用尺寸") {
                                    layout.resize(tile.id, to: GridSpan(columns: spanColumns, rows: spanRows))
                                    isEditingSpan = false
                                }
                                .keyboardShortcut(.defaultAction)
                                .disabled(!tile.id.valid(GridSpan(columns: spanColumns, rows: spanRows))
                                          || spanColumns > layout.grid.canvas.cells.columns
                                          || spanRows > layout.grid.canvas.cells.rows)
                            }
                        }
                        .padding(12)
                    }
                }
                HStack(spacing: 2) {
                    moveArrow("chevron.left", L("左移"), tile, -1, 0)
                    moveArrow("chevron.right", L("右移"), tile, 1, 0)
                    moveArrow("chevron.up", L("上移"), tile, 0, -1)
                    moveArrow("chevron.down", L("下移"), tile, 0, 1)
                    Spacer()
                    Text(tile.position.span.label).font(.caption.monospaced())
                }
            }
        }
        .font(.callout)
    }

    private func moveArrow(_ symbol: String, _ title: String, _ tile: DashboardTile, _ x: Int, _ y: Int) -> some View {
        Button {
            var next = tile.position
            next.column += x
            next.row += y
            layout.move(tile.id, to: next)
        } label: {
            Image(systemName: symbol).frame(width: 17, height: 18)
        }
        .help(title).accessibilityLabel(title)
    }
}

