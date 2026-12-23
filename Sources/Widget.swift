import SwiftUI
import WidgetKit
import Foundation

struct Quota: Codable { var title: String; var percentLeft: Double; var window: Reset }
struct Reset: Codable { var resetsAt: String? }
/// source is "hub" when a usage hub (CLI Proxy) supplied the quota instead of T3's own check.
struct Usage: Codable { var updatedAt: String; var usageRows: [Quota]; var source: String? }
struct Credits: Codable { var availableCount: Int; var nextExpiresAt: String? }
/// staleReason says why the quota cannot be refreshed: signedOut, usageAccess or rateLimited.
struct Account: Codable, Identifiable { var id: String; var provider: String; var label: String; var plan: String?; var resetCredits: Credits?; var usage: Usage?; var staleReason: String? }
struct Spend: Codable {
    struct Amount: Codable { var usd: Double? }
    struct ProviderUsage: Codable, Identifiable {
        var provider: String
        var today: Amount
        var yesterday: Amount
        var month: Amount
        var id: String { provider }
    }
    var todayUSD: Double; var monthUSD: Double; var devices: Int; var unpricedModels: Int; var updatedAt: String
    var usage: [ProviderUsage]?
}
struct Ledger: Codable {
    struct Source: Codable { var provider: String; var usd: Double }
    struct Device: Codable { var name: String; var usd: Double; var stale: Bool }
    struct Machine: Codable { var name: String; var online: Bool; var cpu: Int; var gpu: Int?; var memory: Int?; var watts: Int? }
    struct Day: Codable { var day: String; var claude: Double; var codex: Double; var gemini: Double?; var other: Double?
        var total: Double { claude + codex + (gemini ?? 0) + (other ?? 0) }
    }
    var updatedAt: String; var todayUSD: Double; var yesterdayUSD: Double?; var monthUSD: Double; var projectedUSD: Double?
    var sources: [Source]; var devices: [Device]; var machines: [Machine]; var days: [Day]; var unpricedModels: Int
    var tokenDays: [Day]?
}
struct AccountPace: Codable {
    var id: String?
    struct Window: Codable { var title: String; var percentLeft: Double; var elapsedPercent: Double; var resetsIn: Double; var runsOutIn: Double? }
    var provider: String; var name: String; var plan: String; var updatedAt: String; var worst: Int; var windows: [Window]
}
struct Snapshot: Codable { var accounts: [Account]; var pace: [AccountPace]?; var spend: Spend?; var computai: Ledger?; var language: String? }

/// Picks the Traditional Chinese or English string. The host publishes the language (default zh).
struct Words {
    let english: Bool
    func callAsFunction(_ zh: String, _ en: String) -> String { english ? en : zh }
    func span(_ seconds: Double) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes >= 1440 { return english ? "\(minutes / 1440)d \(minutes % 1440 / 60)h" : "\(minutes / 1440) 天 \(minutes % 1440 / 60) 小時" }
        if minutes >= 60 { return english ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes / 60) 小時 \(minutes % 60) 分" }
        return english ? "\(minutes)m" : "\(minutes) 分"
    }
    /// T3 window titles: Session, Weekly, Weekly · Fable.
    func window(_ title: String) -> String {
        let parts = title.components(separatedBy: " · ")
        let base = parts[0] == "Session" ? self("5 小時", "5-hour") : parts[0] == "Weekly" ? self("每週", "Weekly") : parts[0]
        guard parts.count > 1 else { return base }
        return english ? "\(parts[1]) \(base.lowercased())" : "\(parts[1]) \(base)"
    }
    /// How long ago, in one unit: 3h, 13d.
    func age(_ seconds: Double) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes >= 1440 { return english ? "\(minutes / 1440)d" : "\(minutes / 1440) 天" }
        if minutes >= 60 { return english ? "\(minutes / 60)h" : "\(minutes / 60) 小時" }
        return english ? "\(minutes)m" : "\(minutes) 分"
    }
    /// span() for a narrow column: no minutes past ten hours, and none past an hour in Chinese.
    func shortSpan(_ seconds: Double) -> String { seconds < 86400 && seconds >= (english ? 36000 : 3600) ? age(seconds) : span(seconds) }
    /// The window name for a narrow column: 5-hour, Weekly, Fable.
    func shortWindow(_ title: String) -> String {
        let parts = title.components(separatedBy: " · ")
        return parts.count > 1 ? parts[1] : window(title)
    }
    func until(_ raw: String?, from date: Date) -> String {
        guard let raw, let reset = ISO8601DateFormatter().date(from: raw) else { return self("未提供", "n/a") }
        if reset.timeIntervalSince(date) < 60 { return self("已過重置時間 · 等待新資料", "Reset time passed · waiting for data") }
        return span(reset.timeIntervalSince(date))
    }
    /// What to do about a quota that is old or missing, when the reader knows; otherwise the generic warning.
    func stale(_ reason: String?) -> String {
        switch reason {
        case "signedOut": self("需重新登入", "Sign in again")
        case "usageAccess": self("需授權用量", "Allow access")
        case "rateLimited": self("查詢被拒", "Check refused")
        default: self("資料未更新", "Not updated")
        }
    }
    /// The next step for that reason, for cards with room to say it.
    func fix(_ reason: String?) -> String {
        switch reason {
        case "signedOut": self("在 T3 Code 重新登入此帳號，額度就會恢復更新。", "Sign in to this account again in T3 Code and its quota will come back.")
        case "usageAccess": self("T3 Code → Settings → Providers → 此帳號 → 開啟 Usage access。", "T3 Code → Settings → Providers → this account → turn on Usage access.")
        case "rateLimited": self("供應商暫時拒絕查詢，稍後會自動重試。", "The provider refused the last check. It retries on its own.")
        default: self("請確認 T3 Code 正在執行，且已登入此帳號。", "Check that T3 Code is running and signed in to this account.")
        }
    }
    /// Where to go, next to a warning that already says what is wrong.
    func place(_ reason: String?) -> String {
        switch reason {
        case "signedOut": self("到 T3 Code 登入", "In T3 Code")
        case "usageAccess": self("T3 Code → Settings", "T3 Code → Settings")
        case "rateLimited": self("會自動重試", "Retries on its own")
        default: self("請確認 T3 Code 執行中", "Check T3 Code is running")
        }
    }
    func clock(_ raw: String?) -> String {
        guard let raw, let date = ISO8601DateFormatter().date(from: raw) else { return "" }
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
    }
    func updated(_ raw: String?) -> String { self("\(clock(raw)) 更新", "Updated \(clock(raw))") }
    var locale: Locale { Locale(identifier: english ? "en_US" : "zh_TW") }
    func plan(_ plan: String?) -> String {
        let name = (plan ?? self("方案未提供", "Plan unknown")).replacingOccurrences(of: " Subscription", with: "")
        return name.count > 20 ? name.prefix(18).trimmingCharacters(in: .whitespaces) + "…" : name
    }
}

struct Entry: TimelineEntry {
    let date: Date; let accounts: [Account]; var pace: [AccountPace] = []; var spend: Spend? = nil; var ledger: Ledger? = nil; var language = "zh"
    var t: Words { Words(english: language == "en") }
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), accounts: []) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [read()], policy: .after(Date().addingTimeInterval(300))))
    }
    func read() -> Entry {
        let root = Optional(URL(fileURLWithPath: "/Users/Shared/T3QuotaWidget", isDirectory: true))
        guard let root, let data = try? Data(contentsOf: root.appendingPathComponent("accounts.json")),
              let value = try? JSONDecoder().decode(Snapshot.self, from: data) else { return Entry(date: Date(), accounts: []) }
        return Entry(date: Date(), accounts: value.accounts, pace: value.pace ?? [], spend: value.spend, ledger: value.computai, language: value.language ?? "zh")
    }
}
func dollars(_ value: Double) -> String { "$" + value.formatted(.number.precision(.fractionLength(0))) }
/// Every color the widgets use. Provider hues are stepped separately for light and dark so they stay apart
/// for color-blind readers; warnings use their own hues and always come with a symbol and words. Desktop
/// widgets lose their color while another app is in front, so there each provider gets its own brightness.
enum Ink: ShapeStyle {
    case claude, codex, gemini, other, warn, bad, good, primary, secondary, old, accent
    init(provider: String) {
        switch provider {
        case "claude": self = .claude
        case "codex": self = .codex
        case "agy", "gemini": self = .gemini
        default: self = .other
        }
    }
    func resolve(in environment: EnvironmentValues) -> Color {
        let dark = environment.colorScheme == .dark
        if environment.widgetRenderingMode != .fullColor {
            switch self {
            case .codex: return .primary.opacity(0.6)
            case .gemini: return .primary.opacity(0.38)
            case .other: return .primary.opacity(0.2)
            case .secondary: return .primary.opacity(0.7)
            case .old: return .primary.opacity(0.5)
            default: return .primary
            }
        }
        func pick(_ light: Int, _ night: Int) -> Color {
            let hex = dark ? night : light
            return Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
        }
        switch self {
        case .claude: return pick(0xD9691E, 0xEB7A3F)
        case .codex: return pick(0x0E8FB8, 0x18AEBF)
        case .gemini: return pick(0x7A5AF0, 0x9378F2)
        case .other: return pick(0x8A8A8E, 0x8E8E93)
        case .warn: return pick(0x8A5A00, 0xFFC247)
        case .bad: return pick(0xC4262E, 0xFF6B66)
        case .good: return pick(0x1E8E3E, 0x3CCB5F)
        case .accent: return .accentColor
        case .primary: return .primary
        case .secondary: return pick(0x5C5C61, 0xABABB0)
        case .old: return pick(0x85858A, 0x8E8E93)
        }
    }
}
func providerName(_ provider: String) -> String {
    switch provider {
    case "claude": "Claude"
    case "agy": "Antigravity"
    default: "Codex"
    }
}
func age(_ raw: String?, at date: Date) -> TimeInterval? {
    raw.flatMap { ISO8601DateFormatter().date(from: $0) }.map { date.timeIntervalSince($0) }
}
func isStale(_ raw: String?, at date: Date) -> Bool { (age(raw, at: date) ?? .infinity) > 900 }
func percent(_ value: Double) -> String { value > 0 && value < 1 ? "<1%" : "\(Int(value))%" }

extension Account {
    /// Old, or never read: its numbers can't be trusted to describe now.
    func needsUpdate(at date: Date) -> Bool { isStale(usage?.updatedAt, at: date) }
}
/// What the overviews say in their header: who is used up, who runs out first, and who isn't updating.
struct Summary {
    let options: [String], level: Status.Level
    init(_ entry: Entry) {
        let t = entry.t
        let oldCount = entry.accounts.filter { $0.needsUpdate(at: entry.date) }.count
        let live = entry.accounts.filter { !$0.needsUpdate(at: entry.date) }.compactMap { account in
            entry.pace(account)?.windows.compactMap(\.runsOutIn).min().map { out in
                (name: shortName(account, in: entry.accounts), out: out)
            }
        }
        let used = live.filter { $0.out == 0 }, early = live.filter { $0.out > 0 }.sorted { $0.out < $1.out }
        let first = early.first.map { t("\($0.name) \(t.shortSpan($0.out))後用完", "\($0.name) out in \(t.shortSpan($0.out))") }
        let gone = used.isEmpty ? nil : used.count == 1 ? t("\(used[0].name) 已用完", "\(used[0].name) used up") : t("\(used.count) 個已用完", "\(used.count) used up")
        let old = oldCount == 0 ? nil : t("\(oldCount) 個未更新", "\(oldCount) not updated")
        let brief = oldCount == 0 ? nil : t("\(oldCount) 個舊", "\(oldCount) old")
        // When it doesn't all fit, the account that runs out next is the last thing to go.
        options = [[gone, first, old], [gone, first, brief], [first ?? gone, brief], [first ?? gone ?? old]].map { $0.compactMap { $0 }.joined(separator: " · ") }
        level = !used.isEmpty ? .bad : early.first.map { Status.Level(out: $0.out) } ?? (oldCount > 0 ? .warn : .good)
    }
}
extension Entry {
    func pace(_ account: Account) -> AccountPace? { pace.first { $0.id == account.id } }
    var allOld: Bool { !accounts.isEmpty && accounts.allSatisfy { $0.needsUpdate(at: date) } }
    var newestCheck: String? { accounts.compactMap { $0.usage?.updatedAt }.max() }
}
/// Header of an overview whose every account is old: the age and what to check.
func oldSummary(_ entry: Entry) -> String? {
    guard entry.allOld, let seconds = age(entry.newestCheck, at: entry.date) else { return nil }
    return entry.t("\(entry.t.age(seconds))前 · 請確認 T3 Code 執行中", "\(entry.t.age(seconds)) old · check T3 Code")
}
extension WidgetHeader {
    /// Header of the two overviews.
    init(overview title: String, _ entry: Entry, s: CGFloat) {
        let summary = Summary(entry), t = entry.t
        let unit = t("剩餘 %", "% left")
        self.init(title: title, sources: entry.accounts.isEmpty ? [] : entry.allOld ? [unit] : ["\(unit) · \(t.clock(entry.newestCheck))", unit],
                  options: entry.accounts.isEmpty ? [] : oldSummary(entry).map { [$0] } ?? (summary.options[0].isEmpty ? [t("都夠用到重置", "All on track")] : summary.options),
                  level: entry.accounts.isEmpty ? .plain : summary.level, date: entry.date, t: t, s: s)
    }
}

/// Why an account needs attention: the reason if known, otherwise how old its numbers are.
func attention(_ account: Account, at date: Date, t: Words) -> String {
    if account.staleReason == nil, let seconds = age(account.usage?.updatedAt, at: date) { return t("\(t.age(seconds))前", "\(t.age(seconds)) old") }
    return account.staleReason == nil ? t("尚未讀到", "Not read yet") : t.stale(account.staleReason)
}
/// The part before the @, cut the same way everywhere. Two accounts of one provider that share it also show their domain.
func shortName(_ account: Account, in accounts: [Account]) -> String {
    let parts = account.label.components(separatedBy: "@")
    let twins = accounts.filter { $0.provider == account.provider && $0.label.components(separatedBy: "@")[0] == parts[0] }
    let name = twins.count > 1 && parts.count > 1 ? "\(parts[0].prefix(5))@\(parts[1])" : parts[0]
    return name.count > 12 ? name.prefix(8) + "…" : name
}

/// Lays the content out at full size and, if it is taller than the widget, at smaller scales until it fits.
/// Every font and fixed width is multiplied by the scale, so the whole widget shrinks evenly.
struct Fitted<Content: View>: View {
    @ViewBuilder let content: (CGFloat) -> Content
    var body: some View {
        ViewThatFits(in: .vertical) {
            content(1); content(0.92); content(0.84); content(0.76); content(0.68); content(0.6)
        }
    }
}

/// A warning or state in words, with a symbol so it never depends on color.
struct Status: View {
    /// soon is within the hour; later is more than a day off, so it speaks more quietly.
    enum Level { case plain, good, later, warn, soon, bad }
    let text: String
    var level: Level = .plain
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            switch level {
            case .plain: EmptyView()
            case .good: Image(systemName: "checkmark").imageScale(.small).foregroundStyle(Ink.good)
            case .later: Image(systemName: "exclamationmark.triangle").imageScale(.small)
            case .warn, .soon: Image(systemName: "exclamationmark.triangle.fill").imageScale(.small)
            case .bad: Image(systemName: "xmark.octagon.fill").imageScale(.small)
            }
            Text(text)
        }
        .foregroundStyle(level.ink)
        .fontWeight(level == .plain || level == .good || level == .later ? .regular : .medium)
        .lineLimit(1)
    }
}
extension Status.Level {
    var ink: Ink {
        switch self {
        case .plain, .good: .secondary
        case .later, .warn: .warn
        case .soon, .bad: .bad
        }
    }
    /// How urgent it is that a window runs out in this many seconds; nil when it lasts until the reset.
    init(out: Double?) {
        switch out {
        case nil: self = .plain
        case .some(0): self = .bad
        case .some(..<3600): self = .soon
        case .some(..<86400): self = .warn
        default: self = .later
        }
    }
}
/// A provider is told apart by shape as well as color, which faded desktop widgets don't have.
struct ProviderMark: View {
    let provider: String
    let size: CGFloat
    var body: some View {
        Image(systemName: provider == "claude" ? "asterisk" : provider == "codex" ? "hexagon.fill" : provider == "agy" || provider == "gemini" ? "sparkle" : "circle.fill")
            .font(.system(size: size, weight: .heavy)).foregroundStyle(Ink(provider: provider)).frame(width: size * 1.25)
    }
}

/// Title, where the data comes from, and a summary on the right that turns into the age of old data.
struct WidgetHeader: View {
    let title: String
    /// Unit or basis of the numbers, longest first.
    var sources: [String] = []
    /// Summary on the right, most informative first. The first pair that fits is shown whole; nothing is cut short.
    var options: [String] = []
    var level: Status.Level = .plain
    var updatedAt: String?
    /// A figure still worth showing beside the age of old data.
    var keep: String?
    let date: Date
    let t: Words
    var s: CGFloat = 1
    var body: some View {
        let old = age(updatedAt, at: date).flatMap { $0 > 900 ? t("\(t.age($0))前", "\(t.age($0)) old") : nil }
        let texts = old.map { old in [keep.map { "\($0) · \(old)" }, old].compactMap { $0 } } ?? (options.isEmpty ? [""] : options)
        let pairs = texts.flatMap { text in (sources + [""]).map { (text, $0) } }
        ViewThatFits(in: .horizontal) {
            ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in line(pair.0, source: pair.1, level: old == nil ? level : .warn) }
        }.padding(.bottom, 2 * s).accessibilityElement(children: .combine)
    }
    private func line(_ text: String, source: String, level: Status.Level) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
            Text(title).font(.system(size: 14 * s, weight: .bold)).layoutPriority(2)
            if !source.isEmpty { Text(source).foregroundStyle(Ink.secondary) }
            Spacer(minLength: 4)
            Status(text: text, level: level).layoutPriority(1)
        }.font(.system(size: 11 * s)).lineLimit(1)
    }
}

/// What the mark on a QuotaBar means.
struct MarkLegend: View {
    let t: Words
    let s: CGFloat
    var body: some View {
        HStack(spacing: 5 * s) {
            Capsule().fill(Color.primary).frame(width: 2, height: 9 * s)
            Text(t("額度條不到這個標記，就是用得太快", "Bar short of this mark: using too fast"))
        }.font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(1)
    }
}

/// One line of explanation and the next step, for a widget with nothing to draw.
struct Notice: View {
    let title: String
    let detail: String
    var command: String?
    var level: Status.Level = .plain
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if level == .warn { Image(systemName: "exclamationmark.triangle.fill").imageScale(.small) }
                Text(title).fixedSize(horizontal: false, vertical: true)
            }.font(.system(size: 13, weight: .semibold)).foregroundStyle(level == .warn ? Ink.warn : .primary)
            Text(detail).font(.system(size: 12)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            if let command { Text(command).font(.system(size: 12, weight: .medium, design: .monospaced)).lineLimit(1) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// Quota left. The mark is the share of the window still to come: a bar that ends before it is being used
/// faster than time is passing.
struct QuotaBar: View {
    let left: Double
    let ink: Ink
    var timeLeft: Double?
    /// Grey: the reading is too old to act on.
    var old = false
    var level: Status.Level = .plain
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        let fill: Ink = old ? .old : mode != .fullColor ? .primary : level == .soon ? .bad : ink
        GeometryReader { g in
            Capsule().fill(Color.primary.opacity(0.14))
            if left > 0 { Capsule().fill(fill).frame(width: max(g.size.height, g.size.width * left / 100)) }
            if let timeLeft {
                Capsule().fill(Color.primary).frame(width: 2, height: g.size.height + 4)
                    .offset(x: min(g.size.width - 2, max(0, g.size.width * timeLeft / 100 - 1)), y: -2)
            }
        }.accessibilityHidden(true)
    }
}

struct AccountName: View {
    let account: Account
    let name: String
    let s: CGFloat
    var body: some View {
        HStack(spacing: 5 * s) {
            ProviderMark(provider: account.provider, size: 9 * s)
            Text(name).fontWeight(.semibold).lineLimit(1)
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(providerName(account.provider)) \(account.label)")
    }
}

/// One account in the large widgets: who it is on the left, its windows on the right.
struct AccountBlock<Rows: View>: View {
    let account: Account
    let entry: Entry
    let s: CGFloat
    @ViewBuilder let rows: Rows
    var body: some View {
        let old = account.needsUpdate(at: entry.date)
        HStack(alignment: .top, spacing: 8 * s) {
            VStack(alignment: .leading, spacing: 2 * s) {
                AccountName(account: account, name: shortName(account, in: entry.accounts), s: s).font(.system(size: 12 * s))
                Group {
                    if old && !(entry.allOld && account.staleReason == nil && account.usage != nil) { Status(text: attention(account, at: entry.date, t: entry.t), level: .warn) }
                    else { Text(account.plan == nil ? providerName(account.provider) : entry.t.plan(account.plan)).foregroundStyle(Ink.secondary).lineLimit(1) }
                }.font(.system(size: 10 * s))
            }.frame(width: 88 * s, alignment: .leading)
            VStack(alignment: .leading, spacing: 3 * s) {
                if account.usage == nil || (old && account.usage?.usageRows.allSatisfy { isDue($0, at: entry.date) } == true) {
                    Text(entry.t.fix(account.staleReason)).font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                } else { rows }
            }.font(.system(size: 11 * s)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct Tile: View {
    let entry: Entry
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget)
    }
    func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        return VStack(alignment: .leading, spacing: (entry.accounts.count <= 3 ? 14 : 7) * s) {
            WidgetHeader(overview: t("帳號額度", "Account Quotas"), entry, s: s)
            if entry.accounts.isEmpty { NoAccounts(t: t) }
            ForEach(entry.accounts) { account in
                if account.id != entry.accounts.first?.id { Divider() }
                AccountBlock(account: account, entry: entry, s: s) {
                    ForEach(Array((account.usage?.usageRows ?? []).enumerated()), id: \.offset) { _, row in
                        let due = isDue(row, at: entry.date)
                        let old = due || account.needsUpdate(at: entry.date)
                        let out = old ? nil : entry.pace(account)?.windows.first { $0.title == row.title }?.runsOutIn
                        HStack(spacing: 6 * s) {
                            Text(t.shortWindow(row.title)).lineLimit(1).frame(width: 44 * s, alignment: .leading)
                            QuotaBar(left: due ? 0 : row.percentLeft, ink: Ink(provider: account.provider), old: old, level: Status.Level(out: out)).frame(height: 5 * s)
                            HStack(spacing: 3 * s) {
                                if let out { Image(systemName: out == 0 ? "xmark.octagon.fill" : out < 86400 ? "exclamationmark.triangle.fill" : "exclamationmark.triangle").imageScale(.small).foregroundStyle(Status.Level(out: out).ink) }
                                Text(due ? "–" : percent(row.percentLeft)).fontWeight(.semibold).foregroundStyle(old ? Ink.secondary : Status.Level(out: out).ink == .bad ? .bad : .primary).monospacedDigit()
                            }.lineLimit(1).frame(width: 46 * s, alignment: .trailing)
                            HStack(spacing: 3 * s) {
                                if !due { Image(systemName: "arrow.clockwise").font(.system(size: 8 * s, weight: .semibold)) }
                                Text(due ? t("待更新", "waiting") : t.until(row.window.resetsAt, from: entry.date)).monospacedDigit()
                            }.foregroundStyle(Ink.secondary).lineLimit(1).frame(width: (t.english ? 60 : 84) * s, alignment: .trailing)
                        }
                        .foregroundStyle(old ? Ink.secondary : .primary)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(due ? "\(t.window(row.title)) \(t.until(row.window.resetsAt, from: entry.date))" :
                                                t("\(t.window(row.title)) 剩 \(percent(row.percentLeft))，\(t.until(row.window.resetsAt, from: entry.date))後重置",
                                                  "\(t.window(row.title)) \(percent(row.percentLeft)) left, resets in \(t.until(row.window.resetsAt, from: entry.date))"))
                    }
                    if let credits = creditText(account, at: entry.date, t: t) {
                        Text(credits).font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            if let spend = entry.spend {
                let old = age(spend.updatedAt, at: entry.date).flatMap { $0 > 900 ? $0 : nil }
                HStack(spacing: 6 * s) {
                    Text(spend.unpricedModels > 0 ? "API" : t("API 價格", "API prices")).foregroundStyle(Ink.secondary)
                    Group {
                        Text(t("今日 \(dollars(spend.todayUSD))", "Today \(dollars(spend.todayUSD))"))
                        Text(t("本月 \(dollars(spend.monthUSD))", "Month \(dollars(spend.monthUSD))"))
                    }.fontWeight(.semibold).foregroundStyle(old == nil ? Ink.primary : .secondary)
                    if spend.unpricedModels > 0 { Status(text: t("\(spend.unpricedModels) 個未計價", "\(spend.unpricedModels) unpriced"), level: .warn) }
                    Spacer(minLength: 0)
                    if let old { if !entry.allOld { Status(text: t("\(t.age(old))前", "\(t.age(old)) old"), level: .warn) } }
                    else if !entry.allOld { Text(spend.unpricedModels > 0 ? t.clock(entry.newestCheck) : t.updated(entry.newestCheck)).foregroundStyle(Ink.secondary) }
                }.font(.system(size: 10 * s)).monospacedDigit().lineLimit(1)
            }
        }
    }
}
struct NoAccounts: View {
    let t: Words
    var body: some View {
        Notice(title: t("還沒有帳號資料", "No accounts yet"),
               detail: t("請開啟 T3 Code，並確認「T3 帳號額度 Widget」正在執行。第一次同步約需 30 秒。",
                         "Open T3 Code and make sure “T3 帳號額度 Widget” is running. The first sync takes about 30 seconds."))
    }
}
func isDue(_ row: Quota, at date: Date) -> Bool { (age(row.window.resetsAt, at: date) ?? -.infinity) > -60 }
/// Codex reset credits, or nil when there are none to use.
func creditText(_ account: Account, at date: Date, t: Words) -> String? {
    guard let credits = account.resetCredits, credits.availableCount > 0 else { return nil }
    let count = t("重置券 \(credits.availableCount) 張", "\(credits.availableCount) reset credit\(credits.availableCount == 1 ? "" : "s")")
    guard let expires = age(credits.nextExpiresAt, at: date), expires < 0 else { return count }
    return t("\(count) · \(t.age(-expires))後到期", "\(count) · expire\(credits.availableCount == 1 ? "s" : "") in \(t.age(-expires))")
}
struct T3QuotaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "T3FiveAccounts", provider: Provider()) { Tile(entry: $0) }
            .configurationDisplayName("T3 帳號額度 · Account Quotas")
            .description("所有帳號的剩餘額度與重置倒數。 Quota left and time to reset for every account.")
            .supportedFamilies([.systemLarge])
    }
}

struct SingleEntry: TimelineEntry { let date: Date; let account: Account?; var pace: AccountPace? = nil; var language = "zh"; var t: Words { Words(english: language == "en") } }
struct FixedProvider: TimelineProvider {
    let index: Int
    func placeholder(in context: Context) -> SingleEntry { read() }
    func getSnapshot(in context: Context, completion: @escaping (SingleEntry) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SingleEntry>) -> Void) {
        completion(Timeline(entries: [read()], policy: .after(Date().addingTimeInterval(300))))
    }
    func read() -> SingleEntry {
        let snapshot = Provider().read()
        let account = snapshot.accounts.indices.contains(index) ? snapshot.accounts[index] : nil
        return SingleEntry(date: snapshot.date, account: account, pace: snapshot.pace.first { $0.id == account?.id }, language: snapshot.language)
    }
}
struct SingleTile: View {
    let entry: SingleEntry
    @Environment(\.widgetFamily) var family
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget)
    }
    @ViewBuilder func layout(_ s: CGFloat) -> some View {
        if let account = entry.account { card(account, s) } else { NoAccounts(t: entry.t) }
    }
    func card(_ account: Account, _ s: CGFloat) -> some View {
        let t = entry.t
        let large = family == .systemLarge
        let old = account.usage != nil && account.needsUpdate(at: entry.date)
        let expired = old && account.usage?.usageRows.allSatisfy { isDue($0, at: entry.date) } == true
        let plan = account.plan.map { t.plan($0) }
        let checked = account.usage == nil ? nil : t.clock(account.usage?.updatedAt)
        let details = [plan, account.usage?.source == "hub" ? "CLI Proxy" : nil, checked]
        let header = { (details: [String?]) in
            HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
                ProviderMark(provider: account.provider, size: (large ? 15 : 12) * s)
                Text(providerName(account.provider)).font(.system(size: (large ? 18 : 15) * s, weight: .bold)).layoutPriority(2)
                Text(account.label).font(.system(size: 11 * s)).foregroundStyle(Ink.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Group {
                    if old, let seconds = age(account.usage?.updatedAt, at: entry.date) {
                        if expired { Text(t("\(t.age(seconds))前的資料", "Last read \(t.age(seconds)) ago")).foregroundStyle(Ink.secondary) }
                        else { Status(text: t("\(t.stale(account.staleReason)) · \(t.age(seconds))前", "\(t.stale(account.staleReason)) · \(t.age(seconds)) old"), level: .warn) }
                    } else {
                        Text(details.compactMap { $0 }.joined(separator: " · ")).foregroundStyle(Ink.secondary).lineLimit(1)
                    }
                }.font(.system(size: 11 * s)).layoutPriority(1)
            }
        }
        return VStack(alignment: .leading, spacing: (large ? 14 : account.usage?.usageRows.count == 2 ? 17 : 8) * s) {
            ViewThatFits(in: .horizontal) {
                if !large { header(details) }
                header(Array(details.dropLast()))
            }.accessibilityElement(children: .combine)
            if let usage = account.usage, !expired {
                let roomy = large || usage.usageRows.count == 1
                ForEach(Array(usage.usageRows.enumerated()), id: \.offset) { index, row in
                    if large && index > 0 { Spacer(minLength: 0).frame(maxHeight: 28 * s) }
                    window(row, account, old, roomy, !large ? 1 : usage.usageRows.count == 1 ? 1.8 : usage.usageRows.count == 2 ? 1.3 : 1, s)
                }
                if let credits = creditText(account, at: entry.date, t: t) {
                    Label(credits, systemImage: "arrow.counterclockwise.circle").font(.system(size: (large ? 12 : 11) * s)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                if large { Spacer(minLength: 0) }
                if large && !old {
                    HStack {
                        if entry.pace != nil { MarkLegend(t: t, s: s) }
                        Spacer(minLength: 0)
                        Text(t.updated(usage.updatedAt)).font(.system(size: 10 * s)).foregroundStyle(Ink.secondary)
                    }
                }
                if large && old { Text(t.fix(account.staleReason)).font(.system(size: 12 * s)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
                if !large { Spacer(minLength: 0) }
            } else {
                Notice(title: account.staleReason == nil ? (expired ? t("資料未更新", "Not updated") : t("尚無額度資料", "No quota read yet")) : t.stale(account.staleReason),
                       detail: t.fix(account.staleReason), level: account.staleReason == nil ? .plain : .warn)
            }
        }
    }
    /// One quota window. With room, the time details move under the bar and the reset gets its clock time.
    func window(_ row: Quota, _ account: Account, _ old: Bool, _ roomy: Bool, _ k: CGFloat, _ s: CGFloat) -> some View {
        let t = entry.t
        let due = isDue(row, at: entry.date)
        let pace = old || due ? nil : entry.pace?.windows.first { $0.title == row.title }
        let resets = t.until(row.window.resetsAt, from: entry.date)
        let status = Group {
            if let pace { PaceStatus(window: pace, t: t, compact: !roomy) }
            else { Status(text: due ? resets : t("\(resets)後重置", "Resets in \(resets)")) }
        }.font(.system(size: (roomy ? 12 * k.squareRoot() : 11) * s))
        return VStack(alignment: .leading, spacing: (roomy ? 7 * k : 5) * s) {
            HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
                Text(t.window(row.title)).font(.system(size: (roomy ? 14 * k.squareRoot() : 12) * s, weight: .medium)).foregroundStyle(old || due ? Ink.secondary : .primary)
                Spacer(minLength: 4)
                if !roomy { status }
                HStack(alignment: .firstTextBaseline, spacing: 3 * s) {
                    let word = Text(due ? "" : t("剩", "left")).font(.system(size: (roomy ? 12 : 11) * s)).foregroundStyle(Ink.secondary)
                    if !t.english { word }
                    Text(due ? "–" : percent(row.percentLeft)).font(.system(size: (roomy ? 28 * k : 16) * s, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(old || due ? Ink.secondary : Status.Level(out: pace?.runsOutIn).ink == .bad ? .bad : .primary)
                    if t.english { word }
                }
            }.lineLimit(1)
            QuotaBar(left: due ? 0 : row.percentLeft, ink: Ink(provider: account.provider), timeLeft: pace.map { 100 - $0.elapsedPercent }, old: old || due, level: Status.Level(out: pace?.runsOutIn))
                .frame(height: (roomy ? 10 * k.squareRoot() : 7) * s)
            if roomy {
                HStack(spacing: 8) {
                    status
                    Spacer(minLength: 0)
                    if !due, let raw = row.window.resetsAt, let reset = ISO8601DateFormatter().date(from: raw) {
                        Text(reset, format: .dateTime.weekday().hour().minute()).font(.system(size: 12 * k.squareRoot() * s)).foregroundStyle(Ink.secondary)
                            .environment(\.locale, t.locale)
                    }
                }.lineLimit(1)
            }
        }.accessibilityElement(children: .combine)
    }
}
struct FixedAccountWidget: Widget {
    let index: Int
    let name: String
    init() { self.index = 0; self.name = "Claude 1" }
    init(index: Int, name: String) { self.index = index; self.name = name }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "T3Account" + String(index), provider: FixedProvider(index: index)) { SingleTile(entry: $0) }
            .configurationDisplayName(name)
            .description("單一帳號的額度、使用速度與重置倒數。 One account: quota left, pace and time to reset.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
struct UsageTile: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    private var small: Bool { family == .systemSmall }

    var body: some View {
        Fitted { scale in layout(scale) }.containerBackground(.background, for: .widget)
    }

    private func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        let usage = (entry.spend?.usage ?? []).filter { $0.provider != "total" }
        // Without the dashboard, ComputAI's CLI gives no daily split; leave the column out instead of dashes.
        let yesterday = !small && entry.ledger?.yesterdayUSD != nil
        return VStack(alignment: .leading, spacing: 4 * s) {
            WidgetHeader(title: t("AI 花費", "AI Spend"), sources: small || entry.spend == nil ? [] : [t("以 API 價格換算 · 美元", "at API prices · USD")],
                         options: small || entry.spend == nil ? [] : [t.updated(entry.spend?.updatedAt)],
                         updatedAt: entry.spend?.updatedAt, date: entry.date, t: t, s: s)
            if let spend = entry.spend {
                Spacer(minLength: 0)
                Grid(alignment: .trailing, horizontalSpacing: (small ? 6 : 8) * s, verticalSpacing: (usage.count > 3 ? 3 : 5) * s) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text(t("今日", "Today"))
                        if yesterday { Text(t("昨日", "Yesterday")) }
                        Text(small ? t("本月", "Month") : t("本月", "This month"))
                    }.font(.system(size: 10 * s)).foregroundStyle(Ink.secondary)
                    GridRow {
                        Text(t("合計", "Total"))
                        amount(spend.todayUSD)
                        if yesterday { amount(entry.ledger?.yesterdayUSD) }
                        amount(spend.monthUSD)
                    }.font(.system(size: (small ? (spend.monthUSD >= 10000 ? 11 : 13) : 16) * s, weight: .bold))
                    ForEach(usage) { item in
                        GridRow {
                            HStack(spacing: 5 * s) {
                                ProviderMark(provider: item.provider, size: 8 * s)
                                Text(name(item.provider, t)).fixedSize()
                            }
                            amount(item.today.usd)
                            if yesterday { amount(item.yesterday.usd) }
                            amount(item.month.usd)
                        }.font(.system(size: (small ? 11 : 12) * s))
                    }
                }.monospacedDigit().lineLimit(1).foregroundStyle(isStale(spend.updatedAt, at: entry.date) ? Ink.secondary : .primary)
                Spacer(minLength: 0)
                footer(spend, t).font(.system(size: 10 * s)).lineLimit(1)
            } else {
                NoLedger(entry: entry, small: small)
            }
        }
    }

    @ViewBuilder private func footer(_ spend: Spend, _ t: Words) -> some View {
        if spend.unpricedModels > 0 {
            Status(text: small ? t("\(spend.unpricedModels) 個模型未計價", "\(spend.unpricedModels) unpriced")
                               : t("\(spend.unpricedModels) 個模型沒有價格，未計入", "\(spend.unpricedModels) model\(spend.unpricedModels == 1 ? "" : "s") without a price, not counted"), level: .warn)
        } else if small {
            Text(t("API 價格 · 美元", "API prices · USD")).foregroundStyle(Ink.secondary)
        } else if entry.ledger == nil {
            Text(t("執行 computai --web 可看每日明細", "Run computai --web for the daily split")).foregroundStyle(Ink.secondary)
        } else {
            Text(t("\(spend.devices) 台機器 · 來源 ComputAI", "\(spend.devices) machine\(spend.devices == 1 ? "" : "s") · from ComputAI")).foregroundStyle(Ink.secondary)
        }
    }

    private func amount(_ value: Double?) -> some View {
        Text(value.map { "$" + $0.formatted(.number.precision(.fractionLength(small ? 0 : 2))) } ?? "–")
            .minimumScaleFactor(0.65).frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func name(_ provider: String, _ t: Words) -> String {
        switch provider {
        case "claude": "Claude"
        case "codex": "Codex"
        case "gemini": "Gemini"
        default: t("其他", "Other")
        }
    }
}
struct SpendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "T3Spend", provider: Provider()) { UsageTile(entry: $0) }
            .configurationDisplayName("AI 花費 · AI Spend")
            .description("今日、昨日與本月花費，以 API 價格換算。 Today, yesterday and this month at API prices.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
struct TokenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ComputAITokens", provider: Provider()) { TrendTile(entry: $0, tokens: true) }
            .configurationDisplayName("14 天 Token 用量 · 14-Day Tokens")
            .description("最近 14 天每日 token 用量，含快取輸入。 Daily tokens for 14 days, cached input included.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
struct ComputAIWidgets: WidgetBundle {
    var body: some Widget {
        SpendWidget()
        TokenWidget()
        PaceWidget()
        TrendWidget()
        DeviceSpendWidget()
        MachinesWidget()
    }
}
@main struct T3WidgetBundle: WidgetBundle {
    var body: some Widget {
        ComputAIWidgets().body
        FixedAccountWidget(index: 0, name: "Claude 1 · 第一個帳號")
        FixedAccountWidget(index: 1, name: "Claude 2 · 第二個帳號")
        FixedAccountWidget(index: 2, name: "Claude 3 · 第三個帳號")
        FixedAccountWidget(index: 3, name: "Codex 1 · 第一個帳號")
        FixedAccountWidget(index: 4, name: "Codex 2 · 第二個帳號")
        FixedAccountWidget(index: 5, name: "Antigravity · Gemini")
        T3QuotaWidget()
    }
}
