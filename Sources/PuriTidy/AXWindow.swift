import AppKit
import ApplicationServices

/// หน้าต่างของแอปอื่น ผ่าน Accessibility API (ทางการ ไม่ต้องปิด SIP)
struct AXWindow: Hashable {
    let element: AXUIElement

    static func == (a: AXWindow, b: AXWindow) -> Bool { CFEqual(a.element, b.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }

    var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    var bundleID: String? { NSRunningApplication(processIdentifier: pid)?.bundleIdentifier }

    var frame: CGRect? {
        guard let p = Self.copy(element, kAXPositionAttribute), let s = Self.copy(element, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    var isFullscreen: Bool { (Self.copy(element, "AXFullScreen") as? Bool) == true }

    var isResizable: Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &settable) == .success
            && settable.boolValue
    }

    func setFrame(_ rect: CGRect) {
        // แอปที่เปิด AXEnhancedUserInterface (เช่นมีโปรแกรมอ่านจอเกาะอยู่) จะขยับหน้าต่างแบบมีอนิเมชันแล้วได้ขนาดเพี้ยน
        // ปิดชั่วคราวระหว่างจัด แล้วคืนค่าเดิม
        let app = AXUIElementCreateApplication(pid)
        let enhanced = (Self.copy(app, "AXEnhancedUserInterface") as? Bool) == true
        if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
        defer {
            if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
        }
        // ขนาด → ตำแหน่ง → ขนาด: ตอนย้ายข้ามจอ ระบบบีบขนาดตามจอที่หน้าต่างอยู่ ณ ขณะนั้น
        // ตั้งขนาดก่อนเผื่อจอปลายทางเล็กกว่า แล้วตั้งซ้ำหลังย้ายเผื่อจอปลายทางใหญ่กว่า
        setSize(rect.size)
        setPosition(rect.origin)
        setSize(rect.size)
    }

    private func setPosition(_ point: CGPoint) {
        var point = point
        if let value = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
        }
    }

    private func setSize(_ size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
        }
    }

    /// หน้าต่างที่กำลังใช้งานของแอปที่อยู่หน้าสุด
    static func focused() -> AXWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.5)
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let w = copy(ax, attribute), CFGetTypeID(w) == AXUIElementGetTypeID() {
                return AXWindow(element: w as! AXUIElement)
            }
        }
        return nil
    }

    /// หน้าต่างที่อยู่ใต้จุดนี้ของจอ
    static func at(_ point: CGPoint) -> AXWindow? {
        let system = AXUIElementCreateSystemWide()
        // เรียกทุกครั้งที่กดเมาส์ — ถ้าแอปใต้เมาส์ค้าง อย่าให้เราค้างตาม
        AXUIElementSetMessagingTimeout(system, 0.15)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &found) == .success,
              let found else { return nil }
        if (copy(found, kAXRoleAttribute) as? String) == kAXWindowRole { return AXWindow(element: found) }
        if let w = copy(found, kAXWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() {
            return AXWindow(element: w as! AXUIElement)
        }
        return nil
    }

    private static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
