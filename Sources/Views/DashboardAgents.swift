import SwiftUI

extension DashboardView {
    var compactAgents: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform.path")
                .font(.system(size: 15, weight: .medium)).foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("Agent · \(model.agents.count) 項活動")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent)
                if let agent = model.agents.first {
                    Text("\(agent.provider) \(agent.label)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(agent.requiresAttention ? warning : .white)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(Card())
    }

    func agentPanel(narrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Agent", systemImage: "waveform.path")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1).fixedSize()
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !model.agents.isEmpty)
                Spacer()
                if !model.agents.isEmpty {
                    Text(narrow ? "\(model.agents.count)" : "\(model.agents.count) 項活動")
                        .font(.system(size: 11, weight: .medium)).lineLimit(1)
                        .foregroundStyle(accent)
                }
            }
            .foregroundStyle(accent)
            if model.agents.isEmpty {
                Text(model.agentAvailable ? "目前沒有背景工作" : "暫時無法讀取 Agent 狀態")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(subdued)
                    .frame(maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(model.agents) { agent in
                            let color = agent.requiresAttention ? warning : accent
                            HStack(spacing: 9) {
                                Image(systemName: agent.agent == "claude" ? "asterisk" : "terminal")
                                    .font(.system(size: 17, weight: .medium)).foregroundStyle(color)
                                    .frame(width: 32, height: 32)
                                    .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(agent.provider).font(.system(size: narrow ? 13 : 16, weight: .semibold))
                                        .lineLimit(1).minimumScaleFactor(0.8)
                                    if narrow {
                                        Text(agent.label).font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(color).lineLimit(1)
                                    }
                                    if let project = agent.project {
                                        Text(project).font(.system(size: 11)).foregroundStyle(subdued).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                if !narrow {
                                    Text(agent.label).font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(color).fixedSize()
                                }
                            }
                            .padding(8)
                            .background(well, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(Card())
    }
}
