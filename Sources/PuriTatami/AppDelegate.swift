import AppKit
import Combine
import OSLog
import SwiftUI
import TidyCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings.shared
    private let mover = WindowMover()
    private let hotkeys = HotkeyCenter()
    private lazy var drag = DragSnapper(mover: mover)
    private let keeper = WindowKeeper.shared
    private var statusMenu: StatusMenu?
    private var subscriptions = Set<AnyCancellable>()
    /// คีย์ลัดชุดที่ลงทะเบียนอยู่ตอนนี้ (nil = ไม่ได้ลงทะเบียน) — กันลงทะเบียนซ้ำโดยไม่จำเป็น
    private var boundShortcuts: [ShortcutTarget: Shortcut]?

    func applicationDidFinishLaunching(_ notification: Notification) {
        mover.onPermissionNeeded = { Windows.showOnboarding() }
        statusMenu = StatusMenu { [mover] action in mover.perform(action) }

        // objectWillChange มาก่อนค่าจะเปลี่ยน จึงรอรอบถัดไปของ run loop ค่อยอ่านค่าใหม่
        settings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.apply() }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] _ in self?.apply() }
            .store(in: &subscriptions)
        apply()
        // บรรทัดเดียวที่บอกได้ว่ารุ่นที่รันอยู่ได้สิทธิ์และคีย์ลัดครบหรือไม่ (ดูด้วย log show --predicate 'subsystem == "com.purivaro.puritidy"')
        Logger(subsystem: "com.purivaro.puritidy", category: "app").notice(
            "Puri Tatami \(AppVersion.text, privacy: .public) เริ่มทำงาน · Accessibility \(AXIsProcessTrusted()) · คีย์ลัด \(self.hotkeys.count)/\(self.settings.allShortcuts.count)")

        if !settings.onboarded || !AXIsProcessTrusted() { Windows.showOnboarding() }
    }

    /// เปิดแอปซ้ำจาก Finder / Launchpad ขณะที่ทำงานอยู่แล้ว = เปิดหน้าตั้งค่า
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Windows.showSettings()
        return false
    }

    /// ให้สคริปต์หรือแอปอื่นสั่งได้: `puritatami://leftHalf` จัดหน้าต่างที่ใช้งานอยู่
    /// `puritatami://leftHalf?pid=1234` จัดหน้าต่างของแอปนั้นโดยไม่ต้องอยู่หน้าสุด
    /// `puritatami://snapshot` จำตำแหน่งหน้าต่างทั้งหมดเดี๋ยวนี้ · `puritatami://restoreAll` จัดคืนตามที่จำไว้
    /// `puritatami://moveToDesktop?pid=N&desktop=2` พาหน้าต่างหน้าสุดของแอปนั้นไป Desktop ที่ 2 ของจอที่มันอยู่
    /// `puritatami://showDesktop?desktop=1[&display=2]` เลื่อนจอ (ลำดับจากซ้าย · ไม่ใส่ = จอที่เมาส์อยู่) ไป Desktop นั้น
    /// `puritatami://releaseKeys` บอกระบบว่าปุ่ม ⌃ / fn ถูกปล่อยแล้ว (เผื่อธงจากคีย์ลัดที่จำลองค้าง)
    /// `puritatami://launchAtLogin?on=1` เปิดแอปเองเมื่อเข้าสู่ระบบ (`on=0` = เลิก) — ตัวเดียวกับสวิตช์ในหน้าตั้งค่า ผลเขียนลง log
    /// `puritatami://probeDesktops` เขียนลง log ว่าหน้าต่างไหนอยู่ Desktop ไหน และจับแถบชื่อได้ตรงไหน (อ่านอย่างเดียว)
    func application(_ application: NSApplication, open urls: [URL]) {
        // puritatami:// = ชื่อเดิมของแอป ยังรับไว้ให้สคริปต์เก่าใช้ได้
        for url in urls where ["puritatami", "puritidy"].contains(url.scheme ?? "") {
            switch url.host ?? "" {
            case "probeDesktops": SpaceMover.probe()
            case "releaseKeys": SpaceMover.releaseModifiers()
            case "moveToDesktop", "showDesktop":
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                func number(_ name: String) -> Int? { query.first { $0.name == name }?.value.flatMap { Int($0) } }
                if url.host == "showDesktop", let desktop = number("desktop") {
                    keeper.show(desktop: desktop, display: number("display"))
                } else if let pid = number("pid"), let desktop = number("desktop") {
                    keeper.send(pid: pid_t(pid), toDesktop: desktop)
                } else {
                    NSSound.beep()
                }
            case "launchAtLogin":
                let on = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "on" }?.value
                guard let on, ["0", "1"].contains(on) else { NSSound.beep(); continue }
                let error = LaunchAtLogin.set(on == "1")
                Logger(subsystem: "com.purivaro.puritidy", category: "app").notice(
                    "เปิดเมื่อเข้าสู่ระบบ: \(LaunchAtLogin.isOn ? "เปิด" : "ปิด", privacy: .public)\(error.map { " · ตั้งไม่สำเร็จ: \($0)" } ?? "", privacy: .public)")
            case "snapshot": keeper.capture("สั่งผ่าน URL")
            case "restoreAll": keeper.restore()
            // ชุดที่บันทึกไว้ ระบุด้วยชื่อ: puritatami://saveLayout?name=งาน (บันทึก/ทับ) · layout?name=งาน (เรียกคืน) · deleteLayout?name=งาน
            case "saveLayout", "layout", "deleteLayout":
                let layouts = LayoutStore.shared
                guard let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "name" })?.value, !name.isEmpty else { continue }
                let existing = layouts.items.first { $0.name == name }
                switch (url.host, existing) {
                case ("saveLayout", let existing?): layouts.overwrite(existing.id)
                case ("saveLayout", nil): layouts.saveCurrent(name: name)
                case ("layout", let existing?): layouts.restore(existing)
                case ("deleteLayout", let existing?): layouts.delete(existing.id)
                default: NSSound.beep()
                }
            case let name:
                guard let action = TidyAction(rawValue: name) else { continue }
                let pid = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first { $0.name == "pid" }?.value.flatMap { pid_t($0) }
                if let pid {
                    // ระบุแอปมาแล้วต้องเป็นแอปนั้นเท่านั้น หาไม่เจอห้ามไปจัดหน้าต่างอื่นแทน
                    guard let window = AXWindow.focused(pid: pid) else { continue }
                    mover.perform(action, on: window)
                } else {
                    mover.perform(action)
                }
            }
        }
    }

    private func apply() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let frontIsIgnored = front.map(settings.ignored.contains) ?? false
        // แอปที่ยกเว้นอยู่หน้าสุด = ปล่อยคีย์ลัดทั้งหมด ให้ปุ่มเดียวกันไปถึงแอปนั้นตามปกติ
        let wanted = settings.paused || settings.recording || frontIsIgnored ? nil : settings.allShortcuts
        if wanted != boundShortcuts {
            boundShortcuts = wanted
            hotkeys.set((wanted ?? [:]).map { target, shortcut in
                (shortcut, { [weak self] in self?.run(target) })
            })
        }
        drag.isEnabled = settings.dragEnabled && !settings.paused
        keeper.isEnabled = settings.keepWindows && !settings.paused
        statusMenu?.refreshIcon()
    }

    /// ผู้ใช้กดคีย์ลัด
    private func run(_ target: ShortcutTarget) {
        switch target {
        case .action(let action):
            mover.perform(action)
        case .layout(let id):
            guard let layout = LayoutStore.shared.items.first(where: { $0.id == id }) else { return }
            guard let outcome = LayoutStore.shared.restore(layout) else { return Windows.showOnboarding() }
            // จัดไม่ครบ: เตือนด้วยเสียงพอ ไม่เปิดหน้าตั้งค่าแบบตอนสั่งจากเมนู เพราะจะบังและแย่งโฟกัสจากงานที่เพิ่งจัดเสร็จ
            if !outcome.isComplete { NSSound.beep() }
        }
    }
}

/// หน้าต่างของแอปเอง (แอปนี้ไม่มีไอคอนใน Dock จึงต้องดึงตัวเองขึ้นมาหน้าสุดเองตอนเปิดหน้าต่าง)
enum Windows {
    private static var settings: NSWindow?
    private static var onboarding: NSWindow?

    static func showSettings(tab: SettingsNav.Tab? = nil) {
        if let tab { SettingsNav.shared.tab = tab }
        if settings == nil { settings = make(title: "ตั้งค่า Puri Tatami", SettingsView()) }
        present(settings)
    }

    static func showOnboarding() {
        if onboarding == nil {
            onboarding = make(title: "Puri Tatami", OnboardingView {
                Settings.shared.onboarded = true
                onboarding?.close()
            })
        }
        present(onboarding)
    }

    private static func make(title: String, _ view: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private static func present(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
