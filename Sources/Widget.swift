import SwiftUI
import WidgetKit
import Foundation

struct Quota: Codable { var title: String; var percentLeft: Double; var window: Reset }
struct Reset: Codable { var resetsAt: String? }
/// source is "hub" when a usage hub (CLI Proxy) supplied the quota instead of T3's own check.
struct Usage: Codable { var updatedAt: String; var usageRows: [Quota]; var source: String? }
struct Credits: Codable { var availableCount: Int; var nextExpiresAt: String? }
/// staleReason says why the quota cannot be refreshed: signedOut, verifyAccount, usageAccess, rateLimited or turnedOff.
/// cached means the usage is the last one from before that reason; otherwise a hub supplied it in spite of the reason.
struct Account: Codable, Identifiable { var id: String; var provider: String; var label: String; var plan: String?; var resetCredits: Credits?; var usage: Usage?; var staleReason: String?; var cached: Bool? }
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
    /// AI gateway health (ComputAI gateway_log): provider overload vs 429s on your own accounts.
    struct Upstream: Codable {
        struct Hour: Codable { var overloaded: Int; var limited: Int; var refused: Int }
        struct Model: Codable { var model: String; var overloaded: Int; var limited: Int }
        var state: String; var successPercent: Double?; var overloaded: Int; var limited: Int; var refused: Int; var busy: Int
        var hours: [Hour]; var models: [Model]
        var directOK: Int?; var directRuns: Int?; var partial: Bool?
        var client: Int?; var probes: Int?
        struct Tasks: Codable {
            struct Bucket: Codable { var recovered: Int; var failed: Int }
            struct Source: Codable { var name: String; var failed: Int; var total: Int }
            var first: Int; var recovered: Int; var failed: Int
            var hours: [Bucket]; var sources: [Source]
            var completed: Int { first + recovered }
            var total: Int { completed + failed }
        }
        var tasks: Tasks?
        var displayState: String { partial == true && state != "task_fail" ? "partial" : state }
    }
    var upstream: Upstream?
    struct APIUsage: Codable {
        struct Meter: Codable {
            var input: Int; var cached: Int; var output: Int; var usd: Double?
            var start: String?; var gap: Bool; var metered: Int?; var history: Int?
        }
        var days: Int?
        var callsStart: String?
        var ok: Int; var failed: Int; var fresh: Int; var engines: Int; var partial: Bool
        var meter: Meter?
    }
    var skyFast: APIUsage?
    var skyQuality: APIUsage?
}
/// The reader's projection, in clock times. See LiveWindow for what it means at the moment a widget is drawn.
struct AccountPace: Codable {
    struct Window: Codable { var title: String; var percentLeft: Double; var windowMinutes: Double?; var resetsAt: String?; var runsOutAt: String?; var forecast: Bool? }
    var id: String?; var updatedAt: String; var windows: [Window]
}
struct Snapshot: Codable { var accounts: [Account]; var pace: [AccountPace]?; var spend: Spend?; var computai: Ledger?; var language: String? }

/// Picks the Traditional Chinese or English string. The host publishes the language (default zh).
struct Words {
    let english: Bool
    func callAsFunction(_ zh: String, _ en: String) -> String { english ? en : zh }
    /// A duration in at most two units; past ten hours, minutes no longer matter.
    func span(_ seconds: Double) -> String {
        let minutes = max(0, Int(seconds / 60))
        let units = minutes >= 1440 ? [(minutes / 1440, "天", "d"), (minutes % 1440 / 60, "小時", "h")]
                                    : [(minutes / 60, "小時", "h"), (minutes < 600 ? minutes % 60 : 0, "分", "m")]
        let shown = units.filter { $0.0 > 0 }.map { english ? "\($0.0)\($0.2)" : "\($0.0) \($0.1)" }
        return shown.isEmpty ? self("不到 1 分", "<1m") : shown.joined(separator: " ")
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
    /// The window name for a narrow column: 5-hour, Weekly, Fable.
    func shortWindow(_ title: String) -> String {
        let parts = title.components(separatedBy: " · ")
        return parts.count > 1 ? parts[1] : window(title)
    }
    func until(_ raw: String?, from date: Date) -> String {
        guard let raw, let reset = ISO8601DateFormatter().date(from: raw) else { return self("未提供", "n/a") }
        if reset <= date { return self("已過重置時間 · 等待新資料", "Reset time passed · waiting for data") }
        return span(reset.timeIntervalSince(date))
    }
    /// What is wrong with a quota that is old or missing, when the reader knows.
    func stale(_ reason: String?) -> String {
        switch reason {
        case "verifyAccount": self("帳號未確認", "Account not verified")
        case "signedOut": self("已登出", "Signed out")
        case "usageAccess": self("無讀取權限", "No access")
        case "rateLimited": self("查詢被拒", "Check refused")
        case "turnedOff": self("已停用", "Turned off")
        default: self("資料未更新", "Not updated")
        }
    }
    /// The next step for that reason, for cards with room to say it.
    func fix(_ reason: String?) -> String {
        switch reason {
        case "verifyAccount": self("請在 T3 Code 登入這個 Google 帳號，確認後才會顯示額度。", "Sign in to this Google account in T3 Code to see its quota.")
        case "signedOut": self("在 T3 Code 重新登入此帳號，額度就會恢復更新。", "Sign in again in T3 Code and its quota will come back.")
        case "usageAccess": self("T3 Code → Settings → Providers → 此帳號 → 開\u{2060}啟 Usage access。", "T3 Code → Settings → Providers → this account → turn on Usage access.")
        case "rateLimited": self("上次查詢被供應商拒絕，會自動重試，不需處理。", "The provider refused the last check. It retries on its own, nothing to do.")
        case "turnedOff": self("此帳號在 T3 Code 已停用，不再更新。", "This account is turned off in T3 Code, so it no longer updates.")
        default: self("請確認 T3 Code 正在執行，且已登入此帳號。", "Check that T3 Code is running and signed in to this account.")
        }
    }
    /// Reason and next step in one line, for a list.
    func task(_ reason: String?) -> String {
        switch reason {
        case "verifyAccount": self("請在 T3 Code 登入此 Google 帳號", "Sign in to this Google account in T3 Code")
        case "signedOut": self("請在 T3 Code 重新登入", "Sign in again in T3 Code")
        case "usageAccess": self("請在 Providers 開啟 Usage access", "Turn on Usage access in Providers")
        case "rateLimited": self("查詢被拒，會自動重試", "Check refused, retries on its own")
        case "turnedOff": self("在 T3 Code 已停用", "Turned off in T3 Code")
        default: self("尚未讀到，請確認 T3 Code 執行中", "Not read yet, check T3 Code is running")
        }
    }
    /// The next step alone, under a line that already says what is wrong.
    func step(_ reason: String?) -> String {
        switch reason {
        case "verifyAccount": self("請在 T3 Code 登入此 Google 帳號", "Sign in to this Google account in T3 Code")
        case "signedOut": self("請在 T3 Code 重新登入", "Sign in again in T3 Code")
        case "usageAccess": "T3 Code → Settings → Providers → Usage access"
        default: self("請確認 T3 Code 執行中，且已登入", "Check that T3 Code is running and signed in")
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
    var date: Date; let accounts: [Account]; var pace: [AccountPace] = []; var spend: Spend? = nil; var ledger: Ledger? = nil; var language = "zh"
    var t: Words { Words(english: language == "en") }
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), accounts: []) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = read()
        let entries = entry.moments.map { moment in var later = entry; later.date = moment; return later }
        completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(300))))
    }
    func read() -> Entry {
        let root = Optional(URL(fileURLWithPath: "/Users/Shared/T3QuotaWidget", isDirectory: true))
        guard let root, let data = try? Data(contentsOf: root.appendingPathComponent("accounts.json")),
              let value = try? JSONDecoder().decode(Snapshot.self, from: data) else { return Entry(date: Date(), accounts: []) }
        return Entry(date: Date(), accounts: value.accounts, pace: value.pace ?? [], spend: value.spend, ledger: value.computai, language: value.language ?? "zh")
    }
}
/// Fixed so amounts look the same whatever region the Mac is set to.
let amounts = Locale(identifier: "en_US")
func dollars(_ value: Double, cents: Bool = false) -> String { "$" + value.formatted(.number.precision(.fractionLength(cents ? 2 : 0)).locale(amounts)) }
/// Every color the widgets use. Provider hues are stepped separately for light and dark so they stay apart
/// for color-blind readers; warnings use their own hues and always come with a symbol and words. Desktop
/// widgets lose their color while another app is in front, so there neighbours in a
/// stacked bar get brightnesses far apart.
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
            case .codex: return .primary.opacity(0.36)
            case .gemini: return .primary.opacity(0.66)
            case .other: return .primary.opacity(0.16)
            case .secondary: return .primary.opacity(0.75)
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
    /// Turned off in T3 Code on purpose. That outranks everything its last reading says, however recent.
    var off: Bool { staleReason == "turnedOff" }
    /// Signed out or without access since its last reading, so nothing newer will come.
    var cutOff: Bool { cached == true && (staleReason == "signedOut" || staleReason == "usageAccess") }
    /// Turned off, cut off, old, or never read: its numbers can't be trusted to describe now.
    func needsUpdate(at date: Date) -> Bool { off || cutOff || isStale(usage?.updatedAt, at: date) }
    /// Whether the person has to do something. The app keeps asking T3 to refresh, so old data only becomes
    /// theirs to fix after an hour.
    func needsPerson(at date: Date) -> Bool {
        switch staleReason {
        case _ where !needsUpdate(at: date): false
        case "signedOut", "usageAccess", "verifyAccount": true
        case "rateLimited", "turnedOff": false
        default: (age(usage?.updatedAt, at: date) ?? .infinity) > 3600
        }
    }
    /// A signed-out account can only use a live hub reading, including in future timeline entries.
    func expired(at date: Date) -> Bool {
        needsUpdate(at: date) && (staleReason == "signedOut" || usage?.usageRows.allSatisfy { isDue($0, at: date) } == true)
    }
}
/// One window as it stands when the widget is drawn, which can be minutes after the snapshot was written.
struct LiveWindow {
    enum Outlook: Equatable {
        case usedUp
        /// Runs out in this many seconds, before its reset.
        case out(Double)
        /// Should have run out by now, but nothing newer has been read.
        case lapsed
        case lasts
        /// Can't be told: too early in the window, or T3 left out its length or reset time.
        case unknown
    }
    let title: String
    let percentLeft: Double
    /// Share of the window still to come, when its length is known.
    let timeLeft: Double?
    let resetsIn: Double?
    let outlook: Outlook
    /// nil once the window has reset: the old percentage says nothing about the new one.
    init?(_ window: AccountPace.Window, at date: Date) {
        let resets = age(window.resetsAt, at: date).map { -$0 }
        if let resets, resets <= 0 { return nil }
        title = window.title; percentLeft = window.percentLeft; resetsIn = resets
        timeLeft = window.windowMinutes.flatMap { minutes in resets.map { min(100, 100 * $0 / (minutes * 60)) } }
        if window.percentLeft <= 0 { outlook = .usedUp }
        else if let out = age(window.runsOutAt, at: date).map({ -$0 }) { outlook = out > 0 ? .out(out) : .lapsed }
        else { outlook = window.forecast == true ? .lasts : .unknown }
    }
    /// Sorts windows that run out before their reset, soonest first; nil for the others.
    var order: Double? {
        switch outlook {
        case .usedUp: 0
        case .lapsed: 1
        case .out(let seconds): max(2, seconds)
        case .lasts, .unknown: nil
        }
    }
}
extension Optional where Wrapped == AccountPace {
    func live(at date: Date) -> [LiveWindow] { self?.windows.compactMap { LiveWindow($0, at: date) } ?? [] }
}
extension [LiveWindow] {
    /// The one to show when there is room for one: the first to run out, then one that can't be told, then the lowest.
    var worst: LiveWindow? {
        func rank(_ window: LiveWindow) -> (Double, Int, Double) { (window.order ?? .infinity, window.outlook == .unknown ? 0 : 1, window.percentLeft) }
        return self.min { rank($0) < rank($1) }
    }
}
/// What the overviews say in their header: who is used up, who runs out first, and how many need the person.
struct Summary {
    let options: [String], level: Status.Level
    init(_ entry: Entry) {
        let t = entry.t
        if entry.allOff { options = [t("都已在 T3 Code 停用", "All turned off in T3 Code"), t("都已停用", "All turned off")]; level = .plain; return }
        let theirs = entry.accounts.filter { $0.needsPerson(at: entry.date) }.count
        if entry.allOld, let seconds = age(entry.newestCheck, at: entry.date) {
            let old = t("\(t.age(seconds))前的資料", "\(t.age(seconds)) old")
            // Old data alone is said once; with other reasons among them, the accounts are counted as usual.
            let mixed = entry.active.contains { ($0.staleReason != nil || $0.usage == nil) && $0.needsPerson(at: entry.date) }
            options = (mixed ? [t("\(old) · \(theirs) 個需處理", "\(old) · \(theirs) need\(theirs == 1 ? "s" : "") action")] : []) + [old]
            level = .warn
            return
        }
        let current = entry.accounts.filter { !$0.needsUpdate(at: entry.date) }
        let live = current.compactMap { account in
            entry.pace(account).worst.flatMap { $0.order == nil ? nil : (name: shortName(account, in: entry.accounts), window: $0) }
        }.sorted { $0.window.order! < $1.window.order! }
        let used = live.filter { $0.window.outlook == .usedUp }, early = live.filter { $0.window.outlook != .usedUp }
        let first = early.first.map { item in
            if case .out(let seconds) = item.window.outlook { return t("\(item.name) \(t.span(seconds))後用完", "\(item.name) out in \(t.span(seconds))") }
            return t("\(item.name) 可能已用完", "\(item.name) likely out")
        }
        let gone = used.isEmpty ? nil : used.count == 1 ? t("\(used[0].name) 已用完", "\(used[0].name) used up") : t("\(used.count) 個已用完", "\(used.count) used up")
        let waiting = entry.active.filter { $0.needsUpdate(at: entry.date) }.count - theirs
        let care = theirs > 0 ? t("\(theirs) 個需處理", "\(theirs) need\(theirs == 1 ? "s" : "") action") : waiting > 0 ? t("\(waiting) 個等待更新", "\(waiting) waiting") : nil
        // When it doesn't all fit, the account that runs out next is the last thing to go.
        let all = [[gone, first, care], [first ?? gone, care], [early.first.map(\.name) ?? gone, care], [care ?? first ?? gone]].map { $0.compactMap { $0 }.joined(separator: " · ") }
        // Only a window that was projected to last counts as on track; one that can't be told is said instead.
        let unknown = current.filter { entry.pace($0).contains { $0.outlook == .unknown } }.count
        let reset = current.filter { $0.usage?.usageRows.contains { isDue($0, at: entry.date) } == true }.count
        let calm = unknown == 0 && reset == 0
        options = entry.accounts.isEmpty ? [] : !all[0].isEmpty ? all : unknown > 0 ? [t("\(unknown) 個無法預測", "\(unknown) without a forecast")]
            : reset > 0 ? [t("\(reset) 個等待新資料", "\(reset) waiting for data")] : [t("都夠用到重置", "All on track")]
        level = entry.accounts.isEmpty ? .plain : !used.isEmpty ? .bad : early.first.map { Status.Level($0.window) } ?? (theirs > 0 ? .warn : waiting > 0 || !calm ? .plain : .good)
    }
}
extension Entry {
    /// The account's windows as they stand now, without those that have reset.
    func pace(_ account: Account) -> [LiveWindow] { pace.first { $0.id == account.id }.live(at: date) }
    /// Accounts that are meant to update.
    var active: [Account] { accounts.filter { !$0.off } }
    var allOff: Bool { !accounts.isEmpty && active.isEmpty }
    var allOld: Bool { !accounts.isEmpty && active.allSatisfy { $0.needsUpdate(at: date) } }
    /// When the words of a widget change without new data: a window resets or should run out, or a reading gets old.
    /// Every five minutes as well, for the countdowns. WidgetKit draws each of them at its time.
    var moments: [Date] {
        let read = accounts.compactMap { $0.usage?.updatedAt } + [spend?.updatedAt, ledger?.updatedAt].compactMap { $0 }
        let turns = accounts.flatMap { $0.usage?.usageRows ?? [] }.compactMap(\.window.resetsAt) + pace.flatMap(\.windows).compactMap(\.runsOutAt)
            + accounts.compactMap { $0.resetCredits?.nextExpiresAt }
        let clock = ISO8601DateFormatter()
        let times = turns.compactMap { clock.date(from: $0) } + read.compactMap { clock.date(from: $0) }.flatMap { [$0 + 901, $0 + 3601] }
            + stride(from: 300.0, through: 3600, by: 300).map { date + $0 }
        return [date] + Set(times.filter { $0 > date && $0 <= date + 3600 }).sorted().prefix(48)
    }
    /// Most urgent first: used up or running out, then waiting for the person, then the rest in their usual order.
    var sorted: [Account] {
        func rank(_ account: Account) -> Double {
            if account.needsPerson(at: date) { return 1e9 }
            if account.needsUpdate(at: date) { return 2e9 }
            return pace(account).worst?.order ?? 3e9
        }
        if allOld { return accounts }
        return accounts.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
    var needsPerson: Bool { accounts.contains { $0.needsPerson(at: date) } }
    var newestCheck: String? { active.compactMap { $0.usage?.updatedAt }.max() }
    /// Few enough windows to draw each one large in a large widget, and no account whose reason has to be said.
    var roomy: Bool { accounts.count <= 3 && accounts.allSatisfy { !$0.needsUpdate(at: date) } && accounts.compactMap { $0.usage?.usageRows.count }.reduce(0, +) <= 4 }
}
extension WidgetHeader {
    /// Header of the two overviews.
    init(overview title: String, unit: String?, _ entry: Entry, s: CGFloat) {
        let summary = Summary(entry)
        self.init(title: title, sources: entry.accounts.isEmpty ? [] : [unit].compactMap { $0 }, alerts: summary.options, level: summary.level, date: entry.date, t: entry.t, s: s)
    }
}

/// What to do about an account that isn't up to date, or that there is nothing to do yet.
func advice(_ account: Account, at date: Date, t: Words) -> String {
    account.staleReason == nil && !account.needsPerson(at: date) ? t("等待 T3 Code 更新，會自動重試。", "Waiting for T3 Code to refresh. It retries on its own.") : t.fix(account.staleReason)
}
/// Why an account isn't up to date: the reason if known, otherwise how old its numbers are.
func attention(_ account: Account, at date: Date, t: Words) -> Status {
    let old = age(account.usage?.updatedAt, at: date).map { t("\(t.age($0))前", "\(t.age($0)) old") }
    return Status(text: account.staleReason == nil ? old ?? t("尚未讀到", "Not read yet") : t.stale(account.staleReason), level: account.needsPerson(at: date) ? .warn : .plain)
}
/// Whether another account of the same provider has the same part before the @.
func hasTwin(_ account: Account, in accounts: [Account]) -> Bool {
    let name = account.label.components(separatedBy: "@")[0]
    return accounts.filter { $0.provider == account.provider && $0.label.components(separatedBy: "@")[0] == name }.count > 1
}
/// The part before the @, cut the same way everywhere. Two accounts of one provider that share it show their domain
/// instead, and names that start alike keep their ends.
func shortName(_ account: Account, in accounts: [Account]) -> String {
    func whole(_ account: Account) -> String {
        let parts = account.label.components(separatedBy: "@")
        return hasTwin(account, in: accounts) && parts.count > 1 ? "@" + parts[1] : parts[0]
    }
    let name = whole(account)
    guard name.count > 11 else { return name }
    let alike = accounts.contains { $0.id != account.id && whole($0).hasPrefix(name.prefix(9)) }
    return alike ? "…\(name.suffix(7))" : "\(name.prefix(9))…"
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
    /// Each level has its own symbol, so it still reads when the desktop fades widgets.
    enum Level { case plain, good, warn, soon, bad }
    let text: String
    var level: Level = .plain
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            switch level {
            case .plain: EmptyView()
            case .good: Image(systemName: "checkmark").imageScale(.small).foregroundStyle(Ink.good)
            case .warn: Image(systemName: "exclamationmark.triangle.fill").imageScale(.small)
            case .soon: Image(systemName: "exclamationmark.octagon.fill").imageScale(.small)
            case .bad: Image(systemName: "xmark.octagon.fill").imageScale(.small)
            }
            Text(text)
        }
        .foregroundStyle(level.ink)
        .fontWeight(level == .plain || level == .good ? .regular : .medium)
        .lineLimit(1)
    }
}
extension Status.Level {
    var ink: Ink {
        switch self {
        case .plain, .good: .secondary
        case .warn: .warn
        case .soon, .bad: .bad
        }
    }
    /// A number wears the color of the warning beside it.
    var number: Ink { self == .plain || self == .good ? .primary : ink }
    /// How urgent a window is: used up, about to stop the person (within the hour, or within six hours and
    /// then for six hours or more), running out some time before its reset, or fine.
    init(_ window: LiveWindow?) {
        switch window?.outlook {
        case .usedUp: self = .bad
        case .lapsed: self = .soon
        case .out(let seconds): self = seconds < 3600 || (seconds < 21600 && (window?.resetsIn ?? 0) - seconds >= 21600) ? .soon : .warn
        case .lasts, .unknown, nil: self = .plain
        }
    }
}
/// Title, where the data comes from, and a summary on the right that turns into the age of old data.
struct WidgetHeader: View {
    let title: String
    /// Unit or basis of the numbers, longest first.
    var sources: [String] = []
    /// A figure for the right side, in plain ink.
    var figure: String = ""
    /// What needs attention, most informative first. The first line that fits is shown whole; nothing is cut short.
    var alerts: [String] = []
    var level: Status.Level = .warn
    /// When this is old, its age is the alert.
    var updatedAt: String?
    let date: Date
    let t: Words
    var s: CGFloat = 1
    var body: some View {
        let old = age(updatedAt, at: date).flatMap { $0 > 900 ? [t("\(t.age($0))前的資料", "\(t.age($0)) old"), t("\(t.age($0))前", "\(t.age($0)) old")] : nil }
        let alerts = old ?? (alerts.isEmpty ? [""] : alerts)
        // The figure is the last thing to go.
        let lines = (figure.isEmpty ? [""] : [figure, ""]).flatMap { figure in alerts.flatMap { alert in (sources + [""]).map { [alert, figure, $0] } } }
        ViewThatFits(in: .horizontal) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
                    Text(title).font(.system(size: 14 * s, weight: .bold)).layoutPriority(2)
                    if !line[2].isEmpty { Text(line[2]).foregroundStyle(Ink.secondary) }
                    Spacer(minLength: 4)
                    if !line[1].isEmpty { Text(line[1]).foregroundStyle(Ink.secondary) }
                    if !line[0].isEmpty { Status(text: line[0], level: old == nil ? level : .warn).layoutPriority(1) }
                }
            }
        }.font(.system(size: 11 * s)).lineLimit(1).padding(.bottom, 2 * s).accessibilityElement(children: .combine)
    }
}

/// The last line of every widget. When the data was read is always at the bottom right; once it is too old,
/// the app to check takes its place.
struct Footer<Note: View>: View {
    let updatedAt: String?
    let source: String
    let date: Date
    let t: Words
    var brief = false
    /// Say how old the data is here, for a header with no room for it.
    var showsAge = false
    /// False when there is nothing the person can do about old data here.
    var act = true
    /// Nothing is meant to update, so there is no time to say.
    var paused = false
    var s: CGFloat = 1
    /// Called with true for a shorter version, when the full one doesn't fit.
    @ViewBuilder let note: (Bool) -> Note
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { note(false); Spacer(minLength: 0); time(brief) }
            HStack(spacing: 8) { note(false); Spacer(minLength: 0); time(true) }
            HStack(spacing: 8) { note(true); Spacer(minLength: 0); time(true) }
            HStack(spacing: 8) { Spacer(minLength: 0); time(true) }
        }.font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(1)
    }
    @ViewBuilder private func time(_ brief: Bool) -> some View {
        let seconds = age(updatedAt, at: date) ?? .infinity
        if paused { EmptyView() }
        else if showsAge && seconds > 900 { Status(text: t("\(t.age(seconds))前", "\(t.age(seconds)) old"), level: .warn) }
        else if seconds > 3600 && act { Status(text: t("請檢查 \(source)", "Check \(source)"), level: .warn) }
        else if seconds > 900 { Text(t("等待 \(source) 更新", "Waiting for \(source)")) }
        else { Text(brief ? t.clock(updatedAt) : t.updated(updatedAt)) }
    }
}

/// One line of explanation and the next step, for a widget with nothing to draw.
struct Notice: View {
    let title: String
    let detail: String
    var command: String?
    /// What clicking the widget does.
    var action: String?
    var level: Status.Level = .plain
    /// Larger in a large widget.
    var k: CGFloat = 1
    var body: some View {
        VStack(alignment: .leading, spacing: 4 * k) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if level == .warn { Image(systemName: "exclamationmark.triangle.fill").imageScale(.small) }
                Text(title).fixedSize(horizontal: false, vertical: true)
            }.font(.system(size: 13 * k, weight: .semibold)).foregroundStyle(level == .warn ? Ink.warn : .primary)
            Text(detail).font(.system(size: 12 * k)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            if let command { Text(command).font(.system(size: 12 * k, weight: .medium, design: .monospaced)).lineLimit(1) }
            if let action { Text(action).font(.system(size: 12 * k, weight: .medium)).foregroundStyle(Ink.accent) }
        }.padding(.top, k > 1 ? 14 : 0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: k > 1 ? .topLeading : .leading).accessibilityElement(children: .combine)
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
            let mark: CGFloat? = timeLeft.map { min(g.size.width - 1, max(1, g.size.width * CGFloat($0) / 100)) }
            ZStack(alignment: .leading) {
                Pieces(end: 1, gap: mark).fill(Color.primary.opacity(0.14))
                Pieces(end: left / 100, gap: mark).fill(fill)
            }.clipShape(Capsule())
            if let mark { Capsule().fill(Color.primary).frame(width: 2, height: g.size.height + 4).offset(x: mark - 1, y: -2) }
        }.accessibilityHidden(true)
    }
}

/// A bar from the left edge to end, with a gap around the mark so the mark shows on any fill.
struct Pieces: Shape {
    let end: CGFloat
    let gap: CGFloat?
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let end = rect.width * end
        guard let gap else { path.addRect(CGRect(x: 0, y: 0, width: end, height: rect.height)); return path }
        path.addRect(CGRect(x: 0, y: 0, width: max(0, min(end, gap - 2.5)), height: rect.height))
        if end > gap + 2.5 { path.addRect(CGRect(x: gap + 2.5, y: 0, width: end - gap - 2.5, height: rect.height)) }
        return path
    }
}

struct AccountName: View {
    let account: Account
    let name: String
    let s: CGFloat
    var lines = 1
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5 * s) {
            ProviderMark(provider: account.provider, size: 9 * s)
            Text(name).fontWeight(.semibold).lineLimit(lines).minimumScaleFactor(0.85).fixedSize(horizontal: false, vertical: lines > 1)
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
                let name = account.label.components(separatedBy: "@")[0]
                AccountName(account: account, name: name.count > 11 && !old && !hasTwin(account, in: entry.accounts) ? name : shortName(account, in: entry.accounts), s: s, lines: name.count > 11 && !old && !hasTwin(account, in: entry.accounts) ? 2 : 1).font(.system(size: 12 * s))
                if old || name.count <= 11 { Group {
                    if old && !(entry.allOld && account.staleReason == nil && account.usage != nil) { attention(account, at: entry.date, t: entry.t) }
                    else { Text(account.plan == nil ? providerName(account.provider) : entry.t.plan(account.plan)).foregroundStyle(Ink.secondary).lineLimit(1).minimumScaleFactor(0.85) }
                    if old && account.staleReason == nil && account.usage != nil && !entry.allOld && account.needsPerson(at: entry.date) {
                        Text(entry.t("請檢查 T3 Code", "Check T3 Code")).foregroundStyle(Ink.secondary)
                    }
                }.font(.system(size: 10 * s)) }
            }.frame(width: 98 * s, alignment: .leading)
            VStack(alignment: .leading, spacing: 3 * s) {
                if account.usage == nil || account.expired(at: entry.date) {
                    Text(advice(account, at: entry.date, t: entry.t)).font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                } else {
                    rows
                    if account.staleReason != nil && account.needsPerson(at: entry.date) {
                        Text(entry.t.task(account.staleReason)).font(.system(size: 10 * s)).lineLimit(1)
                    }
                }
            }.font(.system(size: 11 * s)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One window in the full list: name, bar, what is left, and when it resets or, if that comes first, runs out.
struct QuotaRow: View {
    let account: Account
    let quota: Quota
    let entry: Entry
    let s: CGFloat
    var body: some View {
        let t = entry.t
        let due = isDue(quota, at: entry.date), old = due || account.needsUpdate(at: entry.date)
        let window = old ? nil : entry.pace(account).first { $0.title == quota.title }
        let level = Status.Level(window)
        HStack(spacing: 5 * s) {
            Text(t.shortWindow(quota.title)).lineLimit(1).frame(width: (t.english ? 41 : 34) * s, alignment: .leading)
            QuotaBar(left: due ? 0 : quota.percentLeft, ink: Ink(provider: account.provider), timeLeft: window?.timeLeft, old: old, level: level).frame(height: 5 * s)
            Text(due ? "–" : percent(quota.percentLeft)).fontWeight(.semibold).monospacedDigit().lineLimit(1)
                .minimumScaleFactor(0.85).foregroundStyle(old ? Ink.secondary : level.number).frame(width: 38 * s, alignment: .trailing)
            Group {
                if let window, level != .plain { PaceStatus(window: window, t: t, short: true) }
                else { Status(text: due ? account.off ? t("已過重置", "Reset") : t("等待新資料", "Waiting") : quota.window.resetsAt == nil ? "–" : t("\(t.until(quota.window.resetsAt, from: entry.date))後重置", "Resets \(t.until(quota.window.resetsAt, from: entry.date))")) }
            }.frame(width: (t.english ? 95 : 114) * s, alignment: .trailing)
        }.foregroundStyle(old ? Ink.secondary : .primary).accessibilityElement(children: .combine)
    }
}
/// Every account, spread over the height. With only a few windows each is drawn large.
struct AccountList: View {
    let entry: Entry
    let s: CGFloat
    var body: some View {
        let accounts = entry.sorted
        ForEach(accounts) { account in
            if account.id != accounts.first?.id {
                Spacer(minLength: 6 * s); Divider(); Spacer(minLength: 6 * s)
            }
            let credits = creditText(account, at: entry.date, t: entry.t)
            if entry.roomy, let usage = account.usage {
                HStack(alignment: .firstTextBaseline) {
                    AccountName(account: account, name: account.label, s: s * 1.15).font(.system(size: 14 * s))
                    Spacer(minLength: 4)
                    Text(account.plan.map { entry.t.plan($0) } ?? "").font(.system(size: 11 * s)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                ForEach(Array(usage.usageRows.enumerated()), id: \.offset) { _, quota in
                    Spacer(minLength: 6 * s)
                    WindowCard(quota: quota, account: account, pace: entry.pace(account), date: entry.date, t: entry.t, roomy: true, k: 0.8, s: s)
                }
                if let credits { Text(credits).font(.system(size: 12 * s)).foregroundStyle(Ink.secondary).padding(.top, 4 * s) }
            } else {
                AccountBlock(account: account, entry: entry, s: s) {
                    ForEach(Array((account.usage?.usageRows ?? []).enumerated()), id: \.offset) { _, quota in
                        QuotaRow(account: account, quota: quota, entry: entry, s: s)
                    }
                    if let credits { Text(credits).font(.system(size: 10 * s)).foregroundStyle(Ink.secondary).lineLimit(1) }
                }
            }
        }
    }
}

struct Tile: View {
    let entry: Entry
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget).widgetURL(entry.accounts.isEmpty ? openT3 : nil)
    }
    func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        return VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(overview: t("剩餘額度", "Quota Left"), unit: nil, entry, s: s)
            if entry.accounts.isEmpty { NoAccounts(t: t, k: 1.25) } else {
                Spacer(minLength: 5 * s)
                AccountList(entry: entry, s: s)
                Spacer(minLength: 8 * s)
                Footer(updatedAt: entry.newestCheck, source: "T3 Code", date: entry.date, t: t, act: entry.needsPerson, paused: entry.allOff, s: s) { short in
                    if let spend = entry.spend {
                        let old = isStale(spend.updatedAt, at: entry.date)
                        Text(short ? "API" : t("API 價格", "API prices"))
                        Text(short ? t("今日 \(dollars(spend.todayUSD)) · 本月 \(dollars(spend.monthUSD))", "Today \(dollars(spend.todayUSD)) · Mo \(dollars(spend.monthUSD))") : t("今日 \(dollars(spend.todayUSD)) · 本月 \(dollars(spend.monthUSD))", "Today \(dollars(spend.todayUSD)) · Month \(dollars(spend.monthUSD))"))
                            .fontWeight(.semibold).foregroundStyle(old ? Ink.secondary : .primary)
                        if old && !entry.allOld, let seconds = age(spend.updatedAt, at: entry.date) { Status(text: t("\(t.age(seconds))前", "\(t.age(seconds)) old"), level: .warn) }
                        else if spend.unpricedModels > 0 { Status(text: short ? t("\(spend.unpricedModels) 個未計價", "\(spend.unpricedModels) unpriced") : t("\(spend.unpricedModels) 個模型未計價", "\(spend.unpricedModels) models unpriced"), level: .warn) }
                    }
                }
            }
        }
    }
}
/// Opens T3 Code, for widgets whose only content is a step to take there.
let openT3 = URL(string: "t3quota://t3")
struct NoAccounts: View {
    let t: Words
    var k: CGFloat = 1
    var body: some View {
        Notice(title: t("還沒有帳號資料", "No accounts yet"),
               detail: t("請開啟 T3 Code 並登入帳號，約 30 秒後會自動出現。",
                         "Open T3 Code and sign in. Accounts appear on their own within about 30 seconds."), action: t("點一下開啟 T3 Code", "Click to open T3 Code"), k: k)
    }
}
/// Its reset time has come, so the percentage belongs to a window that is over. LiveWindow draws the same line.
func isDue(_ row: Quota, at date: Date) -> Bool { (age(row.window.resetsAt, at: date) ?? -.infinity) >= 0 }
extension Account {
    /// Missing or expired evidence is different from a reported zero.
    func currentCredits(at date: Date) -> Credits? {
        guard !needsUpdate(at: date), let credits = resetCredits else { return nil }
        if credits.availableCount > 0, let expiry = credits.nextExpiresAt,
           (age(expiry, at: date) ?? 0) >= 0 { return nil }
        return credits
    }

    func nextReset(at date: Date, prioritizing urgent: LiveWindow? = nil) -> Quota? {
        guard !needsUpdate(at: date), let rows = usage?.usageRows else { return nil }
        let upcoming = rows.filter { (age($0.window.resetsAt, at: date) ?? 0) < 0 }
        if let urgent, urgent.order != nil, let row = upcoming.first(where: { $0.title == urgent.title }) {
            return row
        }
        // The reader normalizes these timestamps to ISO 8601 in UTC.
        return upcoming.min { ($0.window.resetsAt ?? "") < ($1.window.resetsAt ?? "") }
    }
}

extension Words {
    /// The absolute date matters when comparing similar multi-day countdowns.
    func resetTime(_ raw: String?) -> String {
        guard let raw, let date = ISO8601DateFormatter().date(from: raw) else { return "" }
        return date.formatted(.verbatim("\(month: .defaultDigits)/\(day: .defaultDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", timeZone: .current, calendar: .init(identifier: .gregorian)))
    }
}

func creditText(_ account: Account, at date: Date, t: Words) -> String? {
    guard let credits = account.currentCredits(at: date) else { return nil }
    let n = credits.availableCount
    let count = t("可重置 \(n) 次", "\(n) reset credit\(n == 1 ? "" : "s")")
    guard n > 0, let expiry = credits.nextExpiresAt else { return count }
    return t("\(count) · \(t.resetTime(expiry)) 到期", "\(count) · \(n == 1 ? "expires" : "next expires") \(t.resetTime(expiry))")
}
struct T3QuotaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "T3FiveAccounts", provider: Provider()) { Tile(entry: $0) }
            .configurationDisplayName("T3 剩餘額度 · Quota Left")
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
        let snapshot = Provider().read()
        let entries = snapshot.moments.map { entry(snapshot, at: $0) }
        completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(300))))
    }
    func read() -> SingleEntry {
        let snapshot = Provider().read()
        return entry(snapshot, at: snapshot.date)
    }
    private func entry(_ snapshot: Entry, at date: Date) -> SingleEntry {
        let account = snapshot.accounts.indices.contains(index) ? snapshot.accounts[index] : nil
        return SingleEntry(date: date, account: account, pace: snapshot.pace.first { $0.id == account?.id }, language: snapshot.language)
    }
}
struct SingleTile: View {
    let entry: SingleEntry
    @Environment(\.widgetFamily) var family
    var body: some View {
        Fitted { s in layout(s) }.containerBackground(.background, for: .widget)
            .widgetURL(entry.account.map { ($0.usage == nil || $0.expired(at: entry.date)) && $0.needsPerson(at: entry.date) } ?? true ? openT3 : nil)
    }
    @ViewBuilder func layout(_ s: CGFloat) -> some View {
        if let account = entry.account { card(account, s) } else { NoAccounts(t: entry.t, k: family == .systemLarge ? 1.25 : 1) }
    }
    func card(_ account: Account, _ s: CGFloat) -> some View {
        let t = entry.t, large = family == .systemLarge
        let old = account.usage != nil && account.needsUpdate(at: entry.date), expired = account.expired(at: entry.date)
        let credits = creditText(account, at: entry.date, t: t)
        return VStack(alignment: .leading, spacing: 0) {
            Group {
                if large {
                    VStack(alignment: .leading, spacing: 3 * s) {
                        header(account, "", old, s)
                        Text(account.label).font(.system(size: 13 * s)).foregroundStyle(Ink.secondary).lineLimit(1).truncationMode(.middle)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        header(account, account.label, old, s)
                        header(account, account.label.components(separatedBy: "@")[0], old, s)
                    }
                }
            }.accessibilityElement(children: .combine)
            if let usage = account.usage, !expired {
                let count = usage.usageRows.count
                ForEach(Array(usage.usageRows.enumerated()), id: \.offset) { _, quota in
                    Spacer(minLength: (large ? 12 : 5) * s)
                    WindowCard(quota: quota, account: account, pace: entry.pace.live(at: entry.date), date: entry.date, t: t, roomy: large || count == 1, k: !large ? 1 : count == 1 ? 2 : count == 2 ? 1.4 : 1, s: s)
                }
                if large, let credits {
                    Spacer(minLength: 0)
                    Label(credits, systemImage: "arrow.counterclockwise.circle").font(.system(size: 14 * s)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                Spacer(minLength: 6 * s)
                if large && old { Text(advice(account, at: entry.date, t: t)).font(.system(size: 12 * s)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
                else if old && !account.needsPerson(at: entry.date) { Text(account.off ? t.fix(account.staleReason) : t("會自動重試", "Retries on its own")).font(.system(size: 10 * s)).foregroundStyle(Ink.secondary) }
                else if old && account.staleReason != nil { Status(text: t.step(account.staleReason), level: .warn).font(.system(size: 10 * s)) }
                else {
                    Footer(updatedAt: usage.updatedAt, source: "T3 Code", date: entry.date, t: t, s: s) { _ in
                        if !large, let credits { Text(credits) }
                        else if !large, count > 1, let next = account.nextReset(at: entry.date) {
                            Text(t.shortWindow(next.title) + t(" 重置 ", " resets ") + t.resetTime(next.window.resetsAt))
                        }
                    }
                }
            } else {
                Notice(title: account.staleReason == nil ? (expired ? t("資料未更新", "Not updated") : t("尚無額度資料", "No quota read yet")) : t.stale(account.staleReason),
                       detail: advice(account, at: entry.date, t: t), action: account.needsPerson(at: entry.date) ? t("點一下開啟 T3 Code", "Click to open T3 Code") : nil, level: account.needsPerson(at: entry.date) ? .warn : .plain, k: large ? 1.25 : 1)
            }
        }
    }
    private func header(_ account: Account, _ name: String, _ old: Bool, _ s: CGFloat) -> some View {
        let t = entry.t, large = family == .systemLarge
        return HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
            ProviderMark(provider: account.provider, size: (large ? 15 : 12) * s)
            Text(providerName(account.provider)).font(.system(size: (large ? 18 : 15) * s, weight: .bold)).layoutPriority(2)
            Text(name).foregroundStyle(Ink.secondary).truncationMode(.middle)
            Spacer(minLength: 4)
            Group {
                if old, let seconds = age(account.usage?.updatedAt, at: entry.date) {
                    let when = t("\(t.age(seconds))前的資料", "\(t.age(seconds)) old")
                    if account.expired(at: entry.date) { Text(t("上次讀到：\(t.age(seconds))前", "Last read \(t.age(seconds)) ago")).foregroundStyle(Ink.secondary) }
                    else { Status(text: account.staleReason == nil ? when : "\(t.stale(account.staleReason)) · \(when)", level: account.needsPerson(at: entry.date) ? .warn : .plain) }
                } else {
                    Text([account.plan.map { t.plan($0) }, account.usage?.source == "hub" ? t("經 CLI Proxy", "via CLI Proxy") : nil].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(Ink.secondary)
                }
            }.layoutPriority(1)
        }.font(.system(size: 11 * s)).lineLimit(1)
    }
}
/// One quota window with its full wording. With room, the time details move under the bar and the reset gets its clock time.
struct WindowCard: View {
    let quota: Quota
    let account: Account
    let pace: [LiveWindow]
    let date: Date
    let t: Words
    let roomy: Bool
    let k: CGFloat
    let s: CGFloat
    var body: some View {
        let due = isDue(quota, at: date), old = due || account.needsUpdate(at: date)
        let window = old ? nil : pace.first { $0.title == quota.title }
        let level = Status.Level(window)
        let resets = due && account.off ? t("已過重置時間", "Reset time passed") : t.until(quota.window.resetsAt, from: date)
        let status = Group {
            if let window { PaceStatus(window: window, t: t, compact: !roomy) }
            else { Status(text: due ? resets : quota.window.resetsAt == nil ? t("未提供重置時間", "No reset time") : t("\(resets)後重置", "Resets in \(resets)")) }
        }.font(.system(size: (roomy ? 12 * max(1, k.squareRoot()) : 11) * s))
        VStack(alignment: .leading, spacing: (roomy ? 7 * k : 4) * s) {
            HStack(alignment: .firstTextBaseline, spacing: 8 * s) {
                Text(t.window(quota.title)).font(.system(size: (roomy ? 14 * max(1, k.squareRoot()) : 12) * s, weight: .medium)).foregroundStyle(old ? Ink.secondary : .primary)
                Spacer(minLength: 4)
                if !roomy { status }
                HStack(alignment: .firstTextBaseline, spacing: 3 * s) {
                    let word = Text(due ? "" : t("剩", "left")).font(.system(size: (roomy ? 12 : 11) * s)).foregroundStyle(Ink.secondary)
                    if !t.english { word }
                    Text(due ? "–" : percent(quota.percentLeft)).font(.system(size: (roomy ? 28 * k : 16) * s, weight: .semibold)).monospacedDigit().foregroundStyle(old ? Ink.secondary : level.number)
                    if t.english { word }
                }
            }.lineLimit(1)
            QuotaBar(left: due ? 0 : quota.percentLeft, ink: Ink(provider: account.provider), timeLeft: window?.timeLeft, old: old, level: level)
                .frame(height: (roomy ? 10 * k.squareRoot() : 7) * s)
            if roomy {
                HStack(spacing: 8) {
                    status
                    Spacer(minLength: 0)
                    if !due, let raw = quota.window.resetsAt, let reset = ISO8601DateFormatter().date(from: raw) {
                        Text(reset, format: .dateTime.weekday().hour().minute()).font(.system(size: 12 * max(1, k.squareRoot()) * s)).foregroundStyle(Ink.secondary)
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
        Fitted { scale in layout(scale) }.containerBackground(.background, for: .widget).widgetURL(setupLink(entry, needsDashboard: false))
    }

    private func layout(_ s: CGFloat) -> some View {
        let t = entry.t
        return VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(title: t("AI 花費", "AI Spend"), sources: small || entry.spend == nil ? [] : [t("以 API 價格換算 · 美元", "at API prices · USD")],
                         updatedAt: entry.spend?.updatedAt, date: entry.date, t: t, s: s)
            if let spend = entry.spend {
                Spacer(minLength: 0)
                // Both totals keep one size: the largest at which the widest still fits.
                if small { ViewThatFits(in: .horizontal) { table(spend, 13, s); table(spend, 12, s); table(spend, 11, s); table(spend, 10, s); table(spend, 9.3, s) } }
                else { table(spend, 16, s) }
                Spacer(minLength: 0)
                Footer(updatedAt: spend.updatedAt, source: "ComputAI", date: entry.date, t: t, brief: small, s: s) { _ in note(spend, t) }
            } else {
                NoLedger(entry: entry, small: small)
            }
        }
    }

    private func table(_ spend: Spend, _ total: CGFloat, _ s: CGFloat) -> some View {
        let t = entry.t
        let usage = (spend.usage ?? []).filter { $0.provider != "total" }
        // Without the dashboard, ComputAI's CLI gives no daily split; leave the column out instead of dashes.
        let yesterday = !small && entry.ledger?.yesterdayUSD != nil
        return Grid(alignment: .trailing, horizontalSpacing: (small ? 4 : 8) * s, verticalSpacing: (usage.count > 3 ? 1 : 4) * s) {
            GridRow {
                Text("").gridColumnAlignment(.leading).frame(maxWidth: small ? .infinity : nil)
                Text(t("今日", "Today"))
                if yesterday { Text(t("昨日", "Yesterday")) }
                Text(small ? t("本月", "Month") : t("本月", "This month"))
            }.font(.system(size: 10 * s)).foregroundStyle(Ink.secondary)
            GridRow {
                Text(t("合計", "Total"))
                amount(spend.todayUSD)
                if yesterday { amount(entry.ledger?.yesterdayUSD) }
                amount(spend.monthUSD)
            }.font(.system(size: total * s, weight: .bold))
            ForEach(usage) { item in
                GridRow {
                    HStack(spacing: 5 * s) {
                        ProviderMark(provider: item.provider, size: (small ? 8 : 9.5) * s)
                        Text(name(item.provider, t)).fixedSize()
                    }
                    amount(item.today.usd)
                    if yesterday { amount(item.yesterday.usd) }
                    amount(item.month.usd)
                }.font(.system(size: min(total, small ? 11 : usage.count > 3 ? 12 : 13) * s))
            }
        }.monospacedDigit().lineLimit(1).foregroundStyle(isStale(spend.updatedAt, at: entry.date) ? Ink.secondary : .primary)
    }

    @ViewBuilder private func note(_ spend: Spend, _ t: Words) -> some View {
        if spend.unpricedModels > 0 {
            Status(text: small ? t("\(spend.unpricedModels) 個未計價", "\(spend.unpricedModels) unpriced")
                               : t("\(spend.unpricedModels) 個模型沒有價格，未計入", "\(spend.unpricedModels) model\(spend.unpricedModels == 1 ? "" : "s") without a price, not counted"), level: .warn)
        } else if small {
            Text(t("API · 美元", "API · USD"))
        } else if entry.ledger == nil {
            Text(t("執行 computai --web 可看每日明細", "Run computai --web for the daily split"))
        } else {
            Text(t("\(spend.devices) 台機器 · 來源 ComputAI", "\(spend.devices) machine\(spend.devices == 1 ? "" : "s") · from ComputAI"))
        }
    }

    private func amount(_ value: Double?) -> some View {
        Text(value.map { small && $0 >= 10000 ? "$" + $0.formatted(.number.notation(.compactName).precision(.significantDigits(3)).locale(amounts)) : dollars($0, cents: !small && (0.01..<100).contains(entry.spend?.monthUSD ?? 0)) } ?? "–").fixedSize().frame(maxWidth: small ? nil : .infinity, alignment: .trailing)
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
        SkyFastWidget()
        TokenWidget()
        PaceWidget()
        TrendWidget()
        DeviceSpendWidget()
        MachinesWidget()
        UpstreamWidget()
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
        FixedAccountWidget(index: 6, name: "Antigravity · Gemini 2")
        T3QuotaWidget()
    }
}
