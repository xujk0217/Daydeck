import SwiftUI

extension DashboardView {
    func focusPanel(shape: CardShape, clock: CGFloat) -> some View {
        let color = model.phase == .focus ? Color.white : accent
        let label = HStack(spacing: 4) {
            Label(model.focusTarget?.name ?? L("番茄鐘"), systemImage: "timer").lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(model.focusTarget == nil ? subdued : .white)
            if model.focusTarget != nil && shape != .wide {
                Button(action: model.clearFocusTarget) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(subdued)
                }
                .buttonStyle(.plain).help("不再綁定這項任務").accessibilityLabel("取消綁定任務")
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .help(model.focusTarget?.name ?? L("番茄鐘"))
        return Group {
            switch shape {
            case .portrait:
                VStack(spacing: 5) {
                    label
                    focusPhases
                    Spacer(minLength: 0)
                    focusClock(color, size: clock)
                    focusProgress(color)
                    Spacer(minLength: 0)
                    focusActions(color)
                    focusCompleted
                }
                .padding(12)
            case .wide:
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) { label; Spacer(minLength: 0); focusPhases }
                    HStack(spacing: 5) {
                        focusClock(color, size: 26)
                        Spacer(minLength: 1)
                        focusActions(color)
                    }
                    focusProgress(color)
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
            case .standard:
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 5) { label; Spacer(minLength: 1); focusPhases }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { focusClock(color, size: 32); Spacer(minLength: 0); focusActions(color) }
                        VStack(alignment: .leading, spacing: 5) { focusClock(color, size: 30); focusActions(color) }
                    }
                    focusProgress(color)
                    focusCompleted
                }
                .padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(Card())
    }

    var focusPhases: some View {
        HStack(spacing: 3) { phaseButton(.focus); phaseButton(.rest) }
    }

    func focusClock(_ color: Color, size: CGFloat) -> some View {
        Text(String(format: "%02d:%02d", model.remaining / 60, model.remaining % 60))
            .font(.system(size: size, weight: .medium, design: .rounded).monospacedDigit())
            .tracking(-1)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .monospacedDigit()
            .foregroundStyle(color)
            .accessibilityLabel("\(model.remaining / 60) 分 \(model.remaining % 60) 秒")
    }

    func focusActions(_ color: Color) -> some View {
        let running = model.deadline != nil
        return HStack(spacing: 5) {
            Button(action: model.toggleTimer) {
                Image(systemName: running ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 33, height: 29)
                    .foregroundStyle(ink)
                    .background(color, in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(running ? "暫停番茄鐘" : "開始\(model.phase.label)")
            .help(running ? "暫停" : "開始\(model.phase.label)")
            if model.focusTarget != nil && model.partialMinutes > 0 {
                iconButton("checkmark", L("提早結束並記錄 \(model.partialMinutes) 分鐘"), action: model.finishEarly)
            }
            iconButton("arrow.counterclockwise", L("重設番茄鐘，不記錄"), action: model.reset)
        }
    }

    func focusProgress(_ color: Color) -> some View {
        let share = min(1, Double(model.remaining) / Double(model.phase.seconds))
        return Capsule().fill(.white.opacity(0.10))
            .overlay(alignment: .leading) {
                GeometryReader { Capsule().fill(color).frame(width: $0.size.width * share) }
            }
            .frame(height: 4).accessibilityHidden(true)
    }

    var focusCompleted: some View {
        let total = model.focusTarget.flatMap { model.focusMinutes[$0.id] }
        let text = model.focusNotice
            ?? (model.focusError != nil ? L("\(model.pendingLogs.count) 筆紀錄還沒寫入 Notion") : nil)
            ?? total.map { L("這項累計 \($0) 分鐘 · 今日 \(model.focusCount) 輪") }
            ?? L("今日完成 \(model.focusCount) 輪專注")
        return Text(text).lineLimit(1)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(model.focusNotice == nil && model.focusError != nil ? warning : subdued)
            .help(model.focusError ?? text)
    }

    func phaseButton(_ phase: DashboardModel.Phase) -> some View {
        let selected = model.phase == phase
        return Button { if !selected { model.select(phase) } } label: {
            Text(phase.label)
                .font(.system(size: 11, weight: .semibold))
                .fixedSize()
                .padding(.horizontal, 6)
                .frame(height: 21)
                .foregroundStyle(selected ? .white : subdued)
                .background(selected ? Color.white.opacity(0.11) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("\(phase.label) \(phase.seconds / 60) 分鐘")
    }

    func systemPanel(compact: Bool, narrow: Bool, tight: Bool) -> some View {
        VStack(alignment: .leading, spacing: tight ? 3 : compact ? 6 : 9) {
            HStack {
                Label("電腦狀態", systemImage: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
                Spacer()
                Button {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
                        NSWorkspace.shared.openApplication(at: url, configuration: .init())
                    }
                } label: {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: tight ? 23 : 31, height: tight ? 20 : 31)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(subdued)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("開啟活動監視器")
            }
            if narrow {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                    inlineMetric("CPU", percentage(system.cpu.last))
                    inlineMetric(L("記憶體"), percentage(system.memory))
                    inlineMetric(L("可用"), diskLabel)
                    if let power = system.power {
                        inlineMetric(power.connected ? L("接電") : L("電池"), "\(power.percent)%")
                    }
                }
            } else {
                HStack(spacing: 6) {
                    metric("CPU", value: percentage(system.cpu.last), compact: compact)
                    metric(L("記憶體"), value: percentage(system.memory), compact: compact)
                        .help("根據活躍、常駐及壓縮記憶體估算")
                    metric(L("磁碟可用"), value: diskLabel, compact: compact)
                    if let power = system.power {
                        metric(power.connected ? L("接電") : L("電池"), value: "\(power.percent)%", compact: compact)
                    }
                }
            }
            if !compact {
                VStack(alignment: .leading, spacing: 7) {
                    Text("最近 1 分鐘 CPU")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(subdued)
                    cpuGraph
                        .frame(minHeight: 38, maxHeight: 90)
                }
                .padding(.top, 5)
            }
        }
        .padding(.horizontal, tight ? 8 : 12)
        .padding(.vertical, tight ? 5 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(Card())
    }

    var diskLabel: String {
        system.diskFree.map { "\(max(0, $0) / 1_000_000_000) GB" } ?? "—"
    }

    func inlineMetric(_ title: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Text(title).foregroundStyle(subdued).font(.system(size: 10, weight: .medium))
            Spacer(minLength: 1)
            Text(value).font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    var cpuGraph: some View {
        let tint = accent
        return Canvas { context, size in
            for level in [0.0, 0.5, 1.0] {
                let y = (1 - level) * (size.height - 2) + 1
                var guide = Path()
                guide.move(to: CGPoint(x: 0, y: y))
                guide.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(guide, with: .color(hairline), lineWidth: 1)
            }
            guard system.cpu.count > 1 else { return }
            let step = size.width / 29
            let points = system.cpu.enumerated().map { offset, sample in
                CGPoint(x: size.width - CGFloat(system.cpu.count - 1 - offset) * step,
                        y: 1 + (1 - sample) * (size.height - 2))
            }
            var graph = Path()
            graph.addLines(points)
            var area = graph
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: points[0].x, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.30), tint.opacity(0.02)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(graph, with: .color(tint), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .accessibilityLabel("CPU 使用率趨勢")
    }

    func metric(_ title: String, value: String, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(subdued)
            Text(value)
                .font(.system(size: compact ? 16 : 19, weight: .semibold, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.72)
                .monospacedDigit()
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func percentage(_ value: Double?) -> String {
        value.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
    }
}
