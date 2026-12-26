import AppKit
import Carbon.HIToolbox
import XCTest
@testable import PuriTatami
import TidyCore

/// คีย์ลัดประจำชุดการจัดวาง: ปุ่มหนึ่งมีเจ้าของที่เดียว ลบชุดแล้วปุ่มต้องว่าง และกดแล้วไปถึงชุดที่ถูกต้อง
final class LayoutShortcutTests: XCTestCase {
    private let settings = Settings.shared
    private let layouts = LayoutStore.shared
    private let work = SavedLayout(name: "งาน", windows: [])
    private let meeting = SavedLayout(name: "ประชุม", windows: [])
    private let free = Shortcut(keyCode: kVK_ANSI_1, flags: [.control, .option, .command])

    override func setUp() {
        layouts.items = [work, meeting]
        settings.shortcuts = Shortcut.defaults
        settings.layoutShortcuts = [:]
    }

    override func tearDown() {
        layouts.items = []
        settings.shortcuts = Shortcut.defaults
        settings.layoutShortcuts = [:]
    }

    func testShortcutBelongsToOnePlaceOnly() throws {
        let maximize = try XCTUnwrap(Shortcut.defaults[.maximize])
        // ปุ่มว่าง: ไม่แย่งใคร และตั้งซ้ำที่เดิมไม่นับว่าย้าย
        XCTAssertNil(settings.setShortcut(free, for: .layout(work.id)))
        XCTAssertNil(settings.setShortcut(free, for: .layout(work.id)))
        // ชุด → ชุด
        XCTAssertEqual(settings.setShortcut(free, for: .layout(meeting.id)), .layout(work.id))
        XCTAssertEqual(settings.layoutShortcuts, [meeting.id: free])
        // คำสั่งจัดหน้าต่าง → ชุด
        XCTAssertEqual(settings.setShortcut(maximize, for: .layout(work.id)), .action(.maximize))
        XCTAssertNil(settings.shortcuts[.maximize])
        // ชุด → คำสั่งจัดหน้าต่าง
        XCTAssertEqual(settings.setShortcut(free, for: .action(.leftThird)), .layout(meeting.id))
        XCTAssertEqual(settings.layoutShortcuts, [work.id: maximize])
        // ลบ
        settings.setShortcut(nil, for: .layout(work.id))
        XCTAssertEqual(settings.layoutShortcuts, [:])
    }

    func testResetTakesBackOnlyClashingKeys() throws {
        let maximize = try XCTUnwrap(Shortcut.defaults[.maximize])
        settings.setShortcut(maximize, for: .layout(work.id))
        settings.setShortcut(free, for: .layout(meeting.id))
        XCTAssertEqual(settings.resetShortcuts(), [work.id])
        XCTAssertEqual(settings.shortcuts, Shortcut.defaults)
        XCTAssertEqual(settings.layoutShortcuts, [meeting.id: free])
    }

    func testDeletingLayoutFreesItsShortcut() {
        settings.setShortcut(free, for: .layout(work.id))
        layouts.delete(work.id)
        XCTAssertEqual(settings.layoutShortcuts, [:])
        // ชุดหายไปทางอื่น (เช่นลบด้วยแอปรุ่นเก่าที่ไม่รู้จักคีย์ลัดของชุด): ปุ่มที่ค้างอยู่ไม่ถูกลงทะเบียน
        settings.layoutShortcuts = [work.id: free]
        XCTAssertEqual(settings.allShortcuts.count, Shortcut.defaults.count)
    }

    func testShortcutsSurviveRelaunch() throws {
        settings.setShortcut(free, for: .layout(work.id))
        let data = try XCTUnwrap(UserDefaults.standard.data(forKey: "layoutShortcuts"))
        XCTAssertEqual(try JSONDecoder().decode([UUID: Shortcut].self, from: data), [work.id: free])
    }

    func testMenuShowsLayoutShortcut() throws {
        _ = NSApplication.shared
        settings.setShortcut(free, for: .layout(work.id))
        let menu = NSMenu()
        StatusMenu { _ in }.menuNeedsUpdate(menu)
        let entries = try XCTUnwrap(menu.items.first { $0.title == "การจัดวางที่บันทึกไว้" }?.submenu).items
        XCTAssertEqual(entries[0].title, "งาน")
        XCTAssertEqual(entries[0].keyEquivalent, "1")
        XCTAssertEqual(entries[0].keyEquivalentModifierMask, [.control, .option, .command])
        XCTAssertEqual(entries[1].keyEquivalent, "")
    }

    /// กดปุ่มในหน้าตั้งค่า (ส่งเหตุการณ์แป้นพิมพ์เข้าแอปเอง ไม่ใช่กดจากแป้นจริง)
    func testRecorderAssignsKeyToLayout() throws {
        _ = NSApplication.shared
        func press(_ code: Int, _ flags: NSEvent.ModifierFlags = []) throws {
            NSApp.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: UInt16(code))))
        }
        let recorder = ShortcutRecorder()
        recorder.toggle(.layout(work.id))
        XCTAssertTrue(settings.recording)
        try press(kVK_ANSI_1, .shift)                       // ไม่มี ⌃ ⌥ ⌘: ยังไม่รับ
        XCTAssertEqual(recorder.recording, .layout(work.id))
        XCTAssertNotNil(recorder.note)
        try press(kVK_ANSI_F, [.option, .command])          // ของ "เต็มจอ" อยู่
        XCTAssertNil(recorder.recording)
        XCTAssertFalse(settings.recording)
        XCTAssertEqual(settings.layoutShortcuts[work.id], Shortcut.defaults[.maximize])
        XCTAssertNil(settings.shortcuts[.maximize])
        XCTAssertEqual(recorder.note, "⌥⌘F เคยเป็นของ “เต็มจอ” — ย้ายมาให้ “งาน” แล้ว")

        // คำเตือนของครั้งก่อนต้องไม่ค้างหลังกดปุ่มที่ใช้ได้
        recorder.toggle(.layout(meeting.id))
        try press(kVK_ANSI_1)
        XCTAssertNotNil(recorder.note)
        try press(kVK_ANSI_1, [.control, .option, .command])
        XCTAssertEqual(settings.layoutShortcuts[meeting.id], free)
        XCTAssertNil(recorder.note)

        recorder.toggle(.layout(work.id))
        try press(kVK_Escape)
        XCTAssertNotNil(settings.layoutShortcuts[work.id])
        recorder.toggle(.layout(work.id))
        try press(kVK_Delete)
        XCTAssertNil(settings.layoutShortcuts[work.id])
    }

    /// ปิดหน้าตั้งค่าหรือสลับแอประหว่างรอปุ่ม: ต้องเลิกรอ ไม่งั้นคีย์ลัดทั้งหมดใช้ไม่ได้จนกว่าจะเปิดหน้าตั้งค่าใหม่
    func testLeavingSettingsWindowStopsRecording() {
        _ = NSApplication.shared
        let recorder = ShortcutRecorder()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        recorder.toggle(.layout(work.id))
        XCTAssertTrue(settings.recording)
        window.close()
        XCTAssertFalse(settings.recording)
        XCTAssertNil(recorder.recording)

        recorder.toggle(.action(.maximize))
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        XCTAssertFalse(settings.recording)
    }

    /// ลงทะเบียนกับระบบจริง แล้วส่งเหตุการณ์ "คีย์ลัดถูกกด" เข้าตัวรับของแอปเอง (ไม่ได้กดปุ่มจากแป้นจริง)
    func testRegisteredHotkeyReachesItsHandler() throws {
        _ = NSApplication.shared
        let center = HotkeyCenter()
        var fired: [String] = []
        let other = Shortcut(keyCode: kVK_F12, flags: [.control, .option, .shift, .command])
        center.set([(free, { fired.append("แรก") }), (other, { fired.append("สอง") })])
        defer { center.set([]) }
        XCTAssertEqual(center.count, 2)

        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        var id = EventHotKeyID(signature: 0x5054_4459, id: 2)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                          MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(event, GetEventDispatcherTarget())
        XCTAssertEqual(fired, ["สอง"])
    }
}
