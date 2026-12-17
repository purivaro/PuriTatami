import AppKit
import Carbon.HIToolbox
import TidyCore

/// คีย์ลัดหนึ่งชุด — เก็บเป็นรหัสปุ่มจริงบนแป้น จึงใช้ได้เหมือนกันไม่ว่ากำลังพิมพ์ไทยหรืออังกฤษ
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32   // แบบ Carbon (cmdKey | optionKey | …)

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(keyCode: Int, flags: NSEvent.ModifierFlags) {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        self.init(keyCode: UInt32(keyCode), modifiers: m)
    }

    var flags: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        return f
    }

    /// เช่น "⌃⌥←"
    var display: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + Self.keyName(keyCode)
    }

    /// ปุ่มสำหรับแสดงข้างรายการในเมนู (nil ถ้าเมนูแสดงปุ่มนี้ไม่ได้)
    var menuKeyEquivalent: String? {
        if let scalar = Self.menuKeys[Int(keyCode)] { return String(UnicodeScalar(scalar)!) }
        let name = Self.keyName(keyCode)
        return name.count == 1 ? name.lowercased() : nil
    }

    private static let specialNames: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_DownArrow: "↓", kVK_UpArrow: "↑",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    private static let menuKeys: [Int: Int] = [
        kVK_Return: 0x0D, kVK_Tab: 0x09, kVK_Space: 0x20, kVK_Delete: 0x08, kVK_ForwardDelete: 0x7F,
        kVK_LeftArrow: NSLeftArrowFunctionKey, kVK_RightArrow: NSRightArrowFunctionKey,
        kVK_UpArrow: NSUpArrowFunctionKey, kVK_DownArrow: NSDownArrowFunctionKey,
    ]

    private static func keyName(_ keyCode: UInt32) -> String {
        if let name = specialNames[Int(keyCode)] { return name }
        // ใช้ผังแป้นอังกฤษเสมอ ไม่งั้นตอนเปิดแป้นไทยจะได้ "⌃⌥ก" แทน "⌃⌥D"
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "#\(keyCode)"
        }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "#\(keyCode)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

extension Shortcut {
    /// ชุดตั้งต้น: ปุ่มชุดเดียวกับแอป Tiles (หลวงพี่เลือก 17 ธ.ค. 69) — ⌥⌘ เป็นหลัก · ⌃⌥ เลื่อนหนึ่งในสาม · ⌃⌘ สองในสาม
    /// หนึ่งในสาม ซ้าย/กลาง/ขวา แบบเจาะจงไม่มีปุ่มตั้งต้น (ใช้ถัดไป/ก่อนหน้าแทน) ตั้งเองได้ในหน้าตั้งค่า
    static let defaults: [TidyAction: Shortcut] = {
        let oc = UInt32(optionKey | cmdKey)
        let co = UInt32(controlKey | optionKey)
        let cc = UInt32(controlKey | cmdKey)
        let coc = UInt32(controlKey | optionKey | cmdKey)
        func key(_ code: Int, _ mods: UInt32 = oc) -> Shortcut { Shortcut(keyCode: UInt32(code), modifiers: mods) }
        return [
            .center: key(kVK_ANSI_C), .maximize: key(kVK_ANSI_F),
            .leftHalf: key(kVK_LeftArrow), .rightHalf: key(kVK_RightArrow),
            .topHalf: key(kVK_UpArrow), .bottomHalf: key(kVK_DownArrow),
            .topLeft: key(kVK_ANSI_U), .topRight: key(kVK_ANSI_I),
            .bottomLeft: key(kVK_ANSI_J), .bottomRight: key(kVK_ANSI_K),
            .nextThird: key(kVK_RightArrow, co), .previousThird: key(kVK_LeftArrow, co),
            .leftTwoThirds: key(kVK_LeftArrow, cc), .rightTwoThirds: key(kVK_RightArrow, cc),
            .centerTwoThirds: key(kVK_UpArrow, cc),
            .nextDisplay: key(kVK_RightArrow, coc), .previousDisplay: key(kVK_LeftArrow, coc),
            .restore: key(kVK_ANSI_Y),
        ]
    }()
}
