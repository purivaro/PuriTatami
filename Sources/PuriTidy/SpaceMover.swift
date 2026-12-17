import AppKit
import OSLog

/// ทดลอง: ย้ายหน้าต่างไป Desktop (Space) ข้าง ๆ
///
/// macOS ไม่มีคำสั่งให้แอปย้ายหน้าต่างของแอปอื่นข้าม Desktop (ดู README หัวข้อ Desktop) ทางเดียวที่เหลือคือทำแบบที่คนทำ:
/// จับแถบชื่อหน้าต่างค้างไว้ แล้วกดคีย์ลัด "เลื่อนไป Desktop ซ้าย/ขวา" ของ Mission Control (⌃← / ⌃→) หน้าต่างจะติดไปด้วย
enum SpaceMover {
    /// กำลังจำลองเมาส์อยู่ — ตัวจับการลากและตัวจำตำแหน่งต้องไม่ถือว่าเป็นการลากของผู้ใช้
    private(set) static var busy = false
    private static let log = Logger(subsystem: "com.purivaro.puritidy", category: "spaces")
    private static let source = CGEventSource(stateID: .hidSystemState)

    /// กด ⌃← / ⌃→ — เลื่อน Desktop ของจอที่เมาส์อยู่
    static func switchDesktop(right: Bool, fn: Bool = false) {
        var flags: CGEventFlags = .maskControl
        if fn { flags.insert([.maskSecondaryFn, .maskNumericPad]) }   // ปุ่มลูกศรจริงส่งธงสองตัวนี้มาด้วย
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: right ? 124 : 123, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func mouse(_ type: CGEventType, _ point: CGPoint) {
        CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    /// จับแถบชื่อของ `window` ค้างไว้ กดเลื่อน Desktop รอ `hold` วินาทีให้เลื่อนเสร็จ แล้วปล่อย
    static func carry(_ window: AXWindow, right: Bool, fn: Bool = false, hold: TimeInterval = 0.9, nudge: CGFloat = 6) {
        guard !busy, AXIsProcessTrusted(), let frame = window.frame else { return log.notice("ย้ายไม่ได้: อ่านหน้าต่างไม่ได้") }
        let grip = CGPoint(x: frame.midX, y: frame.minY + 12)
        let held = CGPoint(x: grip.x + nudge, y: grip.y + nudge)
        busy = true
        func after(_ delay: TimeInterval, _ work: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
        // ยกหน้าต่างขึ้นมาบนสุดก่อน ไม่งั้นจุดที่จะจับอาจเป็นของหน้าต่างอื่น
        NSRunningApplication(processIdentifier: window.pid)?.activate()
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        after(0.35) {
            // ยังมีหน้าต่างอื่นบังจุดที่จะจับ = จะลากผิดบาน — เลิก
            let under = AXWindow.at(grip)
            guard under == window else {
                busy = false
                return log.notice("ย้ายไม่ได้: จุดจับ \(Int(grip.x)),\(Int(grip.y)) เป็นของ pid \(under?.pid ?? -1) ไม่ใช่ \(window.pid)")
            }
            let home = CGEvent(source: nil)?.location ?? grip
            mouse(.mouseMoved, grip)
            after(0.08) { mouse(.leftMouseDown, grip) }
            after(0.20) { mouse(.leftMouseDragged, CGPoint(x: grip.x + nudge / 2, y: grip.y + nudge / 2)) }
            after(0.28) { mouse(.leftMouseDragged, held) }
            after(0.40) { switchDesktop(right: right, fn: fn) }
            after(0.40 + hold) { mouse(.leftMouseUp, held) }
            after(0.55 + hold) {
                CGWarpMouseCursorPosition(home)
                busy = false
                log.notice("จับแถบชื่อแล้วกด ⌃\(right ? "→" : "←", privacy: .public) · ค้าง \(hold) วิ · ขยับ \(Int(nudge)) pt · fn \(fn)")
            }
        }
    }
}
