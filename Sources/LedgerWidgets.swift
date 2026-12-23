import SwiftUI
import WidgetKit

// Widgets drawn from the running ComputAI dashboard (computai --web): machines, spend per device and
// the last 14 days. Limit Pace (額度速度) is projected from the T3 quotas of every account.

struct NoLedger: View {
    let t: Words
    var body: some View {
        Notice(title: t("需要 ComputAI 儀表板", "Needs the ComputAI dashboard"),
               detail: t("執行 computai --web，資料會自動出現。", "Run computai --web and this fills in on its own."))
    }
}

struct MachinesTile: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget)
    }
    func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        let large = family == .systemLarge
        let all = entry.ledger?.machines ?? []
        let online = all.filter(\.online).count
        // Past what fits at a readable size, the busiest machines keep their usual order and the rest are counted.
        let room = large ? 11 : 7
        let busiest = Set(all.sorted { rank($0) > rank($1) }.prefix(room - 1).map(\.name))
        let shown = all.count <= room ? all : all.filter { busiest.contains($0.name) }
        let hidden = all.count - shown.count
        return VStack(alignment: .leading, spacing: (large ? 10 : 5) * s) {
            WidgetHeader(title: t("機器", "Machines"), source: "ComputAI",
                         trailing: all.isEmpty ? "" : t("\(online)/\(all.count) 在線", "\(online) of \(all.count) online"),
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t, s: s)
            if entry.ledger == nil { NoLedger(t: t) }
            else if all.isEmpty { Notice(title: t("沒有機器", "No machines"), detail: t("在 ComputAI 的 [machines] 設定加入電腦。", "Add computers to ComputAI's [machines] settings.")) }
            else {
                Grid(alignment: .trailing, horizontalSpacing: (large ? 12 : 10) * s, verticalSpacing: (large ? (shown.count > 8 ? 9 : 16) : 2.5) * s) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text("CPU"); Text("GPU"); Text(t("記憶體", "Memory")); Text(t("功耗", "Power"))
                    }.font(.system(size: 10 * s)).foregroundStyle(.secondary)
                    ForEach(shown, id: \.name) { machine in
                        GridRow {
                            HStack(spacing: 6 * s) {
                                Circle().strokeBorder(machine.online ? Ink.good : .secondary, lineWidth: machine.online ? 4 * s : 1.2 * s).frame(width: 7 * s, height: 7 * s)
                                Text(machine.name).lineLimit(1).truncationMode(.middle)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            if machine.online {
                                load(machine.cpu, hot: 80, s); load(machine.gpu, hot: 101, s); load(machine.memory, hot: 90, s)
                                Text(machine.watts.map { "\($0) W" } ?? "–").foregroundStyle(machine.watts == nil ? Ink.secondary : .primary)
                            } else {
                                Text(""); Text(""); Text("")
                                Text(t("離線", "Offline"))
                            }
                        }.foregroundStyle(machine.online ? Ink.primary : .secondary).accessibilityElement(children: .combine)
                    }
                }.font(.system(size: (large ? 13 : 11) * s)).monospacedDigit().lineLimit(1)
                Spacer(minLength: 0)
                if hidden > 0 {
                    let off = all.count - online - shown.filter { !$0.online }.count
                    Text(off > 0 ? t("另有 \(hidden) 台，其中 \(off) 台離線", "\(hidden) more, \(off) offline") : t("另有 \(hidden) 台", "\(hidden) more"))
                        .font(.system(size: 10 * s)).foregroundStyle(.secondary)
                }
            }
        }
    }
    private func rank(_ machine: Ledger.Machine) -> Int {
        machine.online ? 1 + max(machine.cpu, machine.gpu ?? 0, machine.memory ?? 0) : 0
    }
    @ViewBuilder private func load(_ value: Int?, hot: Int, _ s: CGFloat) -> some View {
        if let value, value >= hot { Status(text: "\(value)%", level: .warn) }
        else { Text(value.map { "\($0)%" } ?? "–").foregroundStyle(value == nil ? Ink.secondary : .primary) }
    }
}

struct DeviceSpendTile: View {
    let entry: Entry
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget)
    }
    func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        return VStack(alignment: .leading, spacing: 6 * s) {
            WidgetHeader(title: t("各機器花費", "Spend by Computer"), source: "ComputAI",
                         trailing: entry.ledger.map { t("本月 \(dollars($0.monthUSD))", "This month \(dollars($0.monthUSD))") } ?? "",
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t, s: s)
            if let ledger = entry.ledger {
                let used = ledger.devices.filter { $0.usd >= 0.5 }
                if used.isEmpty {
                    Notice(title: t("本月還沒有用量", "No usage yet this month"), detail: t("已檢查 \(ledger.devices.count) 台電腦。", "\(ledger.devices.count) computer\(ledger.devices.count == 1 ? "" : "s") checked."))
                } else {
                    let top = used[0].usd
                    Spacer(minLength: 0)
                    ForEach(used.prefix(4), id: \.name) { device in
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text(device.name).lineLimit(1).truncationMode(.middle)
                                if device.stale { Image(systemName: "clock").imageScale(.small).foregroundStyle(.secondary) }
                            }.frame(width: 100 * s, alignment: .leading)
                            GeometryReader { g in
                                Capsule().fill(Color.accentColor.opacity(device.stale ? 0.45 : 1)).frame(width: max(7, g.size.width * device.usd / top))
                            }.frame(height: 7 * s)
                            Text(dollars(device.usd)).fontWeight(.semibold).monospacedDigit().lineLimit(1).frame(width: 56 * s, alignment: .trailing)
                        }.font(.system(size: 13 * s)).accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                    let rest = used.dropFirst(4), idle = ledger.devices.count - used.count
                    let notes = [rest.isEmpty ? nil : t("另 \(rest.count) 台 \(dollars(rest.map(\.usd).reduce(0, +)))", "\(rest.count) more, \(dollars(rest.map(\.usd).reduce(0, +)))"),
                                 idle == 0 ? nil : t("\(idle) 台沒有用量", "\(idle) unused")].compactMap { $0 }
                    HStack(spacing: 4) {
                        Text(notes.joined(separator: " · "))
                        Spacer(minLength: 0)
                        if used.prefix(4).contains(where: \.stale) { Image(systemName: "clock").imageScale(.small); Text(t("目前離線", "Not reporting now")) }
                    }.font(.system(size: 10 * s)).foregroundStyle(.secondary).lineLimit(1)
                }
            } else { NoLedger(t: t) }
        }
    }
}

struct TrendTile: View {
    let entry: Entry
    var tokens = false
    @Environment(\.widgetFamily) var family

    private var small: Bool { family == .systemSmall }
    private var days: [Ledger.Day] { (tokens ? entry.ledger?.tokenDays : entry.ledger?.days) ?? [] }

    var body: some View {
        let t = entry.t
        let peak = days.map(\.total).max() ?? 0
        let today = (tokens ? days.last?.total : entry.ledger?.todayUSD) ?? 0
        let old = age(entry.ledger?.updatedAt, at: entry.date).flatMap { $0 > 900 ? $0 : nil }
        let title = tokens ? t("14 天 Token", "14-Day Tokens") : t("14 天花費", "14-Day Spend")
        VStack(alignment: .leading, spacing: small ? 5 : 6) {
            WidgetHeader(title: title, source: small ? "" : "ComputAI",
                         trailing: small || peak == 0 ? "" : t("今日 \(value(today)) · 14 天 \(value(days.map(\.total).reduce(0, +)))",
                                                               "Today \(value(today)) · Total \(value(days.map(\.total).reduce(0, +)))"),
                         updatedAt: small ? nil : entry.ledger?.updatedAt, date: entry.date, t: t)
            if entry.ledger == nil {
                NoLedger(t: t)
            } else if days.isEmpty {
                Notice(title: t("還沒有每日資料", "No daily data yet"), detail: t("ComputAI 統計後會自動出現。", "It appears once ComputAI has counted a day."))
            } else if peak == 0 {
                Notice(title: t("最近 14 天沒有用量", "No usage in 14 days"), detail: t("有新用量時會自動出現。", "New usage shows up here on its own."))
            } else {
                bars(peak: peak)
                if small {
                    legend
                    Group {
                        if let old { Status(text: t("\(t.age(old))前", "\(t.age(old)) old"), level: .warn) }
                        else { Text(t("今日 \(value(today))", "Today \(value(today))")).fontWeight(.medium) }
                    }.font(.system(size: 11)).lineLimit(1)
                } else {
                    HStack(spacing: 6) {
                        Text(days.first?.day ?? "")
                        Spacer()
                        legend
                        Spacer()
                        Text(t("今日", "Today"))
                    }.font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }.containerBackground(.background, for: .widget)
    }

    private func parts(_ day: Ledger.Day) -> [(Ink, Double)] {
        [(.other, day.other ?? 0), (.gemini, day.gemini ?? 0), (.codex, day.codex), (.claude, day.claude)].filter { $0.1 > 0 }
    }

    /// Stacked by provider, Claude at the bottom. Only the highest day carries its value; today is lighter because it isn't over.
    private func bars(peak: Double) -> some View {
        let highest = days.lastIndex { $0.total == peak } ?? 0
        return GeometryReader { g in
            let room = g.size.height - 13
            let step = g.size.width / CGFloat(days.count)
            ZStack(alignment: .topLeading) {
                HStack(alignment: .bottom, spacing: small ? 2 : 4) {
                    ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                        VStack(spacing: 1) {
                            ForEach(Array(parts(day).enumerated()), id: \.offset) { _, part in
                                Rectangle().fill(part.0).frame(height: max(1, room * part.1 / peak - 1))
                            }
                        }
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2.5, topTrailingRadius: 2.5))
                        .opacity(index == days.count - 1 ? 0.6 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .accessibilityElement().accessibilityLabel("\(day.day) \(value(day.total))")
                    }
                }
                Text(value(peak)).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).fixedSize()
                    .frame(width: 60).offset(x: min(g.size.width - 60 + (small ? 14 : 12), max(-14, step * (CGFloat(highest) + 0.5) - 30)))
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.2)).frame(height: 1).offset(y: 1) }
        }
    }

    private var legend: some View {
        HStack(spacing: small ? 6 : 8) {
            key("Claude", .claude)
            key("Codex", .codex)
            if days.contains(where: { ($0.gemini ?? 0) > 0 }) { key("Gemini", .gemini) }
            if days.contains(where: { ($0.other ?? 0) > 0 }) { key(entry.t("其他", "Other"), .other) }
        }.font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func key(_ name: String, _ ink: Ink) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1.5).fill(ink).frame(width: 6, height: 6)
            Text(name)
        }
    }

    private func value(_ amount: Double) -> String {
        tokens ? amount.formatted(.number.notation(.compactName).precision(.significantDigits(1...3))) : dollars(amount)
    }
}

struct PaceStatus: View {
    let window: AccountPace.Window
    let t: Words
    var short = false
    var body: some View {
        let resets = t.span(window.resetsIn)
        if window.runsOutIn == 0 {
            Status(text: short ? t("已用完", "Used up") : t("已用完 · \(resets)後重置", "Used up · resets in \(resets)"), level: .bad)
        } else if let out = window.runsOutIn {
            Status(text: short ? t("\(t.shortSpan(out))後用完", "Out in \(t.shortSpan(out))")
                               : t("\(t.span(out))後用完 · \(resets)後重置", "Out in \(t.span(out)) · resets in \(resets)"), level: .warn)
        } else {
            Status(text: short ? t("撐得到", "On track") : t("\(resets)後重置", "Resets in \(resets)"))
        }
    }
}

struct PaceTile: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget)
    }
    func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        let large = family == .systemLarge
        let old = entry.accounts.filter { $0.needsUpdate(at: entry.date) }.count
        let late = entry.accounts.filter { !$0.needsUpdate(at: entry.date) && pace($0)?.windows.contains { $0.runsOutIn != nil } == true }.count
        let summary = [late > 0 ? t("\(late) 個會提早用完", "\(late) run\(late == 1 ? "s" : "") out early") : nil,
                       old > 0 ? t("\(old) 個未更新", "\(old) not updated") : nil].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: (large ? 7 : 5.5) * s) {
            WidgetHeader(title: t("額度速度", "Limit Pace"), source: entry.accounts.isEmpty ? "" : t("剩餘 %", "% left"),
                         trailing: entry.accounts.isEmpty ? "" : summary.isEmpty ? t("都撐得到重置", "All on track") : summary,
                         level: entry.accounts.isEmpty ? .plain : summary.isEmpty ? .good : .warn,
                         updatedAt: old > 0 && old == entry.accounts.count ? entry.accounts.compactMap { $0.usage?.updatedAt }.max() : nil,
                         date: entry.date, t: t, s: s)
            if entry.accounts.isEmpty { NoAccounts(t: t) }
            ForEach(entry.accounts) { account in
                if large {
                    if account.id != entry.accounts.first?.id { Divider() }
                    AccountBlock(account: account, entry: entry, s: s) {
                        let windows = pace(account)?.windows ?? []
                        if windows.isEmpty { Text(t("已重置，等待新資料", "Reset, waiting for new data")).foregroundStyle(.secondary) }
                        ForEach(Array(windows.enumerated()), id: \.offset) { _, window in row(account, window, s) }
                    }
                } else { line(account, s) }
            }
            Spacer(minLength: 0)
            if large && old < entry.accounts.count { MarkLegend(t: t, s: s) }
        }
    }
    private func pace(_ account: Account) -> AccountPace? { entry.pace.first { $0.id == account.id } }

    private func row(_ account: Account, _ window: AccountPace.Window, _ s: CGFloat) -> some View {
        let old = account.needsUpdate(at: entry.date)
        return HStack(spacing: 6 * s) {
            Text(entry.t.shortWindow(window.title)).lineLimit(1).frame(width: 42 * s, alignment: .leading)
            meter(account, window, old, s)
            Group {
                // An old percentage says nothing about where the account is heading now.
                if old { Status(text: entry.t("無法預測", "No forecast")) } else { PaceStatus(window: window, t: entry.t, short: true) }
            }.frame(width: 98 * s, alignment: .trailing)
        }.foregroundStyle(old ? Ink.secondary : .primary).accessibilityElement(children: .combine)
    }
    /// The medium widget: one line per account, showing its most urgent window.
    private func line(_ account: Account, _ s: CGFloat) -> some View {
        let t = entry.t, old = account.needsUpdate(at: entry.date)
        let window = pace(account).map { $0.windows[min($0.worst, $0.windows.count - 1)] }
        return HStack(spacing: 6 * s) {
            AccountName(account: account, name: shortName(account, in: entry.accounts), s: s).frame(width: 82 * s, alignment: .leading)
            if let window {
                Text(t.shortWindow(window.title)).foregroundStyle(.secondary).lineLimit(1).frame(width: 40 * s, alignment: .leading)
                meter(account, window, old, s)
            } else {
                Text(account.usage == nil ? t("尚無額度資料", "No quota read yet") : t("已重置，等待新資料", "Reset, waiting for new data")).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            Group {
                if old { Status(text: attention(account, at: entry.date, t: t), level: .warn) }
                else if let window { PaceStatus(window: window, t: t, short: true) }
            }.frame(width: 98 * s, alignment: .trailing)
        }.font(.system(size: 11 * s)).accessibilityElement(children: .combine)
    }
    @ViewBuilder private func meter(_ account: Account, _ window: AccountPace.Window, _ old: Bool, _ s: CGFloat) -> some View {
        QuotaBar(left: window.percentLeft, ink: Ink(provider: account.provider), timeLeft: old ? nil : 100 - window.elapsedPercent, old: old).frame(height: 5 * s)
        Text(percent(window.percentLeft)).fontWeight(.semibold).monospacedDigit().lineLimit(1)
            .foregroundStyle(old ? Ink.secondary : window.percentLeft < 15 ? .bad : .primary).frame(width: 34 * s, alignment: .trailing)
    }
}

struct MachinesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAIMachines", provider: Provider()) { MachinesTile(entry: $0) }
            .configurationDisplayName("機器 · Machines")
            .description("每台機器的在線狀態與負載。 Which machines are online, with live load and power.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
struct DeviceSpendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAIDeviceSpend", provider: Provider()) { DeviceSpendTile(entry: $0) }
            .configurationDisplayName("各機器花費 · Spend by Computer")
            .description("本月每台電腦的花費，以 API 價格換算。 This month per computer at API prices.")
            .supportedFamilies([.systemMedium])
    }
}
struct TrendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAITrend", provider: Provider()) { TrendTile(entry: $0) }
            .configurationDisplayName("14 天花費 · 14-Day Spend")
            .description("最近 14 天每日花費，以 API 價格換算。 Daily spend for 14 days at API prices.")
            .supportedFamilies([.systemMedium])
    }
}
struct PaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAIPace", provider: Provider()) { PaceTile(entry: $0) }
            .configurationDisplayName("額度速度 · Limit Pace")
            .description("照目前速度，額度會不會在重置前用完。 Whether each quota lasts until it resets.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
