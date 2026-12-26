import SwiftUI
import WidgetKit

// Widgets drawn from the running ComputAI dashboard (computai --web): machines, spend per device and
// the last 14 days. Limit Pace (用量步調) is projected from the T3 quotas of every account.

/// Link to installation only when the card explicitly offers a download.
func setupLink(_ entry: Entry, needsDashboard: Bool = true) -> URL? {
    guard entry.spend == nil, !needsDashboard || entry.ledger == nil else { return nil }
    return URL(string: "https://github.com/Sean-Hawks/computai")
}
/// Two different situations: ComputAI's command line already works and only the dashboard is missing, or there is no ComputAI yet.
struct NoLedger: View {
    let entry: Entry
    var small = false
    var k: CGFloat = 1
    var body: some View {
        let t = entry.t
        if entry.spend != nil {
            Notice(title: t("儀表板未啟動", "Dashboard not running"), detail: t("在終端機執行：", "Run in Terminal:"), command: "computai --web", k: k)
        } else {
            Notice(title: t("需要 ComputAI", "Needs ComputAI"), detail: small ? t("統計花費的選用工具。", "Optional tool that tracks spend.") : t("統計花費與機器狀態的選用工具。", "An optional tool that tracks spend and machines."), action: t("開啟下載頁", "Open download page"), k: k)
        }
    }
}

struct MachinesTile: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget).widgetURL(setupLink(entry))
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
        let room = large ? 12 : 6
        let shown = all.count <= room ? sorted : Array(sorted.prefix(room - 1))
        let rest = sorted.dropFirst(shown.count), off = rest.filter { !$0.online }, more = rest.count - off.count
        let notes = [off.isEmpty ? nil : t("\(off.count) 台離線：", "\(off.count) offline: ") + off.map(\.name).joined(separator: ", "),
                     more == 0 ? nil : t("另 \(more) 台在線", "\(more) more online")].compactMap { $0 }
        let count = t("\(online)/\(all.count) 在線", "\(online) of \(all.count) online")
        return VStack(alignment: .leading, spacing: (large ? 10 : 5) * s) {
            WidgetHeader(title: t("機器", "Machines"), sources: ["ComputAI"], figure: all.isEmpty || old ? "" : count, alerts: reasons(sorted.prefix(hot), t),
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t, s: s)
            if entry.ledger == nil { NoLedger(entry: entry, k: large ? 1.25 : 1) }
            else if all.isEmpty { Notice(title: t("沒有機器", "No machines"), detail: t("在 ComputAI 的 [machines] 設定加入機器。", "Add machines to ComputAI's [machines] settings.")) }
            else {
                Grid(alignment: .trailing, horizontalSpacing: (large ? 12 : 10) * s, verticalSpacing: (large ? (shown.count > 8 ? 8.5 : 19) : 2.5) * s) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text("CPU"); Text("GPU"); Text(t("記憶體", "Memory")); Text(t("功耗", "Power"))
                    }.font(.system(size: 10 * s)).foregroundStyle(Ink.secondary)
                    ForEach(shown, id: \.name) { machine in
                        GridRow {
                            HStack(spacing: 6 * s) {
                                // Filled is online, a ring is offline, a clock is unknown because the data is old.
                                if old { Image(systemName: "clock").font(.system(size: 8 * s)).frame(width: 7 * s) }
                                else { Circle().strokeBorder(machine.online ? Ink.good : .secondary, lineWidth: machine.online ? 4 * s : 1.2 * s).frame(width: 7 * s, height: 7 * s) }
                                Text(machine.name).lineLimit(1).truncationMode(.middle)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            if machine.online {
                                load(machine.cpu, hot: old ? 101 : 80, old); load(machine.gpu, hot: old ? 101 : 95, old); load(machine.memory, hot: old ? 101 : 90, old)
                                Text(machine.watts.map { "\($0) W" } ?? "–").foregroundStyle(machine.watts == nil || old ? Ink.secondary : .primary)
                            } else {
                                Text(""); Text(""); Text("")
                                Text(t("離線", "Offline"))
                            }
                        }.foregroundStyle(machine.online && !old ? Ink.primary : .secondary).accessibilityElement(children: .combine)
                    }
                }.font(.system(size: (large ? (shown.count > 8 ? 13 : 15) : 11) * s)).monospacedDigit().lineLimit(1)
                Spacer(minLength: 0)
                Footer(updatedAt: entry.ledger?.updatedAt, source: "ComputAI", date: entry.date, t: t, s: s) { _ in Text(notes.joined(separator: " · ")) }
            }
        }
    }
    /// The first machine under load and why, then how many more.
    private func reasons(_ hot: ArraySlice<Ledger.Machine>, _ t: Words) -> [String] {
        guard let first = hot.first else { return [] }
        let why = first.cpu >= 80 ? "CPU \(first.cpu)%" : (first.gpu ?? 0) >= 95 ? "GPU \(first.gpu ?? 0)%" : t("記憶體 \(first.memory ?? 0)%", "memory \(first.memory ?? 0)%")
        return [(hot.count > 1 ? t("\(hot.count) 台需注意：", "\(hot.count) to check: ") : "") + "\(first.name) \(why)", t("\(hot.count) 台需注意", "\(hot.count) need\(hot.count == 1 ? "s" : "") attention")]
    }
    private func isHot(_ machine: Ledger.Machine) -> Bool { machine.online && (machine.cpu >= 80 || (machine.gpu ?? 0) >= 95 || (machine.memory ?? 0) >= 90) }
    @ViewBuilder private func load(_ value: Int?, hot: Int, _ old: Bool) -> some View {
        if let value, value >= hot { Status(text: "\(value)%", level: .warn) }
        else { Text(value.map { "\($0)%" } ?? "–").foregroundStyle(value == nil || old ? Ink.secondary : .primary) }
    }
}

struct DeviceSpendTile: View {
    let entry: Entry
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget).widgetURL(setupLink(entry))
    }
    func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        return VStack(alignment: .leading, spacing: 6 * s) {
            WidgetHeader(title: t("各機器花費", "Spend by Machine"), sources: entry.ledger == nil ? [] : [t("以 API 價格換算", "at API prices"), "API"],
                         figure: entry.ledger.map { t("本月 \(dollars($0.monthUSD))", "Month \(dollars($0.monthUSD))") } ?? "", alerts: unpricedNotes(entry),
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
                    Footer(updatedAt: ledger.updatedAt, source: "ComputAI", date: entry.date, t: t, s: s) { _ in
                        Text(notes.joined(separator: " · "))
                        if used.prefix(4).contains(where: \.stale) { HStack(spacing: 3) { Image(systemName: "clock").imageScale(.small); Text(t("未回報", "not reporting")) } }
                    }
                }
            } else { NoLedger(entry: entry) }
        }
    }
}

/// Said next to every total that leaves some usage out.
func unpricedNotes(_ entry: Entry) -> [String] {
    guard let count = entry.ledger?.unpricedModels, count > 0 else { return [] }
    return [entry.t("\(count) 個模型未計價", "\(count) model\(count == 1 ? "" : "s") unpriced"), entry.t("\(count) 個未計價", "\(count) unpriced")]
}

struct TrendTile: View {
    let entry: Entry
    var tokens = false
    @Environment(\.widgetFamily) var family
    @Environment(\.widgetRenderingMode) private var mode

    private var small: Bool { family == .systemSmall }
    private var days: [Ledger.Day] { (tokens ? entry.ledger?.tokenDays : entry.ledger?.days) ?? [] }

    var body: some View {
        let t = entry.t
        let peak = days.map(\.total).max() ?? 0
        let today = (tokens ? days.last?.total : entry.ledger?.todayUSD) ?? 0
        let old = entry.ledger != nil && isStale(entry.ledger?.updatedAt, at: entry.date)
        let title = tokens ? t("14 天 Token", "14-Day Tokens") : t("14 天花費", "14-Day Spend")
        let total = value(days.map(\.total).reduce(0, +))
        let sum = t("共 \(total)", "Total \(total)")
        let current = t("今日 \(value(today))", "Today \(value(today))")
        let fullChart = tokens && !small && peak > 0
        let basis = t("含快取", "incl. cached")
        let sources = fullChart ? ["\(basis) · \(sum)", sum] : [t("以 API 價格換算", "at API prices"), "API"]
        VStack(alignment: .leading, spacing: fullChart ? 4 : 5) {
            WidgetHeader(title: title, sources: small || peak == 0 ? [] : sources,
                         figure: small || peak == 0 ? "" : fullChart ? current : sum,
                         alerts: tokens ? [] : unpricedNotes(entry), updatedAt: small ? nil : entry.ledger?.updatedAt, date: entry.date, t: t)
            if entry.ledger == nil {
                NoLedger(entry: entry, small: small)
            } else if days.isEmpty || peak == 0 {
                if days.isEmpty { Notice(title: t("還沒有每日資料", "No daily data yet"), detail: t("ComputAI 統計後會自動出現。", "It appears once ComputAI has counted a day.")) }
                else { Notice(title: t("最近 14 天沒有用量", "No usage in 14 days"), detail: t("有新用量時會自動出現。", "New usage shows up here on its own.")) }
                Footer(updatedAt: entry.ledger?.updatedAt, source: "ComputAI", date: entry.date, t: t, brief: small, showsAge: small) { _ in EmptyView() }
            } else {
                bars(peak: peak, old: old, fullChart: fullChart)
                let now = Text(small ? t("今日 \(value(today))", "Today \(value(today))") : t("今日至今 \(value(today))", "Today so far \(value(today))")).fontWeight(.semibold).foregroundStyle(old ? Ink.secondary : .primary)
                if small {
                    legend
                    Footer(updatedAt: entry.ledger?.updatedAt, source: "ComputAI", date: entry.date, t: t, brief: true, showsAge: true) { _ in now }
                } else if fullChart {
                    let top = days.last { $0.total == peak }?.day ?? ""
                    Footer(updatedAt: entry.ledger?.updatedAt, source: "ComputAI", date: entry.date, t: t, brief: true) { brief in
                        HStack(spacing: 8) {
                            if !brief { Text(days.first?.day ?? "") }
                            legend
                            Text(brief ? t("最高 \(value(peak))", "Peak \(value(peak))") : t("最高 \(top) \(value(peak))", "Peak \(top) \(value(peak))"))
                        }
                    }
                } else {
                    HStack { Text(days.first?.day ?? ""); Spacer(); now }.font(.system(size: 10)).foregroundStyle(Ink.secondary).lineLimit(1)
                    Footer(updatedAt: entry.ledger?.updatedAt, source: "ComputAI", date: entry.date, t: t) { _ in legend }
                }
            }
        }.containerBackground(.background, for: .widget).widgetURL(setupLink(entry))
    }

    private func parts(_ day: Ledger.Day) -> [(Ink, Double)] {
        [(.other, day.other ?? 0), (.gemini, day.gemini ?? 0), (.codex, day.codex), (.claude, day.claude)].filter { $0.1 > 0 }
    }

    /// Medium token charts place the peak in the footer so every row of the plot is available.
    /// Today is lighter in full color because the day is still in progress.
    private func bars(peak: Double, old: Bool, fullChart: Bool) -> some View {
        let highest = days.lastIndex { $0.total == peak } ?? 0
        return GeometryReader { g in
            let room = g.size.height - (fullChart ? 0 : 13)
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
                        .opacity(index == days.count - 1 && !old && mode == .fullColor ? 0.6 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .accessibilityElement().accessibilityLabel("\(day.day) \(value(day.total))")
                    }
                }
                if !fullChart {
                    Text(small ? entry.t("最高 \(value(peak))", "Peak \(value(peak))") : entry.t("最高 \(days[highest].day) \(value(peak))", "Peak \(days[highest].day) \(value(peak))")).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.secondary).fixedSize()
                        .frame(width: 104).offset(x: min(g.size.width - 104 + (small ? 22 : 4), max(small ? -22 : -4, step * (CGFloat(highest) + 0.5) - 52)))
                }
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.2)).frame(height: 1).offset(y: 1) }
        }
    }

    /// Old data keeps its provider split in muted colors.
    private func tone(_ ink: Ink, _ old: Bool) -> AnyShapeStyle {
        old ? AnyShapeStyle(ink.opacity(0.6)) : AnyShapeStyle(ink)
    }

    private var legend: some View {
        HStack(spacing: small ? 4 : 8) {
            key("Claude", "claude")
            key("Codex", "codex")
            if days.contains(where: { ($0.gemini ?? 0) > 0 }) { key("Gemini", "gemini") }
            if days.contains(where: { ($0.other ?? 0) > 0 }) { key(entry.t("其他", "Other"), "other") }
        }.font(.system(size: small ? 9.5 : 10)).foregroundStyle(Ink.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func key(_ name: String, _ provider: String) -> some View {
        HStack(spacing: small ? 2 : 3) {
            // The color of its bars, which a logo's own colors would not show.
            RoundedRectangle(cornerRadius: 1.5).fill(tone(Ink(provider: provider), isStale(entry.ledger?.updatedAt, at: entry.date))).frame(width: 7, height: 7)
            Text(name)
        }
    }

    private func value(_ amount: Double) -> String {
        tokens ? amount.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)).locale(amounts)) : dollars(amount)
    }
}

struct PaceStatus: View {
    let window: LiveWindow
    let t: Words
    var short = false
    var compact = false
    var body: some View {
        // Next to the run-out time, a return more than a day away needs only its days.
        let back = window.resetsIn.map { window.order != nil && compact && $0 >= 86400 ? t.age($0) : t.span($0) }
        let full = words(back)
        // In a narrow English column, "in" goes before the time does.
        ViewThatFits(in: .horizontal) {
            Status(text: full, level: Status.Level(window))
            Status(text: short ? full.replacingOccurrences(of: " in ", with: " ") : full, level: Status.Level(window))
                .minimumScaleFactor(0.85)
        }
    }
    private func words(_ back: String?) -> String {
        let returns = back.map { t("\($0)後恢復", "back in \($0)") } ?? t("重置時間未知", "reset time unknown")
        switch window.outlook {
        case .usedUp:
            guard short else { return t("已用完 · \(returns)", "Used up · \(returns)") }
            return back.map { t("\($0)後恢復", "Back in \($0)") } ?? t("已用完", "Used up")
        case .lapsed:
            return short ? t("可能已用完", "Likely out") : t("可能已用完 · \(returns)", "Likely out · \(returns)")
        case .out(let seconds):
            let out = t("\(t.span(seconds))後用完", "Out in \(t.span(seconds))")
            return short ? out : "\(out) · \(returns)"
        case .lasts where short: return t("夠用", "On track")
        case .unknown where short: return t("無法預測", "No forecast")
        case .lasts: return back.map { t("\($0)後重置", "Resets in \($0)") } ?? t("未提供重置時間", "No reset time")
        case .unknown: return t("無法預測", "No forecast") + " · " + (back.map { t("\($0)後重置", "resets in \($0)") } ?? t("重置時間未知", "reset time unknown"))
        }
    }
}

struct PaceTile: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget).widgetURL(entry.accounts.isEmpty ? openT3 : nil)
    }
    func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        let large = family == .systemLarge
        return VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(overview: t("用量步調", "Limit Pace"), unit: t("剩餘 %", "% left"), entry, s: s)
            if entry.accounts.isEmpty { NoAccounts(t: t, k: large ? 1.25 : 1) } else {
                if large {
                    Spacer(minLength: 5 * s)
                    // Old numbers and a short list both have more to show than what is urgent.
                    if entry.allOld || entry.roomy { AccountList(entry: entry, s: s) } else { windowList(s) }
                    Spacer(minLength: 10 * s)
                } else {
                    ForEach(entry.sorted) { account in
                        Spacer(minLength: 3 * s)
                        line(account, s)
                    }
                    Spacer(minLength: 4 * s)
                }
                Footer(updatedAt: entry.newestCheck, source: "T3 Code", date: entry.date, t: t, act: entry.needsPerson, paused: entry.allOff, s: s) { short in
                    if !(large && entry.roomy), let note = resetNote(short: short) { Text(note) }
                }
            }
        }
    }
    /// Credits belong to individual accounts. Keep their order stable as urgency changes.
    private func resetNote(short: Bool) -> String? {
        let t = entry.t
        let balances = entry.accounts.compactMap { account -> String? in
            guard let credits = account.currentCredits(at: entry.date) else { return nil }
            let name = shortName(account, in: entry.accounts)
            let count = "\(name) \(credits.availableCount)"
            guard !short, credits.availableCount > 0, let expiry = credits.nextExpiresAt,
                  let seconds = age(expiry, at: entry.date) else { return count }
            return count + t("（\(t.span(-seconds))後到期）", " (exp. \(t.span(-seconds)))")
        }
        if !balances.isEmpty {
            return t("重置券  ", "Reset credits  ") + balances.joined(separator: " · ")
        }
        let upcoming = entry.accounts.compactMap { account in
            account.nextReset(at: entry.date).map { (account, $0) }
        }
        guard let (account, quota) = upcoming.min(by: { ($0.1.window.resetsAt ?? "") < ($1.1.window.resetsAt ?? "") }) else { return nil }
        let name = shortName(account, in: entry.accounts)
        return t("下次重置  ", "Next reset  ") + name + (short ? " " : " \(t.shortWindow(quota.title)) ") + t.resetTime(quota.window.resetsAt)
    }

    /// Keep every quota on the same scale, even when there is no forecast yet.
    private func windowList(_ s: CGFloat) -> some View {
        let t = entry.t, sorted = entry.sorted
        return ForEach(sorted) { account in
            if account.id != sorted.first?.id { Spacer(minLength: 3 * s); Divider(); Spacer(minLength: 3 * s) }
            let old = account.needsUpdate(at: entry.date)
            let live = old ? [] : entry.pace(account)
            let rows = account.expired(at: entry.date) ? [] : account.usage?.usageRows ?? []
            VStack(alignment: .leading, spacing: 3 * s) {
                HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
                    AccountName(account: account, name: hasTwin(account, in: entry.accounts) ? account.label : account.label.components(separatedBy: "@")[0], s: s).font(.system(size: 13 * s))
                    if let plan = account.plan {
                        Text(t.plan(plan)).foregroundStyle(Ink.secondary).lineLimit(1)
                    } else if !old {
                        Text(providerName(account.provider)).foregroundStyle(Ink.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if old {
                        attention(account, at: entry.date, t: t).layoutPriority(1)
                    } else if let next = account.nextReset(at: entry.date, prioritizing: live.worst) {
                        let name = rows.count > 1 ? t.shortWindow(next.title) + " " : ""
                        let time = t.resetTime(next.window.resetsAt)
                        let remaining = t.until(next.window.resetsAt, from: entry.date)
                        let label = name + t("重置 ", name.isEmpty ? "Resets " : "resets ")
                        ViewThatFits(in: .horizontal) {
                            Text(label + time + " · " + remaining)
                            Text(label + time)
                            Text(name + time)
                        }.foregroundStyle(Ink.secondary).lineLimit(1).layoutPriority(1)
                    }
                }.font(.system(size: 11 * s))
                ForEach(Array(rows.enumerated()), id: \.offset) { _, quota in
                    let due = isDue(quota, at: entry.date)
                    let window = live.first { $0.title == quota.title }
                    let level = Status.Level(window)
                    HStack(spacing: 6 * s) {
                        Text(t.shortWindow(quota.title)).lineLimit(1).frame(width: (t.english ? 41 : 34) * s, alignment: .leading)
                        QuotaBar(left: due ? 0 : quota.percentLeft, ink: Ink(provider: account.provider), timeLeft: window?.timeLeft, old: old || due, level: level)
                            .frame(height: 9 * s)
                        Text(due ? "–" : percent(quota.percentLeft)).fontWeight(.semibold).monospacedDigit()
                            .foregroundStyle(old ? Ink.secondary : level.number).lineLimit(1).minimumScaleFactor(0.85).frame(width: 36 * s, alignment: .trailing)
                        Group {
                            if let window { PaceStatus(window: window, t: t, short: true) }
                            else { Text(due ? t("等待新資料", "Waiting") : old ? t("上次讀取", "Last read") : t("無法預測", "No forecast")).foregroundStyle(Ink.secondary) }
                        }.frame(width: (t.english ? 94 : 110) * s, alignment: .trailing)
                    }.font(.system(size: 11 * s)).accessibilityElement(children: .combine)
                }
                if account.needsPerson(at: entry.date) {
                    Text(t.step(account.staleReason)).font(.system(size: 11 * s)).lineLimit(1)
                }
            }
        }
    }
    /// Other windows of this account that also run out early.
    private func more(_ account: Account) -> Int {
        account.needsUpdate(at: entry.date) ? 0 : max(0, entry.pace(account).filter { $0.order != nil }.count - 1)
    }

    /// The window to show; none when the account's own reason and next step matter more than an old number.
    private func shown(_ account: Account) -> LiveWindow? {
        if account.staleReason != nil && account.needsPerson(at: entry.date) { return nil }
        // An old projection says nothing now, so it must not choose the window either.
        return account.needsUpdate(at: entry.date) ? entry.pace(account).min { $0.percentLeft < $1.percentLeft } : entry.pace(account).worst
    }
    /// The medium widget: one line per account, showing its most urgent window.
    private func line(_ account: Account, _ s: CGFloat) -> some View {
        let t = entry.t, old = account.needsUpdate(at: entry.date), more = more(account)
        let window = shown(account)
        // Chinese needs a wider column only when a time has two units.
        let longest = entry.accounts.filter { !$0.needsUpdate(at: entry.date) }.compactMap { account -> Int? in
            guard let window = shown(account) else { return nil }
            switch window.outlook {
            case .out(let seconds): return t.span(seconds).count
            case .usedUp: return t.span(window.resetsIn ?? 0).count
            default: return nil
            }
        }.max() ?? 0
        let wide: CGFloat = longest > 8 ? 114 : longest > 5 || entry.allOld ? 107 : 88
        let reset = !old && account.usage?.usageRows.contains { isDue($0, at: entry.date) } == true
        return HStack(spacing: 6 * s) {
            AccountName(account: account, name: shortName(account, in: entry.accounts), s: s).frame(width: 90 * s, alignment: .leading)
            if let window {
                let level = Status.Level(old ? nil : window)
                HStack(spacing: 4 * s) {
                    Text(t.shortWindow(window.title)).foregroundStyle(Ink.secondary)
                    if more > 0 { Text("+\(more)").fontWeight(.medium).foregroundStyle(Ink.warn).accessibilityLabel(t("另有 \(more) 個額度也會提早用完", "\(more) more run out early")) }
                }.lineLimit(1).frame(width: (t.english ? 40 : 34) * s + (entry.accounts.contains { self.more($0) > 0 } ? 18 * s : 0), alignment: .leading)
                QuotaBar(left: window.percentLeft, ink: Ink(provider: account.provider), timeLeft: old ? nil : window.timeLeft, old: old, level: level).frame(height: 8 * s)
                Text(percent(window.percentLeft)).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(old ? Ink.secondary : level.number).frame(width: 36 * s, alignment: .trailing)
                Group {
                    if old && (!entry.allOld || account.staleReason != nil) { attention(account, at: entry.date, t: t) }
                    else if old { Status(text: window.resetsIn.map { t("\(t.span($0))後重置", "Resets \(t.span($0))") } ?? "–") }
                    // Not on track while another of its windows waits for a first reading.
                    else if reset && window.outlook == .lasts { Status(text: t("等待新資料", "Waiting")) }
                    else { PaceStatus(window: window, t: t, short: true) }
                }.frame(width: (t.english ? 86 : wide) * s, alignment: .trailing)
            } else {
                let unread = account.usage == nil || account.staleReason != nil
                let since = t.age(age(account.usage?.updatedAt, at: entry.date) ?? 0)
                Status(text: !old ? t("已過重置時間 · 等待新資料", "Reset time passed · waiting for data") : unread ? t.task(account.staleReason)
                           : account.needsPerson(at: entry.date) ? t("\(since)前的資料，請檢查 T3 Code", "\(since) old, check T3 Code") : t("\(since)前的資料，等待 T3 Code 更新", "\(since) old, waiting for T3 Code"),
                       level: account.needsPerson(at: entry.date) ? .warn : .plain)
                Spacer(minLength: 0)
            }
        }.font(.system(size: 11 * s)).accessibilityElement(children: .combine)
    }
}

struct UpstreamTile: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    private var small: Bool { family == .systemSmall }

    var body: some View {
        let t = entry.t
        let u = entry.ledger?.upstream
        let old = isStale(entry.ledger?.updatedAt, at: entry.date)
        let state = u?.displayState ?? "idle"
        let level: Status.Level = switch state {
        case "limited", "task_fail": .bad
        case "ok", "task_ok": .good
        case "idle", "no_tasks": .plain
        default: .warn
        }
        VStack(alignment: .leading, spacing: small ? 1 : 3) {
            WidgetHeader(title: t("上游狀態", "Upstream"), sources: small ? [] : ["ComputAI"],
                         alerts: small || u == nil ? [] : [stateText(state, t)], level: level,
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t)
            if let u {
                if small {
                    if !old {
                        Status(text: stateText(state, t), level: level).font(.system(size: 10)).minimumScaleFactor(0.75)
                    }
                    headline(u, t, size: 21)
                    Spacer(minLength: 0)
                    counts(u, t, size: 10)
                } else {
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            headline(u, t, size: 25)
                            Spacer(minLength: 0)
                            counts(u, t, size: 11)
                        }.frame(width: 112, alignment: .leading)
                        if let tasks = u.tasks {
                            taskChart(tasks, t)
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                bars(u).frame(maxHeight: .infinity)
                                HStack(spacing: 6) {
                                    Text(t("過去 24 小時", "Last 24 h"))
                                    Spacer(minLength: 0)
                                    if let client = u.client, let probes = u.probes {
                                        Text("4xx \(client) · " + t("非推論", "Other POST") + " \(probes)")
                                    }
                                }.font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                                ForEach(Array(u.models.prefix(2).enumerated()), id: \.offset) { _, m in
                                    HStack(spacing: 6) {
                                        Text(m.model).lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 4)
                                        if m.overloaded > 0 { Text("\(m.overloaded)").foregroundStyle(.orange) }
                                        if m.limited > 0 { Text("\(m.limited)").foregroundStyle(.red) }
                                    }.font(.system(size: 10)).monospacedDigit()
                                }
                            }
                        }
                    }
                }
                Footer(updatedAt: entry.ledger?.updatedAt, source: "ComputAI", date: entry.date, t: t, brief: small) { _ in
                    if small { Text("ComputAI") }
                }
            } else if entry.ledger != nil {
                Notice(title: t("尚無上游資料", "No upstream data"), detail: t("請在 ComputAI 設定 gateway_log。", "Set gateway_log in ComputAI."))
            } else { NoLedger(entry: entry, small: small) }
        }.containerBackground(.background, for: .widget).widgetURL(setupLink(entry))
    }

    private func stateText(_ state: String, _ t: Words) -> String {
        switch state {
        case "task_fail": return t("多次失敗", "Repeated failures")
        case "task_warn": return t("有任務失敗", "Task failures")
        case "task_ok": return t("近期正常", "No recent issues")
        case "retry": return t("有重試", "Retries detected")
        case "signal": return t("請求異常", "Request errors")
        case "no_tasks": return t("無已結束任務", "No finished tasks")
        case "limited": return t("你的帳號被限速", "Your accounts are rate-limited")
        case "overloaded": return t("上游滿載中", "Provider overloaded")
        case "refused": return t("gateway 冷卻中", "Gateway cooling down")
        case "ok": return t("引擎正常", "Gateway OK")
        case "failed": return t("請求失敗", "Request failures")
        case "partial": return t("部分資料缺漏", "Partial data")
        default: return t("沒有流量", "No traffic")
        }
    }
    private func stateColor(_ state: String) -> Color {
        switch state {
        case "limited", "task_fail": return .red
        case "ok", "task_ok": return .green
        case "idle", "no_tasks": return .secondary
        default: return .orange
        }
    }
    @ViewBuilder private func headline(_ u: Ledger.Upstream, _ t: Words, size: CGFloat) -> some View {
        if let d = u.tasks {
            VStack(alignment: .leading, spacing: 0) {
                Text(d.total > 0 ? String(format: "%.1f%%", 100 * Double(d.completed) / Double(d.total)) : "–")
                    .font(.system(size: size, weight: .bold)).foregroundStyle(stateColor(u.displayState))
                    .lineLimit(1).minimumScaleFactor(0.75)
                Text(t("任務完成率 · 24 小時", "Completion · 24 h")).font(.system(size: 9)).foregroundStyle(.secondary)
            }
            Text("\(d.completed)/\(d.total) " + (u.partial == true ? t("部分資料", "partial") : t("已完成", "done")))
                .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.75)
        } else {
            success(u, t, size: size)
            direct(u, t)
        }
    }
    private func taskChart(_ d: Ledger.Upstream.Tasks, _ t: Words) -> some View {
        let peak = Double(max(1, d.hours.map { $0.failed + $0.recovered }.max() ?? 0))
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { g in
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(d.hours.enumerated()), id: \.offset) { _, h in
                        VStack(spacing: 0) {
                            Color.red.frame(height: g.size.height * Double(h.failed) / peak)
                            Color.orange.frame(height: g.size.height * Double(h.recovered) / peak)
                        }.clipShape(RoundedRectangle(cornerRadius: 1))
                         .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
            HStack {
                Text(t("過去 24 小時", "Last 24 h"))
                Spacer()
                Text(t("失敗／總數", "Failed / total"))
            }.font(.system(size: 9)).foregroundStyle(.secondary)
            ForEach(Array(d.sources.prefix(2).enumerated()), id: \.offset) { _, item in
                HStack(spacing: 4) {
                    Text(item.name.replacingOccurrences(of: " Direct", with: t(" 直連", " Direct"))).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        Text("\(item.failed)").foregroundStyle(item.failed > 0 ? Color.red : Color.primary)
                        Text(" / \(item.total)").foregroundStyle(.secondary)
                    }
                }.font(.system(size: 11)).monospacedDigit()
            }
        }
    }
    private func success(_ u: Ledger.Upstream, _ t: Words, size: CGFloat) -> some View {
        let p = u.successPercent
        return VStack(alignment: .leading, spacing: 0) {
            Text(p.map { "\(Int($0.rounded()))%" } ?? "–").font(.system(size: size, weight: .bold)).monospacedDigit()
                .foregroundStyle(p == nil ? Color.secondary : p! >= 95 ? Color.green : p! >= 80 ? Color.orange : Color.red)
            Text(t("引擎成功率 · 2 小時", "Gateway · 2 h")).font(.system(size: 9)).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private func direct(_ u: Ledger.Upstream, _ t: Words) -> some View {
        if let ok = u.directOK, let runs = u.directRuns {
            HStack(spacing: 5) {
                Text(t("T3 直連完成", "T3 direct")).foregroundStyle(.secondary)
                Text(runs == 0 ? "–" : "\(ok)/\(runs)").monospacedDigit().bold()
                    .foregroundStyle(ok < runs ? Color.orange : Color.primary)
            }.font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
    private func counts(_ u: Ledger.Upstream, _ t: Words, size: CGFloat) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 0) {
            if let d = u.tasks {
                row(t("一次成功", "First try"), d.first, .primary, .green)
                row(t("重試成功", "Recovered"), d.recovered, d.recovered > 0 ? .orange : .primary, .orange)
                row(t("最終失敗", "Failed"), d.failed, d.failed > 0 ? .red : .primary, .red)
            } else {
                row(t("上游過載", "Overloaded"), u.overloaded, u.overloaded >= u.busy ? .orange : .primary, .orange)
                row(t("帳號限速", "Rate-limited"), u.limited, u.limited > 0 ? .red : .primary, .red)
                row(t("gateway 擋下", "Held"), u.refused, u.refused > 0 ? .orange : .primary, .gray)
            }
        }.font(.system(size: size)).lineLimit(1).minimumScaleFactor(0.75)
    }
    private func row(_ label: String, _ n: Int, _ color: Color, _ key: Color) -> some View {
        GridRow {
            HStack(spacing: 4) { Circle().fill(key).frame(width: 5, height: 5); Text(label).foregroundStyle(.secondary) }
            Text("\(n)").fontWeight(.semibold).monospacedDigit().foregroundStyle(color).gridColumnAlignment(.trailing)
        }
    }
    private func bars(_ u: Ledger.Upstream) -> some View {
        let top = Double(max(1, u.hours.map { $0.overloaded + $0.limited + $0.refused }.max() ?? 1))
        return GeometryReader { g in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(u.hours.enumerated()), id: \.offset) { _, h in
                    VStack(spacing: 0) {
                        Rectangle().fill(Color.gray).frame(height: g.size.height * Double(h.refused) / top)
                        Rectangle().fill(Color.red).frame(height: g.size.height * Double(h.limited) / top)
                        Rectangle().fill(Color.orange).frame(height: g.size.height * Double(h.overloaded) / top)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 1))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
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
            .configurationDisplayName("用量步調 · Limit Pace")
            .description("照目前速度，額度會不會在重置前用完。 Whether each quota lasts until it resets.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
struct UpstreamWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAIUpstream", provider: Provider()) { UpstreamTile(entry: $0) }
            .configurationDisplayName("上游狀態 · Upstream")
            .description("ComputAI 彙整各機器過去 24 小時的任務完成率、一次成功、重試成功與失敗次數。")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Real API calls are separate from subscription usage at equivalent API prices.
struct SkyFastTile: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    private var small: Bool { family == .systemSmall }

    var body: some View {
        Fitted { scale in layout(scale) }.containerBackground(.background, for: .widget).widgetURL(setupLink(entry))
    }

    private func price(_ value: Double?) -> String {
        guard let v = value else { return "–" }
        if v > 0 && v < 0.000001 { return "<$0.000001" }
        let digits = v == 0 || v >= 1 ? 2 : v >= 0.01 ? 4 : 6
        return String(format: "$%.*f", digits, v)
    }

    private func count(_ n: Int) -> String {
        if n < 100_000 { return n.formatted() }
        return n.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }

    private func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        // A prior host may have left a monthly snapshot while the extension was updating.
        let fast = entry.ledger?.skyFast.flatMap { $0.days == 7 ? $0 : nil }
        let quality = entry.ledger?.skyQuality.flatMap { $0.days == 7 ? $0 : nil }
        let partial = [fast, quality].contains { $0?.partial != false || $0?.meter?.gap != false }
        let period = t("近 7 天", "Last 7 days")
        let engines = fast.map { t("\($0.fresh)/\($0.engines) 引擎", "\($0.fresh)/\($0.engines) engines") } ?? ""
        let flow = small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4*s))
                         : AnyLayout(HStackLayout(alignment: .top, spacing: 12*s))
        return VStack(alignment: .leading, spacing: 2*s) {
            WidgetHeader(title: "Gateway", sources: small ? [] : [period],
                         alerts: partial && (fast != nil || quality != nil) ? [t("部分資料", "Partial")] : [],
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t, s: s)
            if entry.ledger == nil {
                NoLedger(entry: entry, small: small)
            } else if fast == nil && quality == nil {
                Notice(title: t("尚無 7 天用量", "No 7-day data"), detail: t("請確認 ComputAI 支援 7 天統計，且已設定 gateway_alias。", "Check ComputAI for 7-day reports and gateway_alias."))
            } else {
                flow {
                    route(fast, quality: false, s: s)
                    Divider()
                    route(quality, quality: true, s: s)
                }.lineLimit(1).minimumScaleFactor(0.75).monospacedDigit()
                Footer(updatedAt: entry.ledger?.updatedAt, source: "ComputAI", date: entry.date, t: t, brief: small, s: s) { _ in
                    Text(small ? period : engines)
                }
            }
        }
    }

    private func route(_ row: Ledger.APIUsage?, quality: Bool, s: CGFloat) -> some View {
        let t = entry.t
        let meter = row?.meter
        let label = quality ? t("訂閱等值", "Sub. equiv.") : t("API 預估", "Est. API")
        let name = quality ? "sky-quality" : "sky-fast"
        let color: Color = quality ? .purple : .cyan
        return VStack(alignment: .leading, spacing: 2*s) {
            HStack(spacing: 3*s) {
                Text(name).font(.system(size: (small ? 11 : 13)*s, weight: .bold)).foregroundStyle(color)
                Spacer(minLength: 1)
                Text(label).foregroundStyle(.secondary)
            }
            if let row, row.fresh > 0 {
                Spacer(minLength: 0)
                if let meter {
                    HStack(alignment: .firstTextBaseline, spacing: 3*s) {
                        Text(price(meter.usd)).font(.system(size: (small ? 13 : 19)*s, weight: .bold))
                        Spacer(minLength: 0)
                        if let n = meter.metered {
                            Text(t("用量 \(count(n)) 筆", "\(count(n)) metered")).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 3*s) {
                        Text(count(meter.input + meter.output) + " tokens")
                            .font(.system(size: (small ? 10 : 13)*s, weight: .medium))
                        if small && (meter.history ?? 0) > 0 {
                            Spacer(minLength: 0)
                            Text(t("含回補", "incl. history")).foregroundStyle(.secondary)
                        }
                    }
                    if !small {
                        Text(t("入 \(count(meter.input)) · 出 \(count(meter.output))",
                               "In \(count(meter.input)) · Out \(count(meter.output))"))
                            .foregroundStyle(.secondary)
                        if quality && (meter.history ?? 0) > 0 {
                            Text(t("早期僅 YouTube／Telegram", "Earlier: YouTube & Telegram"))
                                .foregroundStyle(.secondary)
                        } else {
                            Text(t("快取輸入 \(count(meter.cached))", "Cached input \(count(meter.cached))"))
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text(t("等待用量資料", "Awaiting tokens")).foregroundStyle(.orange)
                }
                Spacer(minLength: 0)
                if !small {
                    let start = row.callsStart.map { t("\($0) 起", "Since \($0)") } ?? t("近 7 天", "Last 7 days")
                    Text(t("\(start) · 呼叫 \(count(row.ok + row.failed)) 次",
                           "\(start) · \(count(row.ok + row.failed)) tries")).foregroundStyle(.secondary)
                }
                HStack(spacing: 5*s) {
                    if small, let start = row.callsStart {
                        Text(String(start.prefix(5)) + t(" 起", "+")).foregroundStyle(.secondary)
                    }
                    Text(t("成功 ", "OK ") + count(row.ok))
                    Text(t("失敗 ", "Failed ") + count(row.failed))
                        .foregroundStyle(row.failed > 0 ? Color.red : Color.secondary)
                }.font(.system(size: (small ? 10 : 11)*s, weight: .medium))
            } else {
                Text(t("等待同步", "Awaiting sync")).foregroundStyle(.orange)
            }
        }.font(.system(size: (small ? 9 : 10)*s)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct SkyFastWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAISkyFast", provider: Provider()) { SkyFastTile(entry: $0) }
            .configurationDisplayName("Gateway 用量 · Gateway Usage")
            .description("近 7 天 sky-fast API 預估費用與 sky-quality 訂閱等值（美元）。呼叫含重試。 Last 7 days of API costs and subscription equivalents, including retries in attempt counts.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
