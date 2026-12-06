// Сон Mac: `pmset -a disablesleep 1/0` (код из «Помощника DStudio», NoSleepModule.swift, и AUTOMATIZATIONS/NoSleep, 06.12.2026).
// Пароль администратора — один раз системным окном; правило /etc/sudoers.d/dstudio-nosleep разрешает без пароля
// ровно две команды: `pmset -a disablesleep 0` и `… 1`. Своё имя файла — чтобы не задеть правило Помощника
// (/etc/sudoers.d/nosleep). В имени нет точки: sudo пропускает файлы с точкой.
// Кришка: при запрете сна macOS оставляет встроенный экран включённым и под закрытой крышкой — гасим его сами.
import AppKit
import IOKit

let SUDOERS_FILE = "/etc/sudoers.d/dstudio-nosleep"

/// Доступ к системе. В проверках (NOSLEEP_FAKE=1) — FakePower: ничего в системе не меняем.
protocol PowerBackend: AnyObject {
    func sleepDisabled() -> Bool
    /// true — получилось (без пароля, по правилу)
    func setSleepDisabled(_ on: Bool) -> Bool
    /// (от батареи?, процент)
    func battery() -> (onBattery: Bool, percent: Int?)
    func lidClosed() -> Bool
    func displays() -> (external: Bool, builtinAsleep: Bool)
    func displaySleepNow()
    /// можно ли менять сон без пароля (есть правило — наше или «Помощника»)
    func hasRule() -> Bool
    func ownRuleInstalled() -> Bool
    func installRule() -> Bool
    func removeRule() -> Bool
}

final class RealPower: PowerBackend {
    func sleepDisabled() -> Bool {
        let (_, s) = run("/usr/bin/pmset", ["-g"])
        return s.split(separator: "\n").contains { $0.contains("SleepDisabled") && $0.trimmingCharacters(in: .whitespaces).hasSuffix("1") }
    }
    func setSleepDisabled(_ on: Bool) -> Bool {
        run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", on ? "1" : "0"]).0 == 0
    }
    func battery() -> (onBattery: Bool, percent: Int?) {
        let (_, s) = run("/usr/bin/pmset", ["-g", "batt"])
        let pct = s.range(of: #"(\d+)%"#, options: .regularExpression).flatMap { Int(s[$0].dropLast()) }
        return (s.contains("'Battery Power'"), pct)
    }
    /// IOPMrootDomain → AppleClamshellState
    func lidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let v = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (v as? Bool) ?? false
    }
    func displays() -> (external: Bool, builtinAsleep: Bool) {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        var external = false, asleep = true
        for id in ids.prefix(Int(n)) {
            if CGDisplayIsBuiltin(id) != 0 { asleep = asleep && CGDisplayIsAsleep(id) != 0 } else { external = true }
        }
        return (external, asleep)
    }
    func displaySleepNow() { run("/usr/bin/pmset", ["displaysleepnow"]) }
    /// `sudo -n -l <команда>` — только спрашивает, разрешено ли, ничего не выполняет
    func hasRule() -> Bool {
        run("/usr/bin/sudo", ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "1"], timeout: 5).0 == 0
            && run("/usr/bin/sudo", ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "0"], timeout: 5).0 == 0
    }
    func ownRuleInstalled() -> Bool { FileManager.default.fileExists(atPath: SUDOERS_FILE) }
    /// Правило проверяется visudo перед установкой. Системное окно с паролем — один раз.
    func installRule() -> Bool {
        let rule = "\(NSUserName()) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n"
        let tmp = NSTemporaryDirectory() + "dstudio-nosleep.sudoers"
        do { try rule.write(toFile: tmp, atomically: true, encoding: .utf8) } catch { return false }
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        let sh = "/usr/sbin/visudo -cf '\(tmp)' && /usr/bin/install -m 0440 -o root -g wheel '\(tmp)' '\(SUDOERS_FILE)'"
        return admin(sh, prompt: L("admin.install", "\(APP_DISPLAY_NAME)"))
    }
    func removeRule() -> Bool {
        guard ownRuleInstalled() else { return true }
        return admin("/bin/rm -f '\(SUDOERS_FILE)'", prompt: L("admin.remove", "\(APP_DISPLAY_NAME)"))
    }
    private func admin(_ sh: String, prompt: String) -> Bool {
        let script = "do shell script \"\(sh)\" with prompt \"\(prompt)\" with administrator privileges"
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        return err == nil
    }
}

/// Мнимая система для проверок: состояние в памяти, управляется хуками `fake …`
final class FakePower: PowerBackend {
    var disabled = false, rule = false, ownRule = false
    var onBattery = false, percent: Int? = 80
    var lid = false, external = false, builtinAsleep = false
    var darkenCount = 0
    func sleepDisabled() -> Bool { disabled }
    func setSleepDisabled(_ on: Bool) -> Bool { guard rule else { return false }; disabled = on; return true }
    func battery() -> (onBattery: Bool, percent: Int?) { (onBattery, percent) }
    func lidClosed() -> Bool { lid }
    func displays() -> (external: Bool, builtinAsleep: Bool) { (external, builtinAsleep) }
    func displaySleepNow() { darkenCount += 1; builtinAsleep = true }
    func hasRule() -> Bool { rule }
    func ownRuleInstalled() -> Bool { ownRule }
    func installRule() -> Bool { rule = true; ownRule = true; return true }
    func removeRule() -> Bool { ownRule = false; rule = false; return true }
}

let APP_DISPLAY_NAME = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? L("app.name")
