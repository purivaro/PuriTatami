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
