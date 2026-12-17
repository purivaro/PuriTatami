import AppKit

// macOS ไม่มี API สาธารณะสำหรับ Desktop (Space) — ใช้ของ private เฉพาะส่วน "อ่าน" ซึ่งโปรเซสทั่วไปเรียกได้
// (ส่วน "สั่งย้าย" ระบบปฏิเสธ ดู README หัวข้อ Desktop)
@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") private func CGSCopyManagedDisplaySpaces(_ cid: Int32) -> CFArray
@_silgen_name("CGSCopySpacesForWindows")
private func CGSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ wids: CFArray) -> CFArray
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: inout CGWindowID) -> AXError

/// Desktop หนึ่งอัน: จอไหน (รหัสจอของระบบ) และเป็น Desktop ลำดับที่เท่าไรของจอนั้น (นับจาก 0 ไม่นับ Space ของแอปเต็มจอ)
/// ใช้ลำดับแทนรหัส Space เพราะลำดับคือจำนวนครั้งที่ต้องกด ⌃← / ⌃→ และไม่เปลี่ยนเมื่อเครื่องรีสตาร์ต
struct Desk: Hashable {
    var display: String
    var index: Int
}

/// ที่อยู่ของหน้าต่างหนึ่งบานตามที่ระบบรายงาน
struct Place {
    var pid: pid_t
    var desk: Desk
    var frame: CGRect
}

enum Spaces {
    struct Display {
        var id: String
        /// รหัส Space ของ Desktop ทั้งหมดของจอนี้ เรียงซ้ายไปขวา
        var desktops: [Int]
        /// ทุก Space ของจอนี้เรียงซ้ายไปขวา รวมของแอปเต็มจอ — ⌃← / ⌃→ เดินตามลำดับนี้
        var all: [Int]
        var currentSpace: Int

        /// Desktop ที่จอนี้เปิดอยู่ (nil = กำลังเปิด Space ของแอปเต็มจอ)
        var current: Int? { desktops.firstIndex(of: currentSpace) }
    }

    static func displays() -> [Display] {
        ((CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) as? [[String: Any]]) ?? []).compactMap { entry in
            guard let id = entry["Display Identifier"] as? String,
                  let spaces = entry["Spaces"] as? [[String: Any]],
                  let current = (entry["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int else { return nil }
            let ids = spaces.compactMap { $0["ManagedSpaceID"] as? Int }
            let desktops = spaces.filter { ($0["type"] as? Int ?? 0) == 0 }.compactMap { $0["ManagedSpaceID"] as? Int }
            return Display(id: id, desktops: desktops, all: ids, currentSpace: current)
        }
    }

    /// กรอบของจอตามรหัสจอของระบบ (พิกัดเดียวกับเมาส์และหน้าต่าง)
    static func bounds(ofDisplay id: String) -> CGRect? {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.prefix(Int(count)).first { display in
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue() else { return false }
            return (CFUUIDCreateString(nil, uuid) as String?) == id
        }.map(CGDisplayBounds)
    }

    static func windowID(_ window: AXWindow) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(window.element, &id) == .success && id != 0 ? id : nil
    }

    /// หน้าต่างนี้อยู่ Desktop ไหน — nil = อยู่ Space ของแอปเต็มจอ หรือถูกตั้งให้อยู่ทุก Desktop หรืออ่านไม่ได้
    static func desk(of id: CGWindowID, in displays: [Display]) -> Desk? {
        let spaces = (CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [id] as CFArray) as? [Int]) ?? []
        guard spaces.count == 1 else { return nil }
        for display in displays {
            if let index = display.desktops.firstIndex(of: spaces[0]) { return Desk(display: display.id, index: index) }
        }
        return nil
    }

    /// หน้าต่างปกติทุกบานของแอปใน `pids` บนทุก Desktop — อ่านจากระบบ เพราะ Accessibility เห็นเฉพาะ Desktop ที่เปิดอยู่
    /// (ทดลอง 17 ธ.ค. 69: หน้าต่างบน Desktop 2 และ 3 ไม่อยู่ในรายการของ Accessibility)
    static func places(pids: Set<pid_t>) -> [CGWindowID: Place] {
        let displays = displays()
        let list = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        var places: [CGWindowID: Place] = [:]
        for info in list where (info[kCGWindowLayer as String] as? Int) == 0 {
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  let desk = desk(of: id, in: displays) else { continue }
            places[id] = Place(pid: pid, desk: desk, frame: frame)
        }
        return places
    }

    /// กรอบของหน้าต่างตามที่ระบบวาดอยู่ตอนนี้ (ไม่ต้องถามแอป จึงอ่านได้แม้แอปกำลังถูกลาก)
    static func bounds(of id: CGWindowID) -> CGRect? {
        guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    /// คีย์ลัด "เลื่อนไป Desktop ซ้าย / ขวา" ของ Mission Control (⌃← ⌃→) เปิดอยู่และยังเป็นปุ่มตั้งต้นไหม
    /// (อ่านอย่างเดียว — ถ้าผู้ใช้ปิดหรือเปลี่ยนปุ่มไว้ เราไม่พาหน้าต่าง และไม่ไปแก้การตั้งค่านั้น)
    static var arrowShortcutsEnabled: Bool {
        let keys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        return [("79", 123), ("81", 124)].allSatisfy { key, code in
            guard let entry = keys?[key] as? [String: Any] else { return true }   // ไม่มีค่า = ใช้ค่าตั้งต้นของระบบ (เปิด)
            guard (entry["enabled"] as? Bool) != false else { return false }
            guard let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [Int], parameters.count == 3
            else { return true }
            // [ตัวอักษร, รหัสปุ่ม, ธงตัวดัดแปลง] — ⌃ = 1<<18 (ลูกศรมีธง fn 1<<23 ติดมาด้วย)
            return parameters[1] == code && parameters[2] & 0x1E0000 == 0x40000
        }
    }

    /// สิ่งที่อยู่ใต้จุดนี้: บทบาทตาม Accessibility และเป็นของหน้าต่างไหน
    static func element(at point: CGPoint) -> (role: String, window: AXWindow?) {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &found) == .success,
              let found else { return ("-", nil) }
        func value(_ attribute: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(found, attribute as CFString, &value) == .success ? value : nil
        }
        let role = (value(kAXRoleAttribute) as? String ?? "?").replacingOccurrences(of: "AX", with: "")
        if role == "Window" { return (role, AXWindow(element: found)) }
        if let window = value(kAXWindowAttribute), CFGetTypeID(window) == AXUIElementGetTypeID() {
            return (role, AXWindow(element: window as! AXUIElement))
        }
        return (role, nil)
    }
}
