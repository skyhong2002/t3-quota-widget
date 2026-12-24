import AppKit
import WidgetKit
let t3CodeID = "com.t3tools.t3code"

/// What the app says when it is opened, which is also what clicking a widget does: whether the numbers are
/// current, and what to do for each account that isn't. How to add widgets is only said while none are placed.
func statusMessage(accounts: [[String: Any]]?, pace: [[String: Any]] = [], hasWidgets: Bool, english: Bool, now: Date) -> (title: String, text: String, needsAction: Bool) {
    func t(_ zh: String, _ en: String) -> String { english ? en : zh }
    let add = hasWidgets ? [] : [t("加入小工具：在桌面按右鍵 → 編輯小工具 → 搜尋 T3。", "To add widgets: right-click the desktop → Edit Widgets → search for T3.")]
    guard let accounts, !accounts.isEmpty else {
        return (t("還沒有帳號資料", "No accounts yet"), ([t("請開啟 T3 Code 並登入帳號，約 30 秒後會自動出現。", "Open T3 Code and sign in. Accounts appear on their own within about 30 seconds.")] + add).joined(separator: "\n\n"), true)
    }
    var action: [String] = [], waiting: [String] = [], current = [String: String](), off: [String] = []
    for account in accounts {
        let checked = ((account["usage"] as? [String: Any])?["updatedAt"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        if let checked, now.timeIntervalSince(checked) <= 900 { if let id = account["id"] as? String { current[id] = account["label"] as? String ?? "?" }; continue }
        let line = "• \(account["label"] as? String ?? "?")\(t("：", ": "))"
        // Same rule as Account.needsPerson in Widget.swift: old data is theirs to fix only after an hour.
        switch account["staleReason"] as? String {
        case "signedOut": action.append(line + t("請重新登入", "sign in again"))
        case "usageAccess": action.append(line + t("在 Settings → Providers 開啟 Usage access", "turn on Usage access in Settings → Providers"))
        case "turnedOff": off.append("• \(account["label"] as? String ?? "?")")
        case "rateLimited": waiting.append(line + t("上次查詢被拒，會自動重試", "last check refused, retries on its own"))
        default:
            if let checked, now.timeIntervalSince(checked) <= 3600 { waiting.append(line + t("等待 T3 Code 更新", "waiting for T3 Code to refresh")) }
            else { action.append(line + t("確認 T3 Code 正在執行，且已登入", "check that T3 Code is running and signed in")) }
        }
    }
    if !action.isEmpty, !waiting.isEmpty { waiting.insert(t("不需處理：", "Nothing to do for:"), at: 0) }
    // Up-to-date data can still be bad news, so say which accounts are used up or about to be.
    func span(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        return minutes >= 1440 ? t("\(minutes / 1440) 天", "\(minutes / 1440)d") : minutes >= 60 ? t("\(minutes / 60) 小時", "\(minutes / 60)h") : t("\(minutes) 分", "\(minutes)m")
    }
    let limits = pace.compactMap { account -> (out: Double, line: String)? in
        guard let id = account["id"] as? String, let label = current[id], let windows = account["windows"] as? [[String: Any]],
              let first = windows.filter({ $0["runsOutIn"] is NSNumber }).min(by: { ($0["runsOutIn"] as! NSNumber).doubleValue < ($1["runsOutIn"] as! NSNumber).doubleValue }) else { return nil }
        let out = (first["runsOutIn"] as! NSNumber).doubleValue, back = span((first["resetsIn"] as? NSNumber)?.doubleValue ?? 0)
        return (out, "• \(label)\(t("：", ": "))" + (out == 0 ? t("已用完，\(back)後恢復", "used up, back in \(back)") : t("\(span(out))後用完", "out in \(span(out))")))
    }.sorted { $0.out < $1.out }.map(\.line)
    let notes = (off.isEmpty ? [] : [([t("在 T3 Code 已停用，不再更新：", "Turned off in T3 Code, no longer updating:")] + off).joined(separator: "\n")]) + add
    let lists = [action, waiting, limits.isEmpty ? [] : [t("額度會提早用完：", "Running out early:")] + limits].filter { !$0.isEmpty }.map { $0.joined(separator: "\n") }
    if !action.isEmpty { return (t("\(action.count) 個帳號需要處理", action.count == 1 ? "1 account needs action" : "\(action.count) accounts need action"), (lists + notes).joined(separator: "\n\n"), true) }
    if !waiting.isEmpty { return (t("\(waiting.count) 個帳號還在等待更新", waiting.count == 1 ? "1 account is waiting for an update" : "\(waiting.count) accounts are waiting for an update"), (lists + notes).joined(separator: "\n\n"), false) }
    if !limits.isEmpty { return (t("\(limits.count) 個帳號會提早用完", limits.count == 1 ? "1 account runs out early" : "\(limits.count) accounts run out early"), ([limits.joined(separator: "\n"), t("其他資料都是最新的。", "Everything else is up to date.")] + notes).joined(separator: "\n\n"), false) }
    return (off.isEmpty ? t("所有帳號都是最新資料", "Every account is up to date") : off.count == accounts.count ? t("所有帳號都已停用", "Every account is turned off") : t("使用中的帳號都是最新資料", "Every active account is up to date"), ([t("每 30 秒自動同步。", "Syncs on its own every 30 seconds.")] + notes).joined(separator: "\n\n"), false)
}
/// What a click on a widget that is missing ComputAI's data says: install it, or start its dashboard.
func setupMessage(installed: Bool, english: Bool) -> (title: String, text: String, action: String) {
    func t(_ zh: String, _ en: String) -> String { english ? en : zh }
    return installed
        ? (t("啟動 ComputAI 儀表板", "Start the ComputAI dashboard"), t("在終端機執行以下指令，小工具約 30 秒後會更新：", "Run this in Terminal. The widgets update within about 30 seconds:") + "\n\n" + dashboardCommand, t("複製指令", "Copy Command"))
        : (t("安裝 ComputAI", "Get ComputAI"), t("花費與機器小工具的資料來自 ComputAI，這是另外安裝的選用工具。安裝後在終端機執行：", "The spend and machine widgets get their data from ComputAI, a separate optional tool. Once it is installed, run this in Terminal:") + "\n\n" + dashboardCommand, t("開啟下載頁", "Open Download Page"))
}
let dashboardCommand = "computai --web"
final class Delegate: NSObject, NSApplicationDelegate {
    var timer: Timer?
    var previous: Data?
    private var accounts: [[String: Any]]?
    private var pace: [[String: Any]] = []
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
        RunLoop.main.add(timer!, forMode: .common)   // keep syncing while an alert is open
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
            pace = object["pace"] as? [[String: Any]] ?? []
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
        WidgetCenter.shared.getCurrentConfigurations { result in
            let placed = (try? result.get())?.isEmpty == false
            DispatchQueue.main.async { self.showStatus(hasWidgets: placed) }
        }
        return true
    }
    /// t3quota://t3 from a widget whose next step is in T3 Code; t3quota://computai from one that ComputAI should be feeding.
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.host == "t3" }) {
            if let t3 = NSWorkspace.shared.urlForApplication(withBundleIdentifier: t3CodeID) { NSWorkspace.shared.open(t3) } else { showStatus(hasWidgets: true) }
            return
        }
        guard urls.contains(where: { $0.host == "computai" }) else { return }
        let installed = FileManager.default.isExecutableFile(atPath: NSHomeDirectory() + "/.local/bin/computai")
        let message = setupMessage(installed: installed, english: english)
        let alert = NSAlert()
        alert.messageText = message.title
        alert.informativeText = message.text
        alert.addButton(withTitle: message.action)
        alert.addButton(withTitle: english ? "Cancel" : "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if installed {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(dashboardCommand, forType: .string)
        } else { NSWorkspace.shared.open(URL(string: "https://github.com/Sean-Hawks/computai")!) }
    }
    private func showStatus(hasWidgets: Bool) {
        let message = statusMessage(accounts: accounts, pace: pace, hasWidgets: hasWidgets, english: english, now: Date())
        let t3 = NSWorkspace.shared.urlForApplication(withBundleIdentifier: t3CodeID)
        let alert = NSAlert()
        alert.messageText = message.title
        alert.informativeText = message.text
        let open = english ? "Open T3 Code" : "開啟 T3 Code", close = english ? "OK" : "好"
        // The default button is the one that helps: T3 Code when an account needs something, otherwise close.
        let buttons = t3 == nil ? [close] : message.needsAction ? [open, close] : [close, open]
        buttons.forEach { alert.addButton(withTitle: $0) }
        NSApp.activate(ignoringOtherApps: true)   // a background app's alert would open behind other windows
        let chosen = buttons[max(0, min(buttons.count - 1, alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue))]
        if chosen == open, let t3 { NSWorkspace.shared.open(t3) }
    }
}
let app = NSApplication.shared; let delegate = Delegate(); app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
