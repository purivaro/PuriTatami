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
    private let keeper = WindowKeeper()
    private var statusMenu: StatusMenu?
    private var subscriptions = Set<AnyCancellable>()
    /// คีย์ลัดชุดที่ลงทะเบียนอยู่ตอนนี้ (nil = ไม่ได้ลงทะเบียน) — กันลงทะเบียนซ้ำโดยไม่จำเป็น
    private var boundShortcuts: [TidyAction: Shortcut]?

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
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        Logger(subsystem: "com.purivaro.puritidy", category: "app").notice(
            "PuriTidy \(version, privacy: .public) เริ่มทำงาน · Accessibility \(AXIsProcessTrusted()) · คีย์ลัด \(self.hotkeys.count)/\(self.settings.shortcuts.count)")

        if !settings.onboarded || !AXIsProcessTrusted() { Windows.showOnboarding() }
    }

    /// เปิดแอปซ้ำจาก Finder / Launchpad ขณะที่ทำงานอยู่แล้ว = เปิดหน้าตั้งค่า
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Windows.showSettings()
        return false
    }

    /// ให้สคริปต์หรือแอปอื่นสั่งได้: `puritidy://leftHalf` จัดหน้าต่างที่ใช้งานอยู่
    /// `puritidy://leftHalf?pid=1234` จัดหน้าต่างของแอปนั้นโดยไม่ต้องอยู่หน้าสุด
    /// `puritidy://snapshot` จำตำแหน่งหน้าต่างทั้งหมดเดี๋ยวนี้ · `puritidy://restoreAll` จัดคืนตามที่จำไว้
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "puritidy" {
            switch url.host ?? "" {
            // ทดลองย้ายหน้าต่างข้าม Desktop (ดู SpaceMover): xSwitch?dir=right · xCarry?pid=N&dir=right[&hold=0.9&nudge=6&fn=1]
            case "xSwitch", "xCarry":
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
                let right = value("dir") != "left", fn = value("fn") == "1"
                if url.host == "xSwitch" {
                    SpaceMover.switchDesktop(right: right, fn: fn)
                } else if let pid = value("pid").flatMap({ pid_t($0) }), let window = AXWindow.all(pid: pid).first {
                    SpaceMover.carry(window, right: right, fn: fn, hold: value("hold").flatMap(Double.init) ?? 0.9,
                                     nudge: value("nudge").flatMap(Double.init).map { CGFloat($0) } ?? 6)
                } else {
                    NSSound.beep()
                }
            case "snapshot": keeper.capture("สั่งผ่าน URL")
            case "restoreAll": keeper.restore()
            // ชุดที่บันทึกไว้ ระบุด้วยชื่อ: puritidy://saveLayout?name=งาน (บันทึก/ทับ) · layout?name=งาน (เรียกคืน) · deleteLayout?name=งาน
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
        let wanted = settings.paused || settings.recording || frontIsIgnored ? nil : settings.shortcuts
        if wanted != boundShortcuts {
            boundShortcuts = wanted
            hotkeys.set((wanted ?? [:]).map { action, shortcut in
                (shortcut, { [mover] in mover.perform(action) })
            })
        }
        drag.isEnabled = settings.dragEnabled && !settings.paused
        keeper.isEnabled = settings.keepWindows && !settings.paused
        statusMenu?.refreshIcon()
    }
}

/// หน้าต่างของแอปเอง (แอปนี้ไม่มีไอคอนใน Dock จึงต้องดึงตัวเองขึ้นมาหน้าสุดเองตอนเปิดหน้าต่าง)
enum Windows {
    private static var settings: NSWindow?
    private static var onboarding: NSWindow?

    static func showSettings(tab: SettingsNav.Tab? = nil) {
        if let tab { SettingsNav.shared.tab = tab }
        if settings == nil { settings = make(title: "ตั้งค่า PuriTidy", SettingsView()) }
        present(settings)
    }

    static func showOnboarding() {
        if onboarding == nil {
            onboarding = make(title: "PuriTidy", OnboardingView {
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
