import SwiftUI
import WidgetKit

// Widgets drawn from the running ComputAI dashboard (computai --web): machines, spend per device and
// the last 14 days. 額度速度 is projected from the T3 quotas of every account.

struct NoLedger: View {
    let t: Words
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Spacer(minLength: 0)
            Text(t("等待 ComputAI 儀表板", "Waiting for the ComputAI dashboard")).font(.system(size: 13, weight: .medium))
            Text(t("computai --web 沒有在執行", "computai --web is not running")).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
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
        let machines = entry.ledger?.machines ?? []
        return VStack(alignment: .leading, spacing: (large ? 10 : 4) * s) {
            WidgetHeader(title: t("機器", "Machines"), source: "ComputAI",
                         trailing: t("\(machines.filter(\.online).count)/\(machines.count) 在線", "\(machines.filter(\.online).count)/\(machines.count) online"),
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t, s: s)
            if entry.ledger == nil { NoLedger(t: t) } else {
                Grid(alignment: .trailing, horizontalSpacing: (large ? 14 : 10) * s, verticalSpacing: (large ? 13 : 1.5) * s) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text("CPU"); Text("GPU")
                        if large { Text(t("記憶體", "Memory")) }
                        Text(t("功耗", "Power"))
                    }.font(.system(size: (large ? 10 : 8) * s)).foregroundStyle(.secondary)
                    ForEach(machines, id: \.name) { machine in
                        GridRow {
                            HStack(spacing: 5 * s) {
                                Circle().fill(machine.online ? Color.green : Color.secondary.opacity(0.4)).frame(width: 6 * s, height: 6 * s)
                                Text(machine.name)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                            }.frame(maxWidth: .infinity, alignment: .leading).gridColumnAlignment(.leading)
                            Text("\(machine.cpu)%").foregroundStyle(machine.cpu >= 80 ? .orange : .primary)
                            Text(machine.gpu.map { "\($0)%" } ?? "–").foregroundStyle(machine.gpu == nil ? .secondary : .primary)
                            if large { Text(machine.memory.map { "\($0)%" } ?? "–").foregroundStyle((machine.memory ?? 0) >= 90 ? .orange : .primary) }
                            Text(machine.watts.map { "\($0) W" } ?? "–").foregroundStyle(machine.watts == nil ? .secondary : .primary)
                        }.opacity(machine.online ? 1 : 0.5)
                    }
                }.font(.system(size: (large ? 14 : 10.5) * s)).monospacedDigit()
                Spacer(minLength: 0)
            }
        }
    }
}

struct DeviceSpendTile: View {
    let entry: Entry
    var body: some View {
        let t = entry.t
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(title: t("各機器花費", "Spend by Computer"), source: "ComputAI",
                         trailing: entry.ledger.map { t("本月 \(dollars($0.monthUSD))", "Month \(dollars($0.monthUSD))") } ?? "",
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t)
            if let ledger = entry.ledger {
                let used = ledger.devices.filter { $0.usd >= 0.5 }
                let top = used.first?.usd ?? 1
                Spacer(minLength: 0)
                ForEach(used.prefix(4), id: \.name) { device in
                    HStack(spacing: 8) {
                        Text(device.name).lineLimit(1).minimumScaleFactor(0.8).frame(width: 96, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(Color.accentColor.opacity(device.stale ? 0.3 : 0.8)).frame(width: max(3, g.size.width * device.usd / top))
                        }.frame(height: 7)
                        Text(dollars(device.usd)).fontWeight(.semibold).monospacedDigit().frame(width: 52, alignment: .trailing)
                    }.font(.system(size: 13))
                }
                Spacer(minLength: 0)
                let idle = ledger.devices.count - min(used.count, 4)
                if idle > 0 { Text(t("另 \(idle) 台本月沒有用量", "\(idle) more with no usage this month")).font(.system(size: 10)).foregroundStyle(.secondary) }
            } else { NoLedger(t: t) }
        }.containerBackground(.background, for: .widget)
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
        let today = tokens ? days.last?.total : entry.ledger?.todayUSD
        let trailing = today.map { t("今日 \(value($0))", "Today \(value($0))") } ?? ""
        let title = tokens ? t("14 天 Token 用量", "14-Day Tokens") : t("14 天花費", "14-Day Spend")
        VStack(alignment: .leading, spacing: small ? 4 : 6) {
            WidgetHeader(title: title, source: small ? "" : "ComputAI", trailing: small ? "" : trailing,
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t)
            if !days.isEmpty {
                let peak = days.map(\.total).max() ?? 0
                let showGemini = days.contains { ($0.gemini ?? 0) > 0 }
                let showOther = days.contains { ($0.other ?? 0) > 0 }
                bars(scale: max(1, peak))
                let peakLabel = t("最高 \(value(peak))", "Peak \(value(peak))")
                if small {
                    legend(showGemini: showGemini, showOther: showOther)
                    HStack(spacing: 4) {
                        Text(trailing)
                        Spacer(minLength: 0)
                        Text(peakLabel)
                    }
                    .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                } else {
                    HStack(spacing: 6) {
                        Text(days.first?.day ?? "")
                        Spacer()
                        legend(showGemini: showGemini, showOther: showOther)
                        Text(peakLabel)
                        Spacer()
                        Text(t("今日", "Today"))
                    }
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            } else if tokens, entry.ledger != nil {
                Spacer(minLength: 0)
                Text(t("等待每日 token 用量", "Waiting for daily token usage"))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                NoLedger(t: t)
            }
        }.containerBackground(.background, for: .widget)
    }

    private func bars(scale: Double) -> some View {
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: small ? 2 : 3) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 0) {
                        if let other = day.other, other > 0 {
                            Rectangle().fill(Color.secondary).frame(height: g.size.height * other / scale)
                        }
                        if let gemini = day.gemini, gemini > 0 {
                            Rectangle().fill(Color.purple).frame(height: g.size.height * gemini / scale)
                        }
                        Rectangle().fill(Color.cyan).frame(height: g.size.height * day.codex / scale)
                        Rectangle().fill(Color.orange).frame(height: g.size.height * day.claude / scale)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 1.5))
                    .opacity(index == days.count - 1 ? 0.55 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
    }

    private func legend(showGemini: Bool, showOther: Bool) -> some View {
        HStack(spacing: small ? 4 : 6) {
            key("Claude", .orange)
            key(tokens ? "GPT" : "Codex", .cyan)
            if showGemini { key("Gemini", .purple) }
            if showOther { key(entry.t("其他", "Other"), .secondary) }
        }
        .font(.system(size: small ? 9 : 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
    }

    private func key(_ name: String, _ color: Color) -> some View {
        HStack(spacing: small ? 2 : 3) {
            Circle().fill(color).frame(width: small ? 4 : 6, height: small ? 4 : 6)
            Text(name)
        }
    }

    private func value(_ amount: Double) -> String {
        tokens ? amount.formatted(.number.notation(.compactName).precision(.significantDigits(1...3))) : dollars(amount)
    }
}

struct PaceBar: View {
    let provider: String
    let window: AccountPace.Window
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(providerColor(provider)).frame(width: g.size.width * window.percentLeft / 100)
                // Time left in the window: a bar shorter than this mark is burning faster than time.
                Rectangle().fill(Color.primary.opacity(0.75)).frame(width: 2).offset(x: g.size.width * (100 - window.elapsedPercent) / 100 - 1)
            }
        }
    }
}

struct PaceStatus: View {
    let window: AccountPace.Window
    let t: Words
    var short = false
    var body: some View {
        if window.runsOutIn == 0 {
            Text(short ? t("已用完", "Used up") : t("已用完 · \(t.span(window.resetsIn))後重置", "Used up · resets in \(t.span(window.resetsIn))")).foregroundStyle(.red)
        } else if let out = window.runsOutIn {
            Text(short ? t("\(t.span(out))後用完", "Out in \(t.span(out))")
                       : t("\(t.span(out))後用完 · \(t.span(window.resetsIn))後重置", "Out in \(t.span(out)) · resets in \(t.span(window.resetsIn))")).foregroundStyle(.orange)
        } else {
            Text(short ? t("撐得到重置", "On track") : t("撐得到重置 · \(t.span(window.resetsIn))", "On track · resets in \(t.span(window.resetsIn))")).foregroundStyle(.secondary)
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
        let late = entry.pace.filter { $0.windows.contains { $0.runsOutIn != nil } }.count
        return VStack(alignment: .leading, spacing: (large ? 9 : 5) * s) {
            WidgetHeader(title: t("額度速度", "Limit Pace"), source: "T3 Code",
                         trailing: late == 0 ? t("都撐得到重置", "All on track") : t("\(late) 個帳號會提早用完", "\(late) accounts run out early"),
                         trailingColor: late == 0 ? .secondary : .orange,
                         updatedAt: entry.pace.map(\.updatedAt).min(), date: entry.date, t: t, s: s)
            if entry.pace.isEmpty {
                Text(t("等待 T3 帳號資料", "Waiting for T3 accounts")).font(.system(size: 13 * s, weight: .medium))
            }
            ForEach(Array(entry.pace.enumerated()), id: \.offset) { _, account in
                if large {
                    VStack(alignment: .leading, spacing: 4 * s) {
                        HStack(alignment: .firstTextBaseline, spacing: 5 * s) {
                            Text(providerName(account.provider)).foregroundStyle(providerColor(account.provider)).fontWeight(.bold)
                            Text(account.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(account.plan).font(.system(size: 10 * s)).foregroundStyle(.secondary).lineLimit(1)
                        }.font(.system(size: 14 * s))
                        ForEach(Array(account.windows.enumerated()), id: \.offset) { _, window in
                            HStack(spacing: 7 * s) {
                                Text(t.window(window.title)).frame(width: 86 * s, alignment: .leading).lineLimit(1)
                                PaceBar(provider: account.provider, window: window).frame(height: 6 * s)
                                Text("\(Int(window.percentLeft))%")
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    // A systemLarge widget is narrower than the preview canvas.
                                    // Keep 100% on one line instead of letting SwiftUI wrap the
                                    // percent sign and make that account row taller than the rest.
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .frame(width: 34 * s, alignment: .trailing)
                                PaceStatus(window: window, t: t, short: true).frame(width: 90 * s, alignment: .trailing).lineLimit(1)
                            }.font(.system(size: 12 * s))
                        }
                    }
                } else {
                    // One line per account: its most urgent window.
                    let window = account.windows[min(account.worst, account.windows.count - 1)]
                    HStack(spacing: 7 * s) {
                        Text(account.name).fontWeight(.semibold).foregroundStyle(providerColor(account.provider))
                            .lineLimit(1).truncationMode(.middle).frame(width: 80 * s, alignment: .leading)
                        Text(t.window(window.title)).font(.system(size: 10 * s)).foregroundStyle(.secondary).lineLimit(1).frame(width: 42 * s, alignment: .leading)
                        PaceBar(provider: account.provider, window: window).frame(height: 6 * s)
                        Text("\(Int(window.percentLeft))%")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(width: 34 * s, alignment: .trailing)
                        PaceStatus(window: window, t: t, short: true).font(.system(size: 11 * s)).lineLimit(1).frame(width: 88 * s, alignment: .trailing)
                    }.font(.system(size: 12 * s))
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct UpstreamTile: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    private var small: Bool { family == .systemSmall }

    var body: some View {
        let t = entry.t
        let u = entry.ledger?.upstream
        VStack(alignment: .leading, spacing: small ? 4 : 6) {
            WidgetHeader(title: t("上游狀態", "Upstream"), source: small ? "" : "ComputAI",
                         trailing: small ? "" : u.map { stateText($0.displayState, t) } ?? "",
                         trailingColor: u.map { stateColor($0.displayState) } ?? .secondary,
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t)
            if let u {
                if small {
                    Text(stateText(u.displayState, t)).font(.system(size: 10, weight: .semibold)).foregroundStyle(stateColor(u.displayState)).lineLimit(1).minimumScaleFactor(0.7)
                    headline(u, t, size: 23)
                    Spacer(minLength: 0)
                    counts(u, t, size: 11)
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
            } else if entry.ledger != nil {
                Spacer(minLength: 0)
                Text(t("ComputAI 尚未設定上游來源", "No upstream sources in ComputAI")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else { NoLedger(t: t) }
        }.containerBackground(.background, for: .widget)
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
            .description("資料來源：ComputAI。每台機器是否在線，以及 CPU、GPU、功耗。")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
struct DeviceSpendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAIDeviceSpend", provider: Provider()) { DeviceSpendTile(entry: $0) }
            .configurationDisplayName("各機器花費 · Spend by Computer")
            .description("資料來源：ComputAI。本月每台電腦的 Claude 與 Codex 用量，以 API 價格換算。")
            .supportedFamilies([.systemMedium])
    }
}
struct TrendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAITrend", provider: Provider()) { TrendTile(entry: $0) }
            .configurationDisplayName("14 天花費 · 14-Day Spend")
            .description("資料來源：ComputAI。最近 14 天每天的 Claude 與 Codex 用量，以 API 價格換算。")
            .supportedFamilies([.systemMedium])
    }
}
struct PaceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAIPace", provider: Provider()) { PaceTile(entry: $0) }
            .configurationDisplayName("額度速度 · Limit Pace")
            .description("資料來源：T3 Code。五個帳號照目前的使用速度，每個額度會不會在重置前用完。")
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
        Fitted { scale in layout(scale) }.containerBackground(.background, for: .widget)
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
        let fast = entry.ledger?.skyFast
        let quality = entry.ledger?.skyQuality
        let partial = [fast, quality].contains { $0?.partial != false || $0?.meter?.gap != false }
        let period = t("近 30 天", "Last 30 days")
        let engines = fast.map { t("\($0.fresh)/\($0.engines) 引擎", "\($0.fresh)/\($0.engines) engines") } ?? ""
        let flow = small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4*s))
                         : AnyLayout(HStackLayout(alignment: .top, spacing: 12*s))
        return VStack(alignment: .leading, spacing: 5*s) {
            WidgetHeader(title: "Gateway", source: small ? "" : period,
                         trailing: partial ? t("部分資料", "Partial") : small ? period : engines,
                         trailingColor: partial ? .orange : .secondary,
                         updatedAt: entry.ledger?.updatedAt, date: entry.date, t: t, s: s)
            flow {
                route(fast, quality: false, s: s)
                Divider()
                route(quality, quality: true, s: s)
            }
        }.lineLimit(1).minimumScaleFactor(0.75).monospacedDigit()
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
                    let start = row.callsStart.map { t("\($0) 起", "Since \($0)") } ?? t("近 30 天", "Last 30 days")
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
            .description("近 30 天 sky-fast API 預估費用與 sky-quality 訂閱等值（美元）。呼叫含重試，舊用量另計。")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
