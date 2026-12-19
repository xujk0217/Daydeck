import SwiftUI

/// Card positions while nobody is using Daydeck: a wide, short task list with the other cards tucked beside it.
enum CalmLayout {
    static func frames(_ ids: [DashboardPanel], in size: CGSize, spacing: CGFloat = 8) -> [DashboardPanel: CGRect] {
        let order: [DashboardPanel] = [.focus, .system, .media, .agents, .calendar, .forecast, .checklist, .usage, .history, .clocks, .progress,
                                        .batteries, .loads, .note, .keys, .timer]
        let side = Array(order.filter(ids.contains).prefix(4))
        let hasTasks = ids.contains(.tasks)
        var frames: [DashboardPanel: CGRect] = [:]
        let taskWidth = side.isEmpty ? size.width : (size.width * 0.54).rounded()
        if hasTasks { frames[.tasks] = CGRect(x: 0, y: 0, width: taskWidth, height: size.height).insetBy(dx: spacing / 2, dy: spacing / 2) }
        guard !side.isEmpty else { return frames }
        let left = hasTasks ? taskWidth : 0
        // One or two cards stack in a single column. Three or four form a 2 × 2 block.
        let columns = side.count > 2 ? 2 : 1
        let rows = (side.count + columns - 1) / columns
        let cell = CGSize(width: (size.width - left) / CGFloat(columns), height: size.height / CGFloat(rows))
        for (index, id) in side.enumerated() {
            let alone = columns == 2 && index == side.count - 1 && index % 2 == 0
            frames[id] = CGRect(x: left + CGFloat(index % columns) * cell.width, y: CGFloat(index / columns) * cell.height,
                                width: alone ? cell.width * 2 : cell.width, height: cell.height)
                .insetBy(dx: spacing / 2, dy: spacing / 2)
        }
        return frames
    }
}

/// Soft light around the edge of the display when a timer ends. The pulse is slow on purpose: no hard flashing.
struct AlertOverlay: View {
    let alert: DeckAlert
    let startNext: () -> Void
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        ZStack {
            ZStack {
                RadialGradient(colors: [.clear, accent.opacity(0.42)], center: .center, startRadius: 120, endRadius: 620)
                edge(.top); edge(.bottom); edge(.leading); edge(.trailing)
            }
            .opacity(bright ? 1 : 0.22)
            .allowsHitTesting(false)
            VStack(spacing: 14) {
                Text(alert.title).font(.system(size: 40, weight: .semibold, design: .rounded))
                Text(alert.message).font(.system(size: 17, weight: .medium)).foregroundStyle(subdued)
                    .multilineTextAlignment(.center).lineLimit(3)
                HStack(spacing: 10) {
                    if let next = alert.next { pill(next, filled: true, action: startNext) }
                    pill(L("知道了"), filled: alert.next == nil, action: dismiss)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 38).padding(.vertical, 28)
            .frame(maxWidth: 520)
            .background(ink.opacity(0.93), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.25)) }
            .shadow(color: accent.opacity(bright ? 0.5 : 0.1), radius: 40)
        }
        .ignoresSafeArea()
        .accessibilityAddTraits(.isModal)
        .onAppear {
            if reduceMotion { bright = true } else {
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { bright = true }
            }
        }
    }

    private func edge(_ side: Edge) -> some View {
        let vertical = side == .top || side == .bottom
        let from: UnitPoint = switch side { case .top: .top; case .bottom: .bottom; case .leading: .leading; case .trailing: .trailing }
        let to: UnitPoint = switch side { case .top: .bottom; case .bottom: .top; case .leading: .trailing; case .trailing: .leading }
        let align: Alignment = switch side { case .top: .top; case .bottom: .bottom; case .leading: .leading; case .trailing: .trailing }
        return LinearGradient(stops: [.init(color: .white.opacity(0.75), location: 0), .init(color: accent.opacity(0.5), location: 0.12),
                                      .init(color: accent.opacity(0.14), location: 0.5), .init(color: .clear, location: 1)],
                              startPoint: from, endPoint: to)
            .frame(width: vertical ? nil : 110, height: vertical ? 110 : nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: align)
    }

    private func pill(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 20).frame(height: 38)
                .foregroundStyle(filled ? ink : .white)
                .background(filled ? accent : .white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct WeatherPopover: View {
    @ObservedObject var weather: WeatherStore
    @State private var query = ""
    @State private var places: [WeatherStore.Place] = []
    @State private var message: String?
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let place = weather.place { current(place); Divider() }
            Text(weather.place == nil ? "選擇地點" : "換地點").font(.subheadline.weight(.semibold))
            HStack {
                TextField("縣市或鄉鎮市區，例如：新北市三峽區", text: $query).textFieldStyle(.roundedBorder).onSubmit { search(query) }
                Button("搜尋") { search(query) }
                    .disabled(searching || query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if searching {
                ProgressView().controlSize(.small)
            } else if !places.isEmpty {
                ForEach(places) { place in
                    Button { choose(place) } label: {
                        HStack { Text(place.shownName); Text(place.region).foregroundStyle(.secondary); Spacer(minLength: 0) }
                            .lineLimit(1).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                    ForEach(WeatherStore.counties, id: \.self) { county in
                        Button { search(county, pickFirst: true) } label: {
                            Text(localizedName(county)).lineLimit(1).minimumScaleFactor(0.7).font(.system(size: 12, weight: .medium))
                                .frame(maxWidth: .infinity).frame(height: 24)
                                .background(.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            Divider()
            source
        }
        .padding(16)
        .frame(width: 400)
    }

    @ViewBuilder
    private func current(_ place: WeatherStore.Place) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(place.shownName).font(.headline)
            Spacer()
            Button("打開 Apple 天氣") { WeatherStore.openAppleWeather() }
        }
        if let report = weather.report {
            Label("\(report.summary) \(Int(report.temperature.rounded()))°", systemImage: report.symbol).font(.title3.weight(.medium))
            let details = [report.high.map { L("最高 \(Int($0.rounded()))°") }, report.low.map { L("最低 \(Int($0.rounded()))°") },
                           report.rain.map { L("降雨機率 \($0)%") }].compactMap { $0 }.joined(separator: AppLanguage.comma)
            if !details.isEmpty { Text(details).foregroundStyle(.secondary) }
            if let age = report.age(at: Date()) {
                Text("目前抓不到新資料，這是 \(age) 的天氣。").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Text(weather.refreshing ? L("正在取得天氣…") : weather.error ?? L("正在取得天氣…")).foregroundStyle(.secondary)
        }
    }

    private var source: some View {
        HStack {
            Text("資料來源").font(.caption).foregroundStyle(.secondary)
            Spacer()
            WeatherSource(report: weather.report)
            if weather.refreshing { ProgressView().controlSize(.small) }
            TimelineView(.periodic(from: .now, by: 20)) { context in
                let next = weather.nextReload(at: context.date)
                Button(next.map { L("\(WeatherStore.clock($0)) 後可更新") } ?? L("更新"), action: weather.reload)
                    .controlSize(.small).disabled(weather.refreshing || weather.place == nil || next != nil)
                    .help("每小時自動更新一次，手動更新要間隔半小時")
            }
        }
    }

    private func choose(_ place: WeatherStore.Place) {
        weather.select(place)
        places = []
        query = ""
    }

    private func search(_ text: String, pickFirst: Bool = false) {
        let name = text.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !searching else { return }
        searching = true
        message = nil
        Task {
            defer { searching = false }
            do {
                let found = try await WeatherStore.search(name)
                if pickFirst, let first = found.first { choose(first) } else { places = found }
                if found.isEmpty { message = L("找不到這個地點，試試完整名稱，例如「臺中市西屯區」。") }
            } catch {
                message = L("無法搜尋，請確認網路後再試。")
            }
        }
    }
}

/// Names the source. Apple asks for its mark and a link to its own sources wherever its weather is shown.
struct WeatherSource: View {
    let report: WeatherStore.Report?

    var body: some View {
        if let report {
            if report.source == L("Apple 天氣") {
                Link("\u{F8FF} Weather", destination: AppleWeather.legal).font(.caption).foregroundStyle(subdued)
            } else {
                Text(report.source).font(.caption).foregroundStyle(subdued)
            }
        }
    }
}

struct CountdownPicker: View {
    struct Row: Identifiable {
        let id: String
        let name: String
        let day: Date
    }

    let rows: [Row]
    let today: Date
    @ObservedObject var model: DashboardModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("重要日期倒數").font(.title2.weight(.semibold))
            Text("勾選要倒數的任務。頂端只會顯示最近的一個。").foregroundStyle(subdued)
            if rows.isEmpty {
                Text("目前沒有設定日期的任務。").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(rows) { row in
                            Toggle(isOn: Binding(get: { model.countdownIDs.contains(row.id) }, set: { model.setCountdown(row.id, $0) })) {
                                HStack {
                                    Text(row.name).lineLimit(1)
                                    Spacer()
                                    Text(Self.label(row.day, today: today)).foregroundStyle(subdued)
                                }
                            }
                        }
                    }
                    .padding(.trailing, 8)
                }
            }
            HStack { Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(22)
        .frame(width: 440, height: 380)
    }

    static func label(_ day: Date, today: Date) -> String {
        switch Calendar.current.dateComponents([.day], from: today, to: day).day ?? 0 {
        case ..<0: L("已過期")
        case 0: L("今天")
        case 1: L("明天")
        case let days: L("還有 \(days) 天")
        }
    }
}
