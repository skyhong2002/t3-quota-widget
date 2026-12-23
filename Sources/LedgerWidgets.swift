import SwiftUI
import WidgetKit

// Widgets drawn from the running ComputAI dashboard (computai --web): machines, spend per device and
// the last 14 days. Limit Pace (額度速度) is projected from the T3 quotas of every account.

struct NoLedger: View {
    let t: Words
    var body: some View {
        Notice(title: t("需要 ComputAI", "Needs ComputAI"),
               detail: t("提供花費與機器資料的選用工具。請在終端機執行 computai --web", "An optional tool for spend and machine data. In Terminal, run computai --web"))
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
        let old = isStale(entry.ledger?.updatedAt, at: entry.date)
        let hot = old ? 0 : all.filter(isHot).count
        // Machines under load first, offline ones last. Past what fits at a readable size, the rest are counted.
        let sorted = all.filter { !old && isHot($0) } + all.filter { $0.online && (old || !isHot($0)) } + all.filter { !$0.online }
        let room = large ? 11 : 6
        let shown = all.count <= room ? sorted : Array(sorted.prefix(room - 1))
        let rest = sorted.dropFirst(shown.count), off = rest.filter { !$0.online }
        let count = t("\(online)/\(all.count) 在線", "\(online) of \(all.count) online")
        return VStack(alignment: .leading, spacing: (large ? 10 : 5) * s) {
            WidgetHeader(title: t("機器", "Machines"), source: "ComputAI",
                         trailing: all.isEmpty ? "" : hot == 0 ? count : t("\(hot) 台負載高 · \(count)", "\(hot) under load · \(count)"), level: hot > 0 ? .warn : .plain,
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t, s: s)
            if entry.ledger == nil { NoLedger(t: t) }
            else if all.isEmpty { Notice(title: t("沒有機器", "No machines"), detail: t("在 ComputAI 的 [machines] 設定加入機器。", "Add machines to ComputAI's [machines] settings.")) }
            else {
                Grid(alignment: .trailing, horizontalSpacing: (large ? 12 : 10) * s, verticalSpacing: (large ? (shown.count > 8 ? 9 : 16) : 2.5) * s) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text("CPU"); Text("GPU"); Text(t("記憶體", "Memory")); Text(t("功耗", "Power"))
                    }.font(.system(size: 10 * s)).foregroundStyle(Ink.secondary)
                    ForEach(shown, id: \.name) { machine in
                        GridRow {
                            HStack(spacing: 6 * s) {
                                Circle().strokeBorder(machine.online && !old ? Ink.good : .secondary, lineWidth: machine.online && !old ? 4 * s : 1.2 * s).frame(width: 7 * s, height: 7 * s)
                                Text(machine.name).lineLimit(1).truncationMode(.middle)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            if machine.online {
                                load(machine.cpu, hot: old ? 101 : 80, old); load(machine.gpu, hot: 101, old); load(machine.memory, hot: old ? 101 : 90, old)
                                Text(machine.watts.map { "\($0) W" } ?? "–").foregroundStyle(machine.watts == nil || old ? Ink.secondary : .primary)
                            } else {
                                Text(""); Text(""); Text("")
                                Text(t("離線", "Offline"))
                            }
                        }.foregroundStyle(machine.online && !old ? Ink.primary : .secondary).accessibilityElement(children: .combine)
                    }
                }.font(.system(size: (large ? 13 : 11) * s)).monospacedDigit().lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    if !rest.isEmpty {
                        Text(off.isEmpty ? t("另有 \(rest.count) 台", "\(rest.count) more") : t("另有 \(rest.count) 台 · 離線：", "\(rest.count) more · offline: ") + off.map(\.name).joined(separator: ", ")).truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                    if !old { Text(t.updated(entry.ledger?.updatedAt)).layoutPriority(1) }
                }.font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(1)
            }
        }
    }
    private func isHot(_ machine: Ledger.Machine) -> Bool { machine.online && (machine.cpu >= 80 || (machine.memory ?? 0) >= 90) }
    @ViewBuilder private func load(_ value: Int?, hot: Int, _ old: Bool) -> some View {
        if let value, value >= hot { Status(text: "\(value)%", level: .warn) }
        else { Text(value.map { "\($0)%" } ?? "–").foregroundStyle(value == nil || old ? Ink.secondary : .primary) }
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
            WidgetHeader(title: t("各機器花費", "Spend by Machine"), source: entry.ledger == nil ? "" : t("以 API 價格換算", "at API prices"),
                         trailing: entry.ledger.map { t("本月 \(dollars($0.monthUSD))", "This month \(dollars($0.monthUSD))") } ?? "",
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t, s: s)
            if let ledger = entry.ledger {
                let used = ledger.devices.filter { $0.usd >= 0.5 }
                if used.isEmpty {
                    Notice(title: t("本月還沒有用量", "No usage yet this month"), detail: t("已檢查 \(ledger.devices.count) 台機器。", "\(ledger.devices.count) machine\(ledger.devices.count == 1 ? "" : "s") checked."))
                } else {
                    let top = used[0].usd, old = isStale(ledger.updatedAt, at: entry.date)
                    Spacer(minLength: 0)
                    ForEach(used.prefix(4), id: \.name) { device in
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text(device.name).lineLimit(1).truncationMode(.middle)
                                if device.stale { Image(systemName: "clock").imageScale(.small).foregroundStyle(Ink.secondary) }
                            }.frame(width: 100 * s, alignment: .leading)
                            GeometryReader { g in
                                Capsule().fill(old || device.stale ? Ink.old : .accent).frame(width: max(7, g.size.width * device.usd / top))
                            }.frame(height: 7 * s)
                            Text(dollars(device.usd)).fontWeight(.semibold).monospacedDigit().foregroundStyle(old ? Ink.secondary : .primary).lineLimit(1).frame(width: 56 * s, alignment: .trailing)
                        }.font(.system(size: 13 * s)).accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                    let rest = used.dropFirst(4), idle = ledger.devices.count - used.count
                    let loose = ledger.monthUSD - ledger.devices.map(\.usd).reduce(0, +)
                    let notes = [rest.isEmpty ? nil : t("另 \(rest.count) 台 \(dollars(rest.map(\.usd).reduce(0, +)))", "\(rest.count) more, \(dollars(rest.map(\.usd).reduce(0, +)))"),
                                 idle == 0 ? nil : t("\(idle) 台沒有用量", "\(idle) unused"),
                                 loose < 1 ? nil : t("未歸屬 \(dollars(loose))", "\(dollars(loose)) not assigned")].compactMap { $0 }
                    HStack(spacing: 4) {
                        Text(notes.joined(separator: " · "))
                        Spacer(minLength: 0)
                        if used.prefix(4).contains(where: \.stale) { Image(systemName: "clock").imageScale(.small); Text(t("目前未回報", "Not reporting now")) }
                        else if !old { Text(t.updated(ledger.updatedAt)) }
                    }.font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(1)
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
            WidgetHeader(title: title, source: small || entry.ledger == nil ? "" : tokens ? t("含快取", "incl. cached") : t("以 API 價格換算", "at API prices"),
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
                bars(peak: peak, old: old != nil)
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
                    }.font(.system(size: 10)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
            }
        }.containerBackground(.background, for: .widget)
    }

    private func parts(_ day: Ledger.Day) -> [(Ink, Double)] {
        [(.other, day.other ?? 0), (.gemini, day.gemini ?? 0), (.codex, day.codex), (.claude, day.claude)].filter { $0.1 > 0 }
    }

    /// Stacked by provider, Claude at the bottom. Only the highest day carries its value; today is lighter because it isn't over.
    private func bars(peak: Double, old: Bool) -> some View {
        let highest = days.lastIndex { $0.total == peak } ?? 0
        return GeometryReader { g in
            let room = g.size.height - 13
            let step = g.size.width / CGFloat(days.count)
            ZStack(alignment: .topLeading) {
                HStack(alignment: .bottom, spacing: small ? 2 : 4) {
                    ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                        VStack(spacing: 1) {
                            ForEach(Array(parts(day).enumerated()), id: \.offset) { _, part in
                                Rectangle().fill(tone(part.0, old)).frame(height: max(1, room * part.1 / peak - 1))
                            }
                        }
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2.5, topTrailingRadius: 2.5))
                        .opacity(index == days.count - 1 ? 0.6 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .accessibilityElement().accessibilityLabel("\(day.day) \(value(day.total))")
                    }
                }
                Text(value(peak)).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.secondary).fixedSize()
                    .frame(width: 60).offset(x: min(g.size.width - 60 + (small ? 14 : 12), max(-14, step * (CGFloat(highest) + 0.5) - 30)))
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.2)).frame(height: 1).offset(y: 1) }
        }
    }

    /// Old data keeps its provider split but loses its color, like an old quota.
    private func tone(_ ink: Ink, _ old: Bool) -> AnyShapeStyle {
        guard old else { return AnyShapeStyle(ink) }
        let strength = switch ink { case .claude: 0.75; case .codex: 0.45; case .gemini: 0.28; default: 0.15 }
        return AnyShapeStyle(Color.primary.opacity(strength))
    }

    private var legend: some View {
        HStack(spacing: small ? 6 : 8) {
            key("Claude", .claude)
            key("Codex", .codex)
            if days.contains(where: { ($0.gemini ?? 0) > 0 }) { key("Gemini", .gemini) }
            if days.contains(where: { ($0.other ?? 0) > 0 }) { key(entry.t("其他", "Other"), .other) }
        }.font(.system(size: 10)).foregroundStyle(Ink.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func key(_ name: String, _ ink: Ink) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1.5).fill(tone(ink, isStale(entry.ledger?.updatedAt, at: entry.date))).frame(width: 6, height: 6)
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
    var compact = false
    var body: some View {
        let resets = t.span(window.resetsIn)
        if window.runsOutIn == 0 {
            Status(text: short ? t("已用完", "Used up") : t("已用完 · \(resets)後重置", "Used up · resets in \(resets)"), level: .bad)
        } else if let out = window.runsOutIn {
            Status(text: short ? t("\(t.shortSpan(out))後用完", "Out in \(t.shortSpan(out))")
                               : t("\(compact ? t.shortSpan(out) : t.span(out))後用完 · \(resets)後重置", "Out in \(compact ? t.shortSpan(out) : t.span(out)) · resets in \(resets)"), level: .warn)
        } else {
            Status(text: short ? t("夠用", "On track") : t("\(resets)後重置", "Resets in \(resets)"))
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
        let summary = Summary(entry), stale = oldSummary(entry)
        return VStack(alignment: .leading, spacing: (large ? 7 : 5.5) * s) {
            WidgetHeader(title: t("額度速度", "Limit Pace"), source: entry.accounts.isEmpty ? "" : t("剩餘 %", "% left"),
                         trailing: entry.accounts.isEmpty ? "" : stale ?? (summary.named.isEmpty ? t("都夠用到重置", "All on track") : summary.named), short: stale ?? summary.counts,
                         level: entry.accounts.isEmpty ? .plain : summary.level, date: entry.date, t: t, s: s)
            if entry.accounts.isEmpty { NoAccounts(t: t) }
            ForEach(entry.accounts) { account in
                if large {
                    if account.id != entry.accounts.first?.id { Divider() }
                    AccountBlock(account: account, entry: entry, s: s) {
                        let windows = entry.pace(account)?.windows ?? []
                        if windows.isEmpty { Text(t("已過重置時間，等待新資料", "Reset time passed, waiting for data")).foregroundStyle(Ink.secondary) }
                        ForEach(Array(windows.enumerated()), id: \.offset) { _, window in row(account, window, s) }
                    }
                } else { line(account, s) }
            }
            Spacer(minLength: 0)
            if large && !entry.accounts.isEmpty && !entry.allOld {
                HStack { MarkLegend(t: t, s: s); Spacer(minLength: 0); Text(t.updated(entry.newestCheck)).font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(1) }
            }
        }
    }

    private func row(_ account: Account, _ window: AccountPace.Window, _ s: CGFloat) -> some View {
        let old = account.needsUpdate(at: entry.date)
        return HStack(spacing: 6 * s) {
            Text(entry.t.shortWindow(window.title)).lineLimit(1).frame(width: 44 * s, alignment: .leading)
            meter(account, window, old, s)
            Group {
                // An old percentage says nothing about where the account is heading now.
                if old { Status(text: entry.t("\(entry.t.age(window.resetsIn))後重置", "Resets in \(entry.t.age(window.resetsIn))")) } else { PaceStatus(window: window, t: entry.t, short: true) }
            }.frame(width: 92 * s, alignment: .trailing)
        }.foregroundStyle(old ? Ink.secondary : .primary).accessibilityElement(children: .combine)
    }
    /// The medium widget: one line per account, showing its most urgent window.
    private func line(_ account: Account, _ s: CGFloat) -> some View {
        let t = entry.t, old = account.needsUpdate(at: entry.date)
        let more = old ? 0 : max(0, (entry.pace(account)?.windows.filter { $0.runsOutIn != nil }.count ?? 0) - 1)
        let window = entry.pace(account).map { $0.windows[min($0.worst, $0.windows.count - 1)] }
        return HStack(spacing: 6 * s) {
            AccountName(account: account, name: shortName(account, in: entry.accounts), s: s).frame(width: 82 * s, alignment: .leading)
            if let window {
                HStack(spacing: 4 * s) {
                    Text(t.shortWindow(window.title)).foregroundStyle(Ink.secondary)
                    // Other windows of this account that also run out early.
                    if more > 0 { Text("+\(more)").fontWeight(.medium).foregroundStyle(Ink.warn).accessibilityLabel(t("另有 \(more) 個額度也會提早用完", "\(more) more run out early")) }
                }.lineLimit(1).frame(width: 60 * s, alignment: .leading)
                meter(account, window, old, s)
            } else {
                Text(old ? t.place(account.staleReason) : t("已過重置時間", "Reset time passed")).foregroundStyle(Ink.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            Group {
                if let window, entry.allOld, account.staleReason == nil { Status(text: t("\(t.age(window.resetsIn))後重置", "Resets in \(t.age(window.resetsIn))")) }
                else if old { Status(text: attention(account, at: entry.date, t: t), level: .warn) }
                else if let window { PaceStatus(window: window, t: t, short: true) }
            }.frame(width: 94 * s, alignment: .trailing)
        }.font(.system(size: 11.5 * s)).accessibilityElement(children: .combine)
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
            .configurationDisplayName("各機器花費 · Spend by Machine")
            .description("本月每台機器的花費，以 API 價格換算。 This month per machine at API prices.")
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
