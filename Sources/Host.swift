import AppKit
import WidgetKit
let t3CodeID = "com.t3tools.t3code"

/// What the app says when it is opened, which is also what clicking a widget does: whether the numbers are
/// current, and what to do for each account that isn't.
func statusMessage(accounts: [[String: Any]]?, english: Bool, now: Date) -> (title: String, text: String) {
    func t(_ zh: String, _ en: String) -> String { english ? en : zh }
    let add = t("加入小工具：在桌面按右鍵 → 編輯小工具 → 搜尋 T3。", "To add widgets: right-click the desktop → Edit Widgets → search for T3.")
    guard let accounts, !accounts.isEmpty else {
        return (t("還沒有帳號資料", "No accounts yet"), t("請開啟 T3 Code 並登入帳號，約 30 秒後會自動同步。", "Open T3 Code and sign in. Accounts sync on their own within about 30 seconds.") + "\n\n" + add)
    }
    let waiting = accounts.compactMap { account -> String? in
        let checked = ((account["usage"] as? [String: Any])?["updatedAt"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        if let checked, now.timeIntervalSince(checked) <= 900 { return nil }
        let fix = switch account["staleReason"] as? String {
        case "signedOut": t("請在 T3 Code 重新登入", "sign in again in T3 Code")
        case "usageAccess": t("請在 T3 Code → 設定 → Providers 開啟 Usage access", "turn on Usage access in T3 Code → Settings → Providers")
        case "rateLimited": t("查詢被限流，會自動重試", "rate limited, retries on its own")
        default: t("等待 T3 Code 更新", "waiting for T3 Code to refresh")
        }
        return "• \(account["label"] as? String ?? "?")\(t("：", ": "))\(fix)"
    }
    if waiting.isEmpty { return (t("\(accounts.count) 個帳號都是最新資料", accounts.count == 1 ? "Your account is up to date" : "All \(accounts.count) accounts are up to date"), add) }
    return (t("\(waiting.count) 個帳號需要處理", waiting.count == 1 ? "1 account isn't updating" : "\(waiting.count) accounts aren't updating"), waiting.joined(separator: "\n") + "\n\n" + add)
}
final class Delegate: NSObject, NSApplicationDelegate {
    var timer: Timer?
    var previous: Data?
    private var accounts: [[String: Any]]?
    // `defaults write tw.skyhong.t3usage language en` or zh; follows the macOS language by default.
    private var english: Bool {
        let language = UserDefaults.standard.string(forKey: "language") ?? "auto"
        return language == "auto" ? Locale.preferredLanguages.first?.hasPrefix("zh") != true : language == "en"
    }
    private var lastReload: [String: (state: Data, date: Date)] = [:]

    private func reload(_ kinds: [String], when state: [String: Any], interval: TimeInterval, force: Bool) throws {
        let data = try JSONSerialization.data(withJSONObject: state, options: [.sortedKeys])
        let now = Date()
        for kind in kinds {
            if !force, let last = lastReload[kind],
               last.state == data || now.timeIntervalSince(last.date) < interval { continue }
            lastReload[kind] = (data, now)
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        sync()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.sync() }
    }
    func sync(forceReload: Bool = false) {
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        p.arguments = [Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/reader.py").path, "--snapshot"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        do {
            try p.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            guard p.terminationStatus == 0, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let accounts = object["accounts"] as? [[String: Any]] else { return }
            var published: [String: Any] = ["accounts": accounts]
            self.accounts = accounts
            published["language"] = english ? "en" : "zh"
            for key in ["pace", "spend", "computai"] {
                if let value = object[key], !(value is NSNull) { published[key] = value }
            }
            let payload = try JSONSerialization.data(withJSONObject: published, options: [.sortedKeys])
            if payload != previous {
                let root = URL(fileURLWithPath: "/Users/Shared/T3QuotaWidget", isDirectory: true)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try payload.write(to: root.appendingPathComponent("accounts.json"), options: .atomic)
                previous = payload
            }
            // Poll timestamps and derived countdowns change even when the underlying quotas do not.
            let quotas = accounts.map { account in
                var account = account
                if var usage = account["usage"] as? [String: Any] {
                    usage.removeValue(forKey: "updatedAt")
                    account["usage"] = usage
                }
                return account
            }
            let accountKinds = accounts.indices.map { "T3Account\($0)" }
            try reload(["T3FiveAccounts", "ComputAIPace"] + accountKinds,
                       when: ["accounts": quotas, "language": published["language"] ?? NSNull()],
                       interval: 600, force: forceReload)

            // Spend changes independently of quotas. Ignore timestamp-only changes and let WidgetKit
            // pick up intermediate updates through the normal timeline.
            var spend = published["spend"] as? [String: Any] ?? [:]
            spend.removeValue(forKey: "updatedAt")
            let ledger = published["computai"] as? [String: Any] ?? [:]
            try reload(["T3Spend", "ComputAITrend", "ComputAIDeviceSpend"],
                       when: ["spend": spend, "days": ledger["days"] ?? NSNull(),
                              "devices": ledger["devices"] ?? NSNull(), "yesterdayUSD": ledger["yesterdayUSD"] ?? NSNull(),
                              "language": published["language"] ?? NSNull()],
                       interval: 1800, force: forceReload)
            try reload(["ComputAITokens"], when: ["days": ledger["tokenDays"] ?? NSNull(),
                       "language": published["language"] ?? NSNull()], interval: 1800, force: forceReload)
            if forceReload { WidgetCenter.shared.reloadTimelines(ofKind: "ComputAIMachines") }
        } catch { print(error); fflush(stdout) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        sync(forceReload: true)
        let message = statusMessage(accounts: accounts, english: english, now: Date())
        let alert = NSAlert()
        alert.messageText = message.title
        alert.informativeText = message.text
        alert.addButton(withTitle: english ? "OK" : "好")
        let t3 = NSWorkspace.shared.urlForApplication(withBundleIdentifier: t3CodeID)
        if t3 != nil { alert.addButton(withTitle: english ? "Open T3 Code" : "開啟 T3 Code") }
        NSApp.activate(ignoringOtherApps: true)   // a background app's alert would open behind other windows
        if alert.runModal() == .alertSecondButtonReturn, let t3 { NSWorkspace.shared.open(t3) }
        return true
    }
}
let app = NSApplication.shared; let delegate = Delegate(); app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
