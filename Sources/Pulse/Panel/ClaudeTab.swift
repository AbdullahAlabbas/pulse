import SwiftUI
import AppKit

/// The Claude tab: plan limits from Anthropic and estimated cost from local Claude Code logs.
struct ClaudeTab: View {
    @ObservedObject var claude: ClaudeStore
    @State private var showModels = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AccountLine(claude: claude)

            if let problem = claude.problem {
                NoticeView(text: problem.message, buttonTitle: "Retry") { claude.refresh(force: true) }
            }

            if let limits = claude.limits {
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        if let session = limits.session { QuotaRow(title: "Session", window: session) }
                        if let weekly = limits.weekly { QuotaRow(title: "This week", window: weekly) }
                        if let opus = limits.weeklyOpus { QuotaRow(title: "Opus this week", window: opus, showPace: false) }
                        if let sonnet = limits.weeklySonnet { QuotaRow(title: "Sonnet this week", window: sonnet, showPace: false) }
                        if let extra = limits.extra { ExtraUsageRow(extra: extra) }
                    }
                }
            } else if claude.problem == nil {
                Card { Caption(text: "Loading plan limits…") }
            }

            if let cost = claude.cost {
                HStack(spacing: 8) {
                    SmallFigure(label: "Today", value: Format.money(cost.today.cost), detail: "\(Format.tokens(cost.today.tokens)) tokens")
                    SmallFigure(label: "30 days", value: Format.wholeMoney(cost.totalCost), detail: "\(Format.tokens(cost.totalTokens)) tokens")
                    if let top = cost.topModel {
                        SmallFigure(label: "Mostly", value: Format.modelName(top.name), detail: "\(Format.percent(top.share)) of cost")
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        DailyBars(days: cost.days, isExpanded: cost.models.isEmpty ? nil : $showModels)
                        if showModels {
                            Divider()
                            ModelList(cost: cost)
                        }
                    }
                }
                .help("Estimated from Claude Code's logs on this Mac at API prices. Your plan isn't billed this way.")
            } else {
                Card { Caption(text: "Reading Claude Code logs…") }
            }
        }
    }
}

private struct AccountLine: View {
    @ObservedObject var claude: ClaudeStore
    @Environment(\.isStaticRender) private var isStaticRender

    var body: some View {
        HStack(spacing: 6) {
            Caption(text: subtitle)
                .lineLimit(1)
            Spacer(minLength: 4)
            if isStaticRender {
                CircleIcon(symbol: "arrow.up.right") // menus can't be drawn into an image
            } else {
                Menu {
                    Button("Usage Dashboard") { open("https://claude.ai/settings/usage") }
                    Button("Claude Status") { open("https://status.claude.com") }
                } label: {
                    CircleIcon(symbol: "arrow.up.right")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Open in browser")
            }
            Button { claude.refresh(force: true) } label: {
                CircleIcon(symbol: "arrow.clockwise")
                    .rotationEffect(.degrees(claude.isRefreshing ? 360 : 0))
                    .animation(claude.isRefreshing ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default,
                               value: claude.isRefreshing)
            }
            .buttonStyle(.plain)
            .help("Refresh now")
        }
        .padding(.horizontal, 4)
    }

    private var subtitle: String {
        // Freshness only matters once the numbers are getting old.
        let updated = claude.updatedAt.flatMap { Date().timeIntervalSince($0) > 120 ? "Updated \(Format.ago($0))" : nil }
        // Screenshots leave out the email address.
        let account = isStaticRender ? "Claude" : claude.email
        return [account, claude.plan.map { "\($0.capitalized) plan" }, updated].compactMap { $0 }.joined(separator: " · ")
    }

    private func open(_ url: String) {
        NSWorkspace.shared.open(URL(string: url)!)
    }
}

private struct CircleIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 24, height: 24)
            .background(Color.primary.opacity(0.09), in: Circle())
    }
}

private struct QuotaRow: View {
    let title: String
    let window: UsageWindow
    var showPace = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer()
                Text("\(Format.percent(window.left)) left").rollingNumber(window.left)
            }
            .font(.system(size: 12, weight: .semibold))
            UsageBar(left: window.left, paceLeft: showPace ? window.paceLeft() : nil, color: color)
            if showPace, let runsOut = window.runsOut() {
                Caption(text: "Runs out in \(Format.duration(runsOut.timeIntervalSinceNow)) · resets in \(resetsIn)",
                        color: Theme.warning, icon: "exclamationmark.triangle.fill")
            } else {
                Caption(text: details)
            }
        }
        .help(showPace ? "The tick marks where you'd be at an even pace. Bar past the tick means quota in reserve." : "")
    }

    private var color: Color {
        window.left <= 0.1 ? Theme.critical : window.left <= 0.25 ? Theme.warning : Theme.accent
    }

    private var resetsIn: String {
        window.resetsAt.map { Format.duration($0.timeIntervalSinceNow) } ?? "—"
    }

    private var details: String {
        guard window.resetsAt != nil else { return "Starts with your next message" }
        var parts = ["Resets in \(resetsIn)"]
        if showPace, let pace = window.paceLeft() {
            let reserve = window.left - pace
            parts.append(abs(reserve) < 0.03 ? "On pace" : reserve > 0 ? "\(Format.percent(reserve)) in reserve" : "\(Format.percent(-reserve)) ahead of pace")
        }
        return parts.joined(separator: " · ")
    }
}

private struct ExtraUsageRow: View {
    let extra: ExtraUsage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Extra usage")
                Spacer()
                Text("\(Format.money(extra.used)) of \(Format.money(extra.limit))")
            }
            .font(.system(size: 12, weight: .semibold))
            Meter(fraction: extra.limit > 0 ? extra.used / extra.limit : 0)
        }
    }
}

private struct SmallFigure: View {
    let label: String
    let value: String
    let detail: String

    var body: some View {
        Card(padding: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Text(value).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .rollingNumber(value)
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

private struct ModelList: View {
    let cost: ClaudeCostSummary

    var body: some View {
        VStack(spacing: 5) {
            ForEach(cost.models) { model in
                HStack {
                    Text(Format.modelName(model.model)).font(.system(size: 12))
                    Spacer()
                    Text(model.isPriced ? Format.money(model.cost) : "No price").font(.system(size: 12, weight: .medium))
                    Text(Format.tokens(model.tokens)).font(.system(size: 11)).foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
    }
}
