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

    /// `puritidy://leftHalf` — ให้สคริปต์หรือแอปอื่นสั่งจัดหน้าต่างได้
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "puritidy" {
            if let action = TidyAction(rawValue: url.host ?? "") { mover.perform(action) }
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
        statusMenu?.refreshIcon()
    }
}

/// หน้าต่างของแอปเอง (แอปนี้ไม่มีไอคอนใน Dock จึงต้องดึงตัวเองขึ้นมาหน้าสุดเองตอนเปิดหน้าต่าง)
enum Windows {
    private static var settings: NSWindow?
    private static var onboarding: NSWindow?

    static func showSettings() {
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
