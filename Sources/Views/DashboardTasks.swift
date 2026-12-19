import SwiftUI

extension DashboardView {
    enum TaskEntry: Identifiable {
        case notion(NotionTask)
        case reminder(RemindersStore.Item)

        var id: String {
            switch self {
            case .notion(let task): return "notion:" + task.id
            case .reminder(let task): return "reminders:" + task.id
            }
        }
    }

    struct TaskGroup: Identifiable {
        enum Kind: Hashable { case overdue, day(Date), undated }
        let kind: Kind
        let rows: [TaskEntry]
        var id: Kind { kind }
    }

    /// Overdue first, oldest at the top. Then today, the next seven days, and reminders without a date.
    var taskGroups: [TaskGroup] {
        let today = model.today
        var overdue: [(day: Date, entry: TaskEntry)] = []
        var days: [Date: [TaskEntry]] = [today: []]
        var undated: [TaskEntry] = []
        func add(_ entry: TaskEntry, _ day: Date) {
            if day < today { overdue.append((day, entry)) } else if day <= model.lastListedDay { days[day, default: []].append(entry) }
        }
        if includeNotion {
            for task in model.openTasks { if let day = task.day { add(.notion(task), day) } }
        }
        if includeReminders {
            for item in reminders.items.sorted(by: { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }) {
                if let due = item.due { add(.reminder(item), Calendar.current.startOfDay(for: due)) } else { undated.append(.reminder(item)) }
            }
        }
        var groups: [TaskGroup] = []
        if !overdue.isEmpty {
            let sorted = overdue.enumerated().sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }
            groups.append(TaskGroup(kind: .overdue, rows: sorted.map(\.element.entry)))
        }
        groups += days.keys.sorted().map { TaskGroup(kind: .day($0), rows: days[$0] ?? []) }
        if !undated.isEmpty { groups.append(TaskGroup(kind: .undated, rows: undated)) }
        return groups
    }

    func count(_ kind: TaskGroup.Kind, in groups: [TaskGroup]) -> Int {
        groups.first { $0.kind == kind }?.rows.count ?? 0
    }

    var selectedSources: String {
        [includeNotion ? "Notion" : nil, includeReminders ? L("Apple 提醒事項") : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    func taskPanel(compact: Bool, short: Bool) -> some View {
        let groups = taskGroups
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("任務").font(.system(size: 23, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    if !short {
                        Text(selectedSources).font(.system(size: 10, weight: .medium))
                            .foregroundStyle(subdued).lineLimit(1)
                    }
                }
                Spacer(minLength: 2)
                if !compact {
                    taskCount(count(.day(model.today), in: groups), L("今日待辦"), accent)
                    taskCount(count(.overdue, in: groups), L("已逾期"), warning)
                }
                if includeNotion && model.connected {
                    iconButton("arrow.clockwise", L("從 Notion 同步")) { Task { await model.refresh() } }
                        .disabled(model.syncing || model.creatingTask || !model.updatingTasks.isEmpty)
                } else if includeNotion {
                    iconButton("link", L("連接 Notion")) { showNotionSettings = true }
                }
                if includeReminders || includeNotion { newTaskButton }
            }

            if includeNotion || includeReminders {
                ScrollView {
                    LazyVStack(spacing: 9) {
                        if includeReminders && !reminders.authorized {
                            ReminderAccessButton(reminders: reminders)
                        }
                        ForEach(groups) { group in dateGroup(group, compact: compact) }
                    }
                    .padding(.trailing, 5)
                }
                .defaultScrollAnchor(.top)
                if !short { taskFooter(groups) }
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text("尚未選擇任務來源").foregroundStyle(subdued)
                    Button("到螢幕布局選擇") { showPanelSettings = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .padding(compact ? 9 : 13)
        .frame(maxHeight: .infinity)
        .modifier(Card())
    }

    var addTaskIcon: some View {
        Image(systemName: "plus")
            .font(.system(size: 14, weight: .semibold))
            .frame(width: 30, height: 30)
            .foregroundStyle(ink)
            .background(accent, in: RoundedRectangle(cornerRadius: 7))
    }

    @ViewBuilder
    var newTaskButton: some View {
        if includeNotion && includeReminders {
            Menu {
                Button("新增到 Notion") { startNewTask(reminder: false) }
                Button("新增到提醒事項") { startNewTask(reminder: true) }
                    .disabled(reminders.authorized && !reminders.canCreate)
                Button("Notion 連線設定") { showNotionSettings = true }
            } label: { addTaskIcon }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .fixedSize().accessibilityLabel("新增任務")
        } else {
            Button { startNewTask(reminder: includeReminders) } label: { addTaskIcon }
                .buttonStyle(.plain)
                .disabled(includeReminders && reminders.authorized && !reminders.canCreate)
                .accessibilityLabel("新增任務")
        }
    }

    func startNewTask(reminder: Bool) {
        if reminder && !reminders.authorized {
            if reminders.denied { reminders.openSystemSettings() } else { Task { await reminders.requestAccess() } }
            return
        }
        if !reminder && !model.connected {
            showNotionSettings = true
            return
        }
        createReminder = reminder
        showNewTask = true
    }

    func taskFooter(_ groups: [TaskGroup]) -> some View {
        HStack {
            Text("今日 \(count(.day(model.today), in: groups)) · 逾期 \(count(.overdue, in: groups))").lineLimit(1)
            Spacer(minLength: 2)
            if (includeNotion && model.syncing) || (includeReminders && reminders.loading) {
                ProgressView().controlSize(.small)
            } else if let text = (includeNotion ? model.syncError : nil) ?? (includeReminders ? reminders.error : nil) {
                Text(text).lineLimit(1).help(text).foregroundStyle(warning)
            } else if includeNotion, let notice = model.createdTaskNotice {
                Text(notice).lineLimit(1).foregroundStyle(accent)
            } else if includeNotion, model.connected, let updated = model.updated {
                Text("同步於 \(updated.formatted(date: .omitted, time: .shortened))").lineLimit(1)
            } else if includeNotion {
                Button("連接 Notion 以同步") { showNotionSettings = true }
                    .buttonStyle(.plain).foregroundStyle(accent)
                    .help("目前顯示的是上次儲存的任務，連接後才會更新")
            }
        }
        .font(.system(size: 10, weight: .medium)).foregroundStyle(subdued)
    }

    func taskCount(_ value: Int, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value, format: .number).font(.system(size: 19, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(subdued)
        }
        .frame(minWidth: 54)
    }

    func dateGroup(_ group: TaskGroup, compact: Bool) -> some View {
        let isToday = group.kind == .day(model.today)
        let isOverdue = group.kind == .overdue
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                switch group.kind {
                case .overdue:
                    Label("已逾期", systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 16, weight: .bold)).foregroundStyle(warning)
                case .day(let date):
                    if isToday { Text("今天").font(.system(size: 16, weight: .bold)).foregroundStyle(accent) }
                    Text(date, format: .dateTime.month(.defaultDigits).day().weekday(.wide).locale(AppLanguage.locale))
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(isToday ? .white : subdued)
                case .undated:
                    Text("沒有日期").font(.system(size: 15, weight: .semibold)).foregroundStyle(subdued)
                }
                Spacer()
                Text("\(group.rows.count) 項").font(.system(size: 11)).foregroundStyle(subdued)
            }
            .accessibilityAddTraits(.isHeader)
            if group.rows.isEmpty {
                Text("今天沒有待辦")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(subdued)
                    .padding(.vertical, 10)
            }
            ForEach(group.rows) { entry in
                switch entry {
                case .notion(let task):
                    taskRow(task, compact: compact, overdue: isOverdue)
                case .reminder(let item):
                    ReminderTaskRow(reminders: reminders, item: item, today: model.today,
                                    compact: compact, overdue: isOverdue,
                                    focusing: model.focusTarget?.id == "reminders:" + item.id) {
                        model.focus(on: FocusTarget(id: "reminders:" + item.id, name: item.title, pageID: nil))
                    }
                }
            }
        }
        .padding(10)
        .background(isOverdue ? warning.opacity(0.13) : .white.opacity(isToday ? 0.09 : 0.04), in: RoundedRectangle(cornerRadius: 14))
    }

    func taskRow(_ task: NotionTask, compact: Bool, overdue: Bool) -> some View {
        let busy = model.updatingTasks.contains(task.id)
        let editable = model.connected && task.pageID != nil && !busy && !model.syncing && !model.creatingTask
        let active = task.Status == TaskStatus.active.rawValue
        let isDateOpen = Binding(get: { dateTask?.id == task.id }, set: { if !$0 { dateTask = nil } })
        let row = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        return row {
            VStack(alignment: .leading, spacing: 2) {
                if let url = URL(string: task.url), url.scheme == "https" {
                    Link(destination: url) { taskName(task.Name) }.help("在 Notion 開啟任務")
                } else {
                    taskName(task.Name)
                }
                if overdue, let day = task.day {
                    OverdueLabel(day: day, today: model.today, source: includeReminders ? "Notion" : nil)
                } else if includeReminders && !compact {
                    Text("Notion").font(.system(size: 10, weight: .medium)).foregroundStyle(subdued)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
            if compact {
                if includeReminders && !overdue {
                    Text("Notion").font(.system(size: 10, weight: .medium)).foregroundStyle(subdued)
                }
                Spacer(minLength: 0)
            }
            FocusButton(name: task.Name, active: model.focusTarget?.id == "notion:" + task.id) {
                model.focus(on: FocusTarget(id: "notion:" + task.id, name: task.Name, pageID: task.pageID))
            }
            if busy {
                ProgressView().controlSize(.small).frame(width: 80)
            } else if !editable {
                // A disabled menu is dimmed until it is unreadable on glass.
                statusBadge(task, active: active).fixedSize()
                    .help(model.connected ? "暫時無法變更狀態" : "連接 Notion 後可變更狀態")
            } else {
                Menu {
                    ForEach(TaskStatus.allCases) { status in
                        Button(status.label) { Task { await model.edit(task, .status(status)) } }
                            .disabled(status.rawValue == task.Status)
                    }
                } label: {
                    statusBadge(task, active: active)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("\(task.Name) 狀態：\(task.statusLabel)")
                .help(model.connected ? "變更任務狀態" : "連接 Notion 後可變更狀態")
            }

            Button {
                draftDate = task.day ?? model.today
                dateTask = task
            } label: {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 36, height: 33)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                    .foregroundStyle(accent)
            }
            .buttonStyle(.plain)
            .disabled(!editable)
            .accessibilityLabel("編輯 \(task.Name) 的日期")
            .help(model.connected ? "編輯到期日" : "連接 Notion 後可編輯日期")
            .popover(isPresented: isDateOpen, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("調整到期日").font(.headline)
                    DatePicker("到期日", selection: $draftDate, displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().frame(width: 244)
                    HStack {
                        Button("清除日期") {
                            dateTask = nil
                            Task { await model.edit(task, .date(nil)) }
                        }
                        Spacer()
                        Button("儲存") {
                            let date = draftDate
                            dateTask = nil
                            Task { await model.edit(task, .date(date)) }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(13)
            }
            }
        }
        .font(.system(size: compact ? 17 : 19, weight: .semibold))
        .padding(.leading, 12)
        .padding(.trailing, 7)
        .padding(.vertical, 5)
        .frame(minHeight: 48)
        .background(well, in: RoundedRectangle(cornerRadius: 10))
    }

    func statusBadge(_ task: NotionTask, active: Bool) -> some View {
        Text(task.statusLabel)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(active ? accent : subdued)
            .padding(.horizontal, 7)
            .frame(minHeight: 30)
            .background((active ? accent : subdued).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }

    func taskName(_ name: String) -> some View {
        Text(name).lineLimit(2).multilineTextAlignment(.leading)
    }
}
