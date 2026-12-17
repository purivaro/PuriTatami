import AppKit
import SwiftUI
import XCTest
@testable import PuriTidy
import TidyCore

/// วาดหน้าจอของแอปลงไฟล์ PNG เพื่อเปิดดูการจัดวางและข้อความ (ไม่ต้องใช้สิทธิ์ Screen Recording)
///   SNAPSHOT_DIR="$PWD/screenshots" swift test --filter ScreenTests
final class ScreenTests: XCTestCase {
    private func snapshot(_ view: some View, _ name: String, size: CGSize? = nil, dark: Bool = false) throws {
        guard let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else {
            throw XCTSkip("ตั้ง SNAPSHOT_DIR เพื่อวาดภาพหน้าจอ")
        }
        _ = NSApplication.shared
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size ?? host.fittingSize),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))

        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name)\(dark ? "-dark" : "").png")
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }

    private let tab = CGSize(width: 540, height: 560)

    func testOnboarding() throws {
        try snapshot(OnboardingView {}, "01-onboarding")
        try snapshot(OnboardingView {}, "01-onboarding", dark: true)
    }

    func testGeneralTab() throws {
        try snapshot(GeneralTab(), "02-settings-general", size: tab)
    }

    func testShortcutsTab() throws {
        try snapshot(ShortcutsTab(), "03-settings-shortcuts", size: CGSize(width: 540, height: 1180))
        try snapshot(ShortcutsTab(), "03-settings-shortcuts", size: tab, dark: true)
    }

    func testIgnoredTab() throws {
        Settings.shared.ignored = []
        try snapshot(IgnoredTab(), "04-settings-ignored-empty", size: tab)
        Settings.shared.ignored = ["com.apple.Safari", "com.apple.Terminal", "com.example.gone"]
        defer { Settings.shared.ignored = [] }
        try snapshot(IgnoredTab(), "05-settings-ignored", size: tab)
    }

    /// กติกาเก็บ/ทิ้งภาพที่ตัวจำตำแหน่งอ่านมา
    func testKeeperKeepsOrDropsCapture() {
        let two = "0,0,3440x1440 3440,214,1920x1080", one = "0,0,1920x1080"
        func keeps(_ after: String, trusted: Bool, changed: Bool = false, before: String = two) -> Bool {
            WindowKeeper.keeps(before: before, after: after, trusted: trusted, displaysChanged: changed)
        }
        XCTAssertTrue(keeps(two, trusted: false))
        XCTAssertTrue(keeps(two, trusted: true))
        // จอพักจริง: รายการจอว่างระหว่างอ่าน — ภาพก่อนจอพักต้องเก็บ ภาพตามรอบปกติทิ้ง
        XCTAssertTrue(keeps("", trusted: true))
        XCTAssertFalse(keeps("", trusted: false))
        // เหลือจอเดียว = ระบบอาจย้ายหน้าต่างไปกองแล้ว ทิ้งแม้เป็นภาพก่อนจอพัก
        XCTAssertFalse(keeps(one, trusted: true))
        XCTAssertFalse(keeps(one, trusted: false))
        // ระบบแจ้งว่าจอเปลี่ยนไปแล้วระหว่างอ่าน
        XCTAssertFalse(keeps(two, trusted: true, changed: true))
        XCTAssertFalse(keeps("", trusted: true, changed: true))
        // เริ่มอ่านตอนไม่มีจอ: ไม่มีการจัดวางจอให้ผูกด้วย
        XCTAssertFalse(keeps("", trusted: true, before: ""))
    }

    func testLayoutsTab() throws {
        let store = LayoutStore.shared
        let before = store.items
        defer { store.items = before }
        store.items = []
        try snapshot(LayoutsTab(), "06-settings-layouts-empty", size: tab)
        let screen = CGRect(x: 0, y: 0, width: 3440, height: 1440)
        func window(_ app: String, _ title: String) -> SavedLayout.Window {
            .init(app: "com.example.\(app)", appName: app, title: title,
                  frame: CGRect(x: 0, y: 30, width: 1147, height: 1320), screen: screen, screenIndex: 0)
        }
        store.items = [
            SavedLayout(name: "เขียนโค้ด", windows: [window("Xcode", "PuriTidy"), window("Terminal", "zsh"),
                                                    window("Safari", "Docs"), window("Safari", "GitHub")]),
            SavedLayout(name: "ประชุมออนไลน์", windows: [window("Zoom", "Meeting"), window("Notes", "บันทึกประชุม")]),
            SavedLayout(name: "", windows: [window("Finder", "Dev"), window("Preview", "a.pdf"), window("Mail", "Inbox"),
                                           window("Calendar", "ธันวาคม"), window("Music", "Music"),
                                           window("Photos", "Photos"), window("Messages", "Messages")]),
        ]
        try snapshot(LayoutsTab(), "07-settings-layouts", size: tab)
        try snapshot(LayoutsTab(), "07-settings-layouts", size: tab, dark: true)
    }

    /// เมนูบนแถบเมนู: มีครบทุก action และแสดงคีย์ลัดตั้งต้นถูกปุ่ม
    func testStatusMenuListsEveryActionWithItsShortcut() {
        _ = NSApplication.shared
        let menu = NSMenu()
        StatusMenu { _ in }.menuNeedsUpdate(menu)

        var shown: [String: String] = [:]
        func collect(_ menu: NSMenu) {
            for item in menu.items {
                if let sub = item.submenu { collect(sub) }
                if let raw = item.representedObject as? String { shown[raw] = item.keyEquivalent }
            }
        }
        collect(menu)

        let expected = TidyAction.allCases.filter {
            NSScreen.screens.count > 1 || ($0 != .nextDisplay && $0 != .previousDisplay)
        }
        XCTAssertEqual(Set(shown.keys), Set(expected.map(\.rawValue)))
        XCTAssertEqual(shown["leftHalf"], String(UnicodeScalar(NSLeftArrowFunctionKey)!))
        XCTAssertEqual(shown["maximize"], "f")
        XCTAssertEqual(shown["leftThird"], "")   // ไม่มีคีย์ลัดตั้งต้น
        XCTAssertEqual(shown["restore"], "y")
        XCTAssertEqual(menu.items.last?.title, "ออกจาก PuriTidy")
    }

    func testShortcutDisplayUsesEnglishKeyNames() {
        // ชุดเดียวกับแอป Tiles
        let want: [TidyAction: String] = [
            .center: "⌥⌘C", .maximize: "⌥⌘F",
            .leftHalf: "⌥⌘←", .rightHalf: "⌥⌘→", .topHalf: "⌥⌘↑", .bottomHalf: "⌥⌘↓",
            .topLeft: "⌥⌘U", .topRight: "⌥⌘I", .bottomLeft: "⌥⌘J", .bottomRight: "⌥⌘K",
            .nextThird: "⌃⌥→", .previousThird: "⌃⌥←",
            .leftTwoThirds: "⌃⌘←", .rightTwoThirds: "⌃⌘→", .centerTwoThirds: "⌃⌘↑",
            .nextDisplay: "⌃⌥⌘→", .previousDisplay: "⌃⌥⌘←", .restore: "⌥⌘Y",
        ]
        XCTAssertEqual(Shortcut.defaults.mapValues(\.display), want)
    }

    func testDefaultShortcutsAreAllDifferent() {
        let all = Array(Shortcut.defaults.values)
        let without = Set(TidyAction.allCases).subtracting(Shortcut.defaults.keys)
        XCTAssertEqual(without, [.leftThird, .centerThird, .rightThird])
        for (i, a) in all.enumerated() {
            for b in all[(i + 1)...] { XCTAssertNotEqual(a, b) }
        }
    }
}
