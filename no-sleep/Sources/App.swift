// DS NotSleep («Не спать») — программа строки меню на DStudioKit: одна кнопка, и Mac работает с закрытой крышкой.
// Можно на время (1/3/8 ч) или пока не выключите. Ниже заданного заряда батареи выключается сама.
// Включили не мы (например, «Помощник DStudio»)? Тогда при выходе сон не трогаем — возвращаем только то, что включали сами.
import AppKit
import SwiftUI

let SYMBOL = "moon.zzz.fill"
let TAGLINE = "app.tagline"
let FEED = "https://dstudio.com.ua/soft/ds-notsleep/latest.json"

@main
final class AppDelegate: NSObject, NSApplicationDelegate, KitMenuBarOwner {
    var menuBar: MenuBarController?
    var sleep: SleepController!

    static func main() {
        let app = NSApplication.shared
        let name = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? L("app.name")
        if MainActor.assumeIsolated({ kitHandleCLI(symbol: SYMBOL, name: name, tagline: TAGLINE) }) { return }
        let d = AppDelegate()
        app.delegate = d
        app.run()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        // в режиме проверки (DSKIT_TEST=1) — ВСЕГДА мнимая система: настоящий сон Mac владельца не трогаем,
        // даже если забыли NOSLEEP_FAKE (06.12 снимки без него выключили владельцу disablesleep через его правило sudo)
        let env = ProcessInfo.processInfo.environment
        let fake = env["NOSLEEP_FAKE"] == "1" || env["DSKIT_TEST"] == "1"
        let power: PowerBackend = fake ? FakePower() : RealPower()
        var cfg = KitConfig(tagline: TAGLINE, symbol: SYMBOL, updateFeed: FEED)
        cfg.features = [("laptopcomputer", "feat.lid"),
                        ("timer", "feat.timer"),
                        ("battery.25", "feat.battery")]
        cfg.permissions = [Permission(id: "admin", title: "perm.admin",
                                      why: "perm.admin.why",
                                      symbol: "key.fill", check: { power.hasRule() }, request: { _ = power.installRule() })]
        sleep = SleepController(power: power)
        cfg.generalPane = { [sleep] in AnyView(SleepSettings(c: sleep!)) }
        cfg.onboardingFinish = { AnyView(Text(L("finish.hint"))
            .font(.system(size: 14)).foregroundStyle(DS.dim).multilineTextAlignment(.center)) }
        cfg.onUninstall = { [sleep] in sleep!.uninstallCleanup() }
        cfg.stateDump = { [sleep] in sleep!.state() }
        Kit.start(cfg)
        sleep.start()
        menuBar = MenuBarController(icon: sleep.icon, tooltip: self.sleep.tooltip) { [sleep] in SleepPanel(c: sleep!) }
        sleep.onChange = { [weak self] in guard let s = self?.sleep else { return }; self?.menuBar?.setIcon(s.icon, tooltip: s.tooltip) }
        let h = Kit.shared.hooks
        h.on("toggle") { [sleep] _ in sleep!.toggle() }
        h.on("on") { [sleep] _ in sleep!.set(true) }
        h.on("off") { [sleep] _ in sleep!.set(false) }
        h.on("for") { [sleep] a in sleep!.duration = Double(a.first ?? "0") ?? 0 }
        h.on("selftest") { [sleep] a in sleep!.selfTest(out: a.first ?? NSTemporaryDirectory() + "nosleep-selftest.json") }
        h.on("fake") { [sleep] a in sleep!.fake(a) }
    }

    func applicationWillTerminate(_ n: Notification) { sleep.stop() }
}

@MainActor
final class SleepController: ObservableObject {
    let power: PowerBackend
    @Published private(set) var active = false
    @Published var lastError: String?
    var onChange: () -> Void = {}
    private var lidWasClosed = false
    private var timers: [Timer] = []

    init(power: PowerBackend) { self.power = power }
    var d: UserDefaults { Kit.shared.defaults }

    // MARK: настройки
    var batteryGuard: Bool { get { d.object(forKey: "sleep.batteryGuard") as? Bool ?? true } set { d.set(newValue, forKey: "sleep.batteryGuard"); objectWillChange.send() } }
    var batteryLimit: Int { get { d.object(forKey: "sleep.batteryLimit") as? Int ?? 20 } set { d.set(newValue, forKey: "sleep.batteryLimit"); objectWillChange.send() } }
    var darkenOnLid: Bool { get { d.object(forKey: "sleep.darken") as? Bool ?? true } set { d.set(newValue, forKey: "sleep.darken"); objectWillChange.send() } }
    /// на сколько часов включать (0 — пока не выключу)
    var duration: Double { get { d.double(forKey: "sleep.duration") } set { d.set(newValue, forKey: "sleep.duration"); objectWillChange.send() } }
    /// включали ли мы (только тогда выключаем при выходе)
    var weEnabled: Bool { get { d.bool(forKey: "sleep.weEnabled") } set { d.set(newValue, forKey: "sleep.weEnabled") } }
    var since: Date? { (d.object(forKey: "sleep.since") as? Double).map { Date(timeIntervalSince1970: $0) } }
    var until: Date? { (d.object(forKey: "sleep.until") as? Double).map { Date(timeIntervalSince1970: $0) } }

    var icon: NSImage { LogoArt.menuIcon(symbol: active ? "sun.max.fill" : "moon.zzz") }
    var tooltip: String { active ? L("tip.on") : L("tip.off") }

    func start() {
        refresh()
        timers.append(Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } })
        // крышку проверяем часто: экран должен погаснуть сразу, а не через полминуты
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if self?.active == true { self?.darkenIfLidClosed() } }
        })
    }

    /// вышли из программы — Mac снова засыпает, но только если включали мы
    func stop() {
        guard weEnabled else { return }
        if power.sleepDisabled() { _ = power.setSleepDisabled(false) }
        if !Kit.shared.uninstalling { weEnabled = false }
    }

    func refresh() {
        guard !Kit.shared.uninstalling else { return }
        let was = active
        active = power.sleepDisabled()
        if active, d.object(forKey: "sleep.since") == nil { d.set(Date().timeIntervalSince1970, forKey: "sleep.since") }
        if !active { d.removeObject(forKey: "sleep.since"); d.removeObject(forKey: "sleep.until"); weEnabled = false }
        if was != active { onChange() }
    }

    func tick() {
        refresh()
        guard active else { return }
        if let u = until, Date() >= u {
            set(false); notify(Kit.shared.name, L("note.timeup")); return
        }
        guard batteryGuard else { return }
        let b = power.battery()
        if b.onBattery, let p = b.percent, p <= batteryLimit {
            set(false)
            notify(Kit.shared.name, L("note.battery", "\(p)"))
        }
    }

    /// Закрыли крышку в режиме «не спать» — погасить экран. С внешним монитором не трогаем: человек работает на нём.
    func darkenIfLidClosed() {
        guard darkenOnLid else { return }
        let closed = power.lidClosed()
        defer { lidWasClosed = closed }
        guard closed else { return }
        let ds = power.displays()
        guard !ds.external, !lidWasClosed || !ds.builtinAsleep else { return }
        power.displaySleepNow()
    }

    func toggle() { set(!power.sleepDisabled()) }

    /// Включить/выключить. Без правила sudo — один раз системное окно с паролем.
    func set(_ on: Bool) {
        lastError = nil
        var ok = power.setSleepDisabled(on)
        if !ok && !Kit.shared.isTest && power.installRule() { ok = power.setSleepDisabled(on) }
        Kit.shared.permissions.refresh()
        if !ok {
            lastError = L("err.noadmin")
        } else if on {
            weEnabled = true
            d.set(Date().timeIntervalSince1970, forKey: "sleep.since")
            if duration > 0 { d.set(Date().addingTimeInterval(duration * 3600).timeIntervalSince1970, forKey: "sleep.until") } else { d.removeObject(forKey: "sleep.until") }
        }
        refresh()
        objectWillChange.send()
    }

    func statusLine(now: Date = Date()) -> String {
        guard active, let s = since else { return L("status.off") }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        var t = L("status.since", "\(f.string(from: s))") + span(now.timeIntervalSince(s))
        if let u = until { t += L("status.until", "\(f.string(from: u))") }
        if !weEnabled { t += L("status.other") }
        return t
    }
    func span(_ sec: TimeInterval) -> String { let m = Int(sec / 60); return m < 60 ? L("span.min", "\(m)") : L("span.hmin", "\(m / 60)", "\(m % 60)") }

    /// при удалении программы: снять запрет сна (если наш) и убрать своё правило sudo
    func uninstallCleanup() -> Bool {
        if weEnabled && power.sleepDisabled() { _ = power.setSleepDisabled(false) }
        if power.ownRuleInstalled() && !power.removeRule() {
            let a = NSAlert()
            a.messageText = L("uninst.rule.title")
            a.informativeText = L("uninst.rule.text", "\(SUDOERS_FILE)")
            a.addButton(withTitle: L("gen.uninstall")); a.addButton(withTitle: L("common.cancel"))
            return a.runModal() == .alertFirstButtonReturn
        }
        return true
    }

    func state() -> [String: Any] {
        let b = power.battery()
        return ["sleepDisabled": active, "weEnabled": weEnabled, "batteryGuard": batteryGuard, "batteryLimit": batteryLimit,
                "darkenOnLid": darkenOnLid, "duration": duration, "until": until?.timeIntervalSince1970 ?? 0,
                "onBattery": b.onBattery, "batteryPercent": b.percent ?? -1, "lidClosed": power.lidClosed(),
                "rule": power.hasRule(), "ownRule": power.ownRuleInstalled(), "backend": power is FakePower ? "fake" : "real",
                "darkenCount": (power as? FakePower)?.darkenCount ?? -1, "status": statusLine()]
    }

    /// хуки `fake rule|battery <pct> <bat|ac>|lid <0|1>|external <0|1>|other` — только для FakePower
    func fake(_ a: [String]) {
        guard let f = power as? FakePower, let k = a.first else { return }
        switch k {
        case "reset":
            f.disabled = false; f.rule = false; f.ownRule = false; f.onBattery = false; f.percent = 80; f.lid = false; f.external = false
            lastError = nil; weEnabled = false; duration = 0
        case "rule": f.rule = true; f.ownRule = true
        case "norule": f.rule = false; f.ownRule = false
        case "battery": f.percent = Int(a.count > 1 ? a[1] : "80"); f.onBattery = a.count > 2 && a[2] == "bat"
        case "lid": f.lid = a.count > 1 && a[1] == "1"; if !f.lid { f.builtinAsleep = false }
        case "external": f.external = a.count > 1 && a[1] == "1"
        case "other": f.disabled = true          // включил кто-то другой
        case "since": d.set(Date().addingTimeInterval(-(Double(a.count > 1 ? a[1] : "0") ?? 0) * 60).timeIntervalSince1970, forKey: "sleep.since")
        default: break
        }
        Kit.shared.permissions.refresh()
        refresh(); objectWillChange.send()
    }

    // MARK: самопроверка (на мнимой системе — реальный сон Mac не трогаем)
    func selfTest(out: String) {
        var r: [String: Any] = [:]
        var ok = true
        func check(_ n: String, _ v: Bool, _ note: String = "") { r[n] = v ? "ok" : "FAIL \(note)"; if !v { ok = false } }
        let real = RealPower()
        // только чтение настоящей системы
        _ = real.sleepDisabled()
        let rb = real.battery()
        check("real_battery_parsed", rb.percent != nil, "\(rb)")
        r["real_sleepDisabled"] = real.sleepDisabled()
        r["real_rule"] = real.hasRule()
        r["real_lidClosed"] = real.lidClosed()
        guard let f = power as? FakePower else {
            r["ALL"] = "only-real (запустите с NOSLEEP_FAKE=1 для полной проверки)"; write(r, out); return  // i18n-ignore: отчёт проверки
        }
        let saved = (duration, batteryGuard, batteryLimit, darkenOnLid)
        defer { duration = saved.0; batteryGuard = saved.1; batteryLimit = saved.2; darkenOnLid = saved.3 }
        // 1. без правила включить нельзя — понятная ошибка
        f.rule = false; f.disabled = false; refresh()
        set(true)
        check("no_rule_error", !active && lastError != nil)
        // 2. с правилом — включается, запоминаем, что включали мы
        f.rule = true; duration = 0
        set(true)
        check("enable", active && f.disabled && weEnabled && since != nil && until == nil)
        // 3. выключение
        set(false)
        check("disable", !active && !f.disabled && !weEnabled)
        // 4. на время: истекло — выключается само
        duration = 1; set(true)
        check("timed_until", until != nil && abs(until!.timeIntervalSinceNow - 3600) < 5)
        d.set(Date().addingTimeInterval(-1).timeIntervalSince1970, forKey: "sleep.until")
        tick()
        check("timed_expired", !active)
        // 5. батарея ниже порога — выключается; от сети — нет
        duration = 0; batteryGuard = true; batteryLimit = 20
        set(true); f.onBattery = false; f.percent = 10; tick()
        check("battery_ac_keeps", active)
        f.onBattery = true; f.percent = 15; tick()
        check("battery_low_off", !active)
        f.percent = 80; f.onBattery = false
        // 6. крышка закрыта, внешнего монитора нет — экран гаснет; с внешним — нет
        set(true); darkenOnLid = true
        f.lid = false; f.builtinAsleep = false; darkenIfLidClosed()
        let before = f.darkenCount
        f.lid = true; darkenIfLidClosed()
        check("lid_darken", f.darkenCount == before + 1)
        f.lid = false; f.builtinAsleep = false; darkenIfLidClosed()
        f.external = true; f.lid = true; darkenIfLidClosed()
        check("lid_external_skip", f.darkenCount == before + 1)
        f.external = false; f.lid = false; f.builtinAsleep = false; darkenIfLidClosed()
        // 7. выход: включали мы — возвращаем сон
        stop()
        check("quit_restores_own", !f.disabled)
        // 8. включил кто-то другой (Помощник) — при выходе не трогаем
        f.disabled = true; refresh()
        check("other_detected", active && !weEnabled)
        stop()
        check("quit_keeps_others", f.disabled)
        f.disabled = false; refresh()
        r["ALL"] = ok ? "ok" : "FAIL"
        write(r, out)
    }
    private func write(_ r: [String: Any], _ out: String) {
        if let data = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: URL(fileURLWithPath: out)) }
    }
}

// MARK: интерфейс

struct SleepPanel: View {
    @ObservedObject var c: SleepController
    @ObservedObject var perms: PermissionCenter = Kit.shared.permissions
    @EnvironmentObject var kit: Kit
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(c.active ? DS.accent : DS.text.opacity(0.08)).frame(width: 46, height: 46)
                    Image(systemName: c.active ? "sun.max.fill" : "moon.zzz.fill").font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(c.active ? DS.onAccent : DS.dim)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.active ? L("panel.on") : L("tip.off")).font(.system(size: 15, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    Text(c.statusLine()).font(DS.small).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .card(padding: 12, selected: c.active)
            if c.active {
                SecondaryButton(title: L("panel.stop"), symbol: "stop.fill") { c.set(false) }
                    .frame(maxWidth: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("panel.howlong")).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(DS.faint)
                    ChoiceButtons(options: [(0.0, L("dur.none"), ""), (1.0, L("dur.1"), ""), (3.0, L("dur.3"), ""), (8.0, L("dur.8"), "")],
                                  selection: Binding(get: { c.duration }, set: { c.duration = $0 }), fill: true)
                }
                PrimaryButton(title: L("panel.go"), symbol: "sun.max.fill", wide: true) { c.set(true) }
            }
            if let e = c.lastError { Notice(text: e, symbol: "exclamationmark.triangle.fill", color: DS.red) }
            else if !perms.isGranted("admin") && !c.active {
                Text(L("panel.firsttime")).font(DS.small).foregroundStyle(DS.faint)
            }
            let b = c.power.battery()
            if let p = b.percent {
                HStack(spacing: 6) {
                    Image(systemName: b.onBattery ? "battery.50" : "powerplug").foregroundStyle(DS.faint)
                    Text(b.onBattery ? L("power.battery", "\(p)") : L("power.ac", "\(p)")).font(DS.small).foregroundStyle(DS.dim)
                    Spacer()
                    if c.batteryGuard { Text(L("power.guard", "\(c.batteryLimit)")).font(DS.caption).foregroundStyle(DS.faint) }
                }
                .padding(.horizontal, 2)
            }
        }
    }
}

struct SleepSettings: View {
    @ObservedObject var c: SleepController
    var body: some View {
        SettingsGroup(L("set.group")) {
            SettingsRow("battery.25", L("set.battery"), detail: L("set.battery.detail")) {
                HStack(spacing: 10) {
                    if c.batteryGuard {
                        ChoiceButtons(options: [(10, "10%", "battery.0"), (20, "20%", "battery.25"), (30, "30%", "battery.50")],
                                      selection: Binding(get: { c.batteryLimit }, set: { c.batteryLimit = $0 }))
                    }
                    KitToggle(isOn: Binding(get: { c.batteryGuard }, set: { c.batteryGuard = $0 }))
                }
            }
            SettingsRow("laptopcomputer", L("set.lid"), detail: L("set.lid.detail"), divider: false) {
                KitToggle(isOn: Binding(get: { c.darkenOnLid }, set: { c.darkenOnLid = $0 }))
            }
        }
    }
}
