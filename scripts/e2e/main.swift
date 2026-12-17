// ทดสอบกับแอปจริงที่เปิดอยู่: เปิดหน้าต่างของตัวเอง สั่ง Puri Tatami ผ่าน puritatami://<action> แล้วอ่านกรอบกลับมาเทียบ
// รันผ่าน scripts/e2e.sh — Puri Tatami ต้องเปิดอยู่และได้สิทธิ์ Accessibility แล้ว
// ค่าคาดหวังคำนวณแยกจากโค้ดของแอป (จาก NSScreen ตรง ๆ) เพื่อจับความผิดทั้งเส้นทาง รวมการแปลงพิกัดและการคุยกับระบบ
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
func makeWindow(_ rect: NSRect) -> NSWindow {
    let window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable], backing: .buffered,
                          defer: false)
    window.title = "Puri Tatami Test"
    window.isReleasedWhenClosed = false
    window.makeKeyAndOrderFront(nil)
    return window
}
var window = makeWindow(NSRect(x: 300, y: 300, width: 700, height: 480))
app.activate(ignoringOtherApps: true)

let primaryHeight = NSScreen.screens[0].frame.height
func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height) }
var frame: CGRect { flip(window.frame) }
/// พื้นที่ใช้งานของจอ เรียงซ้ายไปขวา
var areas: [CGRect] { NSScreen.screens.map { flip($0.visibleFrame) }.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) } }
func area(of rect: CGRect) -> CGRect {
    areas.max { $0.intersection(rect).width * $0.intersection(rect).height
        < $1.intersection(rect).width * $1.intersection(rect).height }!
}

let gap = CGFloat(UserDefaults(suiteName: "com.purivaro.puritidy")?.double(forKey: "gap") ?? 0)
let t: CGFloat = 1.0 / 3.0
let cells: [(String, CGFloat, CGFloat, CGFloat, CGFloat)] = [
    ("leftHalf", 0, 0.5, 0, 1), ("rightHalf", 0.5, 1, 0, 1), ("topHalf", 0, 1, 0, 0.5), ("bottomHalf", 0, 1, 0.5, 1),
    ("topLeft", 0, 0.5, 0, 0.5), ("topRight", 0.5, 1, 0, 0.5), ("bottomLeft", 0, 0.5, 0.5, 1),
    ("bottomRight", 0.5, 1, 0.5, 1), ("leftThird", 0, t, 0, 1), ("centerThird", t, 2 * t, 0, 1),
    ("rightThird", 2 * t, 1, 0, 1), ("leftTwoThirds", 0, 2 * t, 0, 1), ("rightTwoThirds", t, 1, 0, 1),
    ("centerTwoThirds", t / 2, 1 - t / 2, 0, 1),
    ("maximize", 0, 1, 0, 1),
]
func expected(_ name: String, in a: CGRect) -> CGRect {
    let c = cells.first { $0.0 == name }!
    let x0 = (a.minX + c.1 * a.width + (c.1 == 0 ? gap : gap / 2)).rounded()
    let x1 = (a.minX + c.2 * a.width - (c.2 == 1 ? gap : gap / 2)).rounded()
    let y0 = (a.minY + c.3 * a.height + (c.3 == 0 ? gap : gap / 2)).rounded()
    let y1 = (a.minY + c.4 * a.height - (c.4 == 1 ? gap : gap / 2)).rounded()
    return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
}

var failures = 0
func send(_ action: String, wait: TimeInterval = 0.5) {
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    // ระบุ pid ของตัวเองเสมอ: ถ้าไม่ระบุ Puri Tatami จะจัด "หน้าต่างที่ใช้งานอยู่" ซึ่งอาจเป็นของผู้ใช้ที่กำลังทำงาน
    let query = action.contains("?") || ["snapshot", "restoreAll"].contains(action)
        ? "" : "?pid=\(ProcessInfo.processInfo.processIdentifier)"
    NSWorkspace.shared.open(URL(string: "puritatami://\(action)\(query)")!, configuration: config)
    RunLoop.main.run(until: Date().addingTimeInterval(wait))
}
func check(_ label: String, _ want: CGRect) {
    let got = frame
    let off = [got.minX - want.minX, got.minY - want.minY, got.width - want.width, got.height - want.height]
        .map(abs).max()!
    if off == 0 { print("ok    \(label)  \(got)") }
    else if off <= 1 { print("ok±1  \(label)  ได้ \(got) · ควรได้ \(want)") }
    else { failures += 1; print("FAIL  \(label)  ได้ \(got) · ควรได้ \(want)") }
}
func runGrid(on screen: CGRect, _ title: String) {
    print("— \(title) \(screen) · ระยะห่าง \(Int(gap))")
    for c in cells {
        send(c.0)
        check(c.0, expected(c.0, in: screen))
    }
}

DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
    let start = frame
    let home = area(of: start)
    runGrid(on: home, "จอที่หน้าต่างเปิดอยู่")

    // เลื่อนหนึ่งในสาม: จากเต็มจอ → ซ้าย → กลาง → ขวา → วนกลับซ้าย · ก่อนหน้าจากซ้าย → ขวา
    for (step, want) in [("nextThird", "leftThird"), ("nextThird", "centerThird"), ("nextThird", "rightThird"),
                         ("nextThird", "leftThird"), ("previousThird", "rightThird"), ("previousThird", "centerThird")] {
        send(step)
        check("\(step) → \(want)", expected(want, in: home))
    }

    send("restore")
    check("restore (กลับขนาดก่อนจัด)", start)
    send("center")
    check("center", CGRect(x: (home.midX - start.width / 2).rounded(), y: (home.midY - start.height / 2).rounded(),
                           width: start.width, height: start.height))

    if areas.count > 1 {
        let index = areas.firstIndex(of: home)!
        let other = areas[(index + 1) % areas.count]
        send("leftHalf")
        send("nextDisplay", wait: 0.9)
        check("nextDisplay (ครึ่งซ้าย → ครึ่งซ้ายของอีกจอ)", expected("leftHalf", in: other))
        runGrid(on: other, "อีกจอ")
        send("rightThird")
        send("previousDisplay", wait: 0.9)
        if areas.count == 2 { check("previousDisplay (กลับจอเดิม)", expected("rightThird", in: home)) }
        send("restore")
        check("restore (กลับขนาดก่อนจัดครั้งแรก แม้ผ่านอีกจอมา)", start)
    }
    // จัดช่องแล้วต้องจำเองทันที ไม่รอรอบ 30 วินาที (ไม่ได้สั่ง snapshot): จัด → ย้ายหน้าต่างเอง → จัดคืน ต้องกลับมาช่องที่จัดไว้
    send("rightHalf", wait: 2.0)
    let placed = frame
    window.setFrame(window.frame.offsetBy(dx: -150, dy: 40).insetBy(dx: 60, dy: 50), display: true)
    send("restoreAll", wait: 1.5)
    check("จัดช่องแล้วจำเองทันที → จัดคืน", placed)
    send("restore", wait: 2.0)
    check("restore หลังจัดคืน", start)
    // จำตำแหน่ง → ย้ายหน้าต่างเอง (เหมือนระบบย้ายตอนจอดับ) → สั่งจัดคืน
    send("snapshot", wait: 1.5)
    window.setFrame(window.frame.offsetBy(dx: 180, dy: -90).insetBy(dx: 40, dy: 30), display: true)
    send("restoreAll", wait: 1.5)
    check("จำแล้วจัดคืน (ย้ายในจอเดิม)", start)
    if areas.count > 1 {
        let other = areas.first { $0 != home }!
        window.setFrame(flip(CGRect(x: other.minX + 60, y: other.minY + 60, width: 500, height: 400)), display: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        send("restoreAll", wait: 1.8)
        check("จำแล้วจัดคืน (ถูกย้ายไปอีกจอ)", start)
    }
    // ชุดที่บันทึกไว้: บันทึก → ย้ายหน้าต่างเอง → เรียกคืนด้วยชื่อ → ลบชุดทดสอบทิ้ง
    let layout = "e2e-\(ProcessInfo.processInfo.processIdentifier)"
    send("saveLayout?name=\(layout)", wait: 1.2)
    window.setFrame(window.frame.offsetBy(dx: -120, dy: 60).insetBy(dx: 50, dy: 40), display: true)
    send("layout?name=\(layout)", wait: 1.5)
    check("บันทึกชุดแล้วเรียกคืน (ย้ายในจอเดิม)", start)
    if areas.count > 1 {
        let other = areas.first { $0 != home }!
        window.setFrame(flip(CGRect(x: other.minX + 80, y: other.minY + 80, width: 520, height: 380)), display: true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        send("layout?name=\(layout)", wait: 1.8)
        check("บันทึกชุดแล้วเรียกคืน (ถูกย้ายไปอีกจอ)", start)
    }
    // ปิดหน้าต่างแล้วเปิดบานใหม่ชื่อเดิม (เหมือนปิดแอปแล้วเปิดใหม่): ต้องจับคู่ด้วยชื่อแล้วพากลับที่เดิม
    window.close()
    window = makeWindow(NSRect(x: 520, y: 180, width: 460, height: 320))
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    send("layout?name=\(layout)", wait: 1.5)
    check("เรียกคืนชุดกับหน้าต่างบานใหม่ชื่อเดิม", start)

    // ปิด Puri Tatami แล้วเปิดใหม่: ชุดที่บันทึกไว้ต้องยังอยู่และเรียกคืนได้
    if let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.purivaro.puritidy").first,
       let url = running.bundleURL {
        window.setFrame(window.frame.offsetBy(dx: 90, dy: 40).insetBy(dx: 30, dy: 20), display: true)
        running.terminate()
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config)
        RunLoop.main.run(until: Date().addingTimeInterval(3.5))
        send("layout?name=\(layout)", wait: 1.5)
        check("เรียกคืนชุดหลังปิด Puri Tatami แล้วเปิดใหม่", start)
    }
    send("deleteLayout?name=\(layout)", wait: 0.6)
    print(failures == 0 ? "ผ่านทั้งหมด" : "ไม่ผ่าน \(failures) ข้อ")
    exit(failures == 0 ? 0 : 1)
}
app.run()
