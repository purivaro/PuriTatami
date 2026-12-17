import AppKit
import OSLog

/// พาหน้าต่างไป Desktop (Space) อื่น
///
/// macOS ไม่มีคำสั่งให้แอปย้ายหน้าต่างของแอปอื่นข้าม Desktop (ดู README หัวข้อ Desktop) จึงทำแบบที่คนทำ:
/// จับแถบชื่อหน้าต่างค้างไว้ แล้วกดคีย์ลัด "เลื่อนไป Desktop ซ้าย/ขวา" ของ Mission Control (⌃← / ⌃→) หน้าต่างจะติดไปด้วย
/// ระหว่างนั้นเมาส์ถูกใช้และหน้าจอสลับ Desktop ให้เห็น — ทุกฟังก์ชันที่ส่งเมาส์/คีย์ต้องเรียกนอก main thread (รอเป็นจังหวะ)
enum SpaceMover {
    struct Job {
        var pid: pid_t
        /// ไม่มี = หน้าต่างอยู่บน Desktop ที่ไม่ได้เปิดตอนสร้างงาน (Accessibility ยังมองไม่เห็น) — หาอีกทีหลังเลื่อนจอไปถึง
        /// การจัดคืนอัตโนมัติสร้างงานแบบนี้เฉพาะบานที่เคยยืนยันว่าเป็นหน้าต่างปกติ (ดู WindowKeeper.misplaced)
        var window: AXWindow?
        var id: CGWindowID
        var desk: Desk
    }

    /// กำลังจำลองเมาส์อยู่ — ตัวจับการลากและตัวจำตำแหน่งต้องไม่ถือว่าเป็นการลากของผู้ใช้ (อ่าน/เขียนบน main thread)
    private(set) static var busy = false
    private static let log = Logger(subsystem: "com.purivaro.puritidy", category: "spaces")
    private static let source = CGEventSource(stateID: .hidSystemState)
    /// ระยะที่ลากเพื่อดูว่าหน้าต่างขยับตามจริงไหม (pt)
    private static let nudge: CGFloat = 18
    /// จุดล่าสุดที่เราวางเมาส์ไว้ — ถ้าเมาส์ไม่อยู่ตรงนี้แล้ว แปลว่าผู้ใช้ขยับเอง
    private static var parked = CGPoint.zero
    private static var gesture: Int64 = 1000

    /// ทำไมตอนนี้พาหน้าต่างไม่ได้ (nil = พาได้)
    static var blocker: String? {
        if !AXIsProcessTrusted() { return "ยังไม่ได้รับสิทธิ์ Accessibility" }
        if !Spaces.arrowShortcutsEnabled { return "คีย์ลัด ⌃← ⌃→ ของ Mission Control ถูกปิดหรือเปลี่ยนปุ่ม" }
        if screenLocked { return "จอล็อกอยู่" }
        return nil
    }

    private static var screenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    private static var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }
    private static var userMovedMouse: Bool { abs(cursor.x - parked.x) > 4 || abs(cursor.y - parked.y) > 4 }

    /// พาหน้าต่างทีละบานไป Desktop ที่กำหนด แล้วพาหน้าจอกลับ Desktop เดิม — คืนจำนวนที่สำเร็จ กับบานที่ยังไม่ได้พา
    /// หยุดกลางคันเมื่อผู้ใช้ขยับเมาส์ หรือ `cancelled` คืน true (จอพัก/ล็อก)
    static func bring(_ jobs: [Job], cancelled: () -> Bool = { false }) -> (moved: Int, left: [Job]) {
        guard !jobs.isEmpty else { return (0, []) }
        if let blocker {
            log.notice("ยังไม่พาหน้าต่าง \(jobs.count) บาน: \(blocker, privacy: .public)")
            return (0, jobs)
        }
        // รอให้ผู้ใช้วางมือก่อน (เพิ่งปลดล็อกมักยังขยับเมาส์อยู่) — ไม่นิ่งภายใน 10 วินาทีก็ไม่แย่งเมาส์
        var still = false
        for _ in 0..<20 where !still {
            let before = cursor
            Thread.sleep(forTimeInterval: 0.5)
            still = before == cursor
        }
        guard still, !cancelled() else {
            log.notice("ยังไม่พาหน้าต่าง \(jobs.count) บาน: เมาส์ยังไม่นิ่ง")
            return (0, jobs)
        }
        let home = cursor
        let front = NSWorkspace.shared.frontmostApplication
        parked = home
        DispatchQueue.main.sync {
            busy = true
            Notice.show("Puri Tatami กำลังพาหน้าต่างกลับ Desktop เดิม · ขยับเมาส์เพื่อหยุด")
        }
        var moved = 0
        var left: [Job] = []
        for (index, job) in jobs.enumerated() {
            if cancelled() || screenLocked || userMovedMouse {
                log.notice("หยุดพาหน้าต่าง: ผู้ใช้ขยับเมาส์หรือจอกำลังพัก · เหลือ \(jobs.count - index) บาน")
                left += jobs[index...]
                break
            }
            let app = NSRunningApplication(processIdentifier: job.pid)?.localizedName ?? "?"
            if let problem = carry(job, front: front) {
                log.notice("พา \(app, privacy: .public) ไม่ได้: \(problem, privacy: .public)")
                if problem != gone { left.append(job) }   // หาไม่เจอ = ย่อเก็บหรือปิดไปแล้ว ไม่ต้องรอพาอีก
            } else {
                log.notice("พา \(app, privacy: .public) ไป Desktop \(job.desk.index + 1) แล้ว")
                moved += 1
            }
        }
        if !userMovedMouse {
            refocus(front)
            CGWarpMouseCursorPosition(home)
        }
        DispatchQueue.main.sync {
            busy = false
            Notice.hide()
        }
        return (moved, left)
    }

    /// พาหน้าต่างบานเดียว — คืนเหตุผลถ้าไม่สำเร็จ (ทุกทางออกปล่อยเมาส์และพาหน้าจอกลับ Desktop เดิมแล้ว)
    private static let gone = "หาหน้าต่างไม่เจอบน Desktop ที่มันอยู่ (ย่อเก็บอยู่ หรือปิดไปแล้ว)"

    /// ทำให้แอปที่อยู่หน้าสุดก่อนเริ่มกลับมาอยู่หน้าสุด — ไม่ทำ แอปที่เพิ่งถูกพา (ถูกคลิกจึงเป็นแอปหน้าสุด) จะค้างอยู่หน้าสุด
    /// แล้ว macOS สลับ Desktop ตามไปหาหน้าต่างของมันเองในอีกราว 2 วินาที (เจอกับ Edge 18 ธ.ค. 69)
    /// เลือกเฉพาะแอปที่มีหน้าต่างบน Desktop ที่เปิดอยู่: แอปเดิมถ้ายังมี ไม่งั้นเจ้าของหน้าต่างบนสุด — แอปที่ไม่มีหน้าต่างให้เห็น
    /// (เช่นแอปเดิมคือแอปที่เพิ่งถูกพาไป) ถ้าไปปลุกมัน ระบบจะสลับ Desktop ตามเหมือนกัน
    private static func refocus(_ front: NSRunningApplication?) {
        let shown = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let owners = shown.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t }
        let wanted = front.map(\.processIdentifier)
        guard let pid = owners.first(where: { $0 == wanted }) ?? owners.first else { return }
        NSRunningApplication(processIdentifier: pid)?.activate()
        // activate() จากแอปแถบเมนูถูกระบบเมินได้ จึงสั่งผ่าน Accessibility ด้วย
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    private static func carry(_ job: Job, front: NSRunningApplication?) -> String? {
        let displays = Spaces.displays()
        guard let display = displays.first(where: { $0.id == job.desk.display }),
              job.desk.index < display.desktops.count else { return "ไม่มี Desktop ปลายทางแล้ว" }
        guard let now = Spaces.desk(of: job.id, in: displays) else { return "อ่าน Desktop ของหน้าต่างไม่ได้" }
        if now == job.desk { return nil }
        guard now.display == display.id, let bounds = Spaces.bounds(ofDisplay: display.id) else {
            return "หน้าต่างอยู่คนละจอกับ Desktop ปลายทาง"
        }
        let origin = display.currentSpace
        if !bounds.contains(cursor) {   // คีย์ลัดมีผลกับจอที่เมาส์อยู่
            mouse(.mouseMoved, CGPoint(x: bounds.midX, y: bounds.midY))
            Thread.sleep(forTimeInterval: 0.1)
        }
        // จบแบบไหนก็พาหน้าจอกลับ Desktop ที่เปิดอยู่เดิม (เมาส์ยังอยู่บนจอนี้ คีย์ลัดจึงมีผลกับจอนี้)
        defer {
            scroll(display.id, to: origin)
            refocus(front)
        }
        // หน้าต่างกองอยู่บน Desktop ที่จอนี้ไม่ได้เปิด (เช่นตื่นมาจอเปิด Desktop 2 แต่ระบบกองไว้ที่ Desktop 1) — เลื่อนจอไปหาก่อน
        if now.index != display.current {
            guard scroll(display.id, to: display.desktops[now.index]) else { return "เลื่อนจอไป Desktop ที่หน้าต่างอยู่ไม่ได้" }
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard let window = job.window
            ?? AXWindow.all(pid: job.pid, timeout: 1).first(where: { Spaces.windowID($0) == job.id })
        else { return gone }

        // ยกหน้าต่างขึ้นบนสุดก่อน ไม่งั้นจุดที่จะจับอาจเป็นของหน้าต่างอื่น
        // ต้องเป็นแอปหน้าสุดจริงก่อนกด: แอป Electron (VS Code) ไม่ยอมให้ลากจากคลิกแรกบนหน้าต่างที่ยังไม่ทำงาน
        // และ activate() จากแอปแถบเมนูอย่างเราถูกระบบเมินได้ จึงสั่งผ่าน Accessibility ด้วย
        let app = NSRunningApplication(processIdentifier: job.pid)
        app?.activate()
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(job.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        let active = wait(1) { app?.isActive == true }
        Thread.sleep(forTimeInterval: 0.3)
        guard let frame = window.frame, let grip = grip(on: window, frame: frame) else {
            return "หาจุดจับที่ปลอดภัยบนแถบชื่อไม่ได้"
        }
        guard let before = Spaces.bounds(of: job.id) else { return "อ่านตำแหน่งหน้าต่างไม่ได้" }
        let held = CGPoint(x: grip.x + nudge, y: grip.y)
        mouse(.mouseMoved, grip)
        Thread.sleep(forTimeInterval: 0.06)
        mouse(.leftMouseDown, grip)
        Thread.sleep(forTimeInterval: 0.12)
        for part in 1...6 {   // ลากทีละนิดแบบมือคน — แอปที่ลากหน้าต่างเอง (Electron) ไม่ตามถ้าเมาส์กระโดดทีเดียว
            mouse(.leftMouseDragged, CGPoint(x: grip.x + nudge * CGFloat(part) / 6, y: grip.y))
            Thread.sleep(forTimeInterval: 0.03)
        }
        // หน้าต่างต้องขยับตามระยะที่ลาก — ไม่ตาม = จับโดนอย่างอื่น (แท็บ ปุ่ม) ปล่อยทันที ไม่กดคีย์ลัด
        let follows = wait(0.5) {
            Spaces.bounds(of: job.id).map { $0.minX - before.minX >= nudge / 3 && $0.minX - before.minX <= nudge + 3 } ?? false
        }
        guard follows else {
            mouse(.leftMouseUp, held)
            let shift = Spaces.bounds(of: job.id).map { "\(Int($0.minX - before.minX)),\(Int($0.minY - before.minY))" } ?? "?"
            return "จับแล้วหน้าต่างไม่ขยับตาม (จุด \(Int(grip.x - frame.minX)),\(Int(grip.y - frame.minY)) จากมุมหน้าต่าง · ขยับไป \(shift) · แอปอยู่หน้าสุด \(active))"
        }
        // กดจนจอเปิด Desktop ปลายทาง ไม่นับจำนวนครั้งล่วงหน้า: ตอนถือหน้าต่างอยู่ ระบบข้าม Space ของแอปเต็มจอให้เอง
        // (ทดลอง 17 ธ.ค. 69: Desktop 1 → 3 ที่มีแอปเต็มจอคั่น กดตามจำนวน Space แล้วเลยไปถึง Desktop 4)
        let reached = scroll(display.id, to: display.desktops[job.desk.index])
        mouse(.leftMouseUp, held)
        // แอปที่ลากหน้าต่างเอง (Edge, VS Code) ใช้เวลาหลังปล่อยกว่าจะลง Desktop ใหม่ และยังตั้งตำแหน่งเองอีกรอบตอนจบการลาก
        // (ทดลอง 17 ธ.ค. 69: เช็คที่ 0.3 วินาที VS Code ยังไม่ลง · Edge ลงแล้วแต่ตำแหน่งค้างที่จุดลาก ห่างไป 18 pt)
        let landed = wait(1.5) { Spaces.desk(of: job.id, in: Spaces.displays()) == job.desk }
        if landed {
            // ตั้งกลับตำแหน่งที่อ่านก่อนจับ (การจับลากทำให้หน้าต่างเลื่อนไปเท่าระยะที่ลาก) แล้วดูซ้ำว่าแอปไม่ได้ย้ายกลับไปที่จุดลาก
            // ไม่ใช้ตำแหน่งจากรายการหน้าต่างของระบบ: ถ้าอ่านตอนจอกำลังเลื่อน Desktop จะได้ตำแหน่งที่เลื่อนไปตามภาพ (เจอ 18 ธ.ค. 69)
            for _ in 0..<3 {
                Thread.sleep(forTimeInterval: 0.3)
                if let now = Spaces.bounds(of: job.id), abs(now.minX - frame.minX) < 2, abs(now.minY - frame.minY) < 2 { break }
                window.setFrame(frame)
            }
        }
        return landed ? nil : (reached ? "ปล่อยแล้วหน้าต่างไม่ได้อยู่ Desktop ปลายทาง" : "กดคีย์ลัดแล้วหน้าจอไม่เลื่อน Desktop")
    }

    /// บทบาทที่กดค้างได้โดยไม่เกิดอะไร (พื้นที่เปล่า / ชื่อหน้าต่าง) — นอกนั้นถือเป็นปุ่ม แท็บ หรือช่องพิมพ์
    private static let passive: Set<String> = ["Window", "Toolbar", "StaticText", "Group", "SplitGroup", "TabGroup"]

    /// จุดบนแถบชื่อที่กดค้างแล้วไม่ไปโดนปุ่ม แท็บ หรือช่องพิมพ์ (กดเมาส์ลงแล้วยกเลิกไม่ได้ จึงต้องเลือกให้ถูกก่อนกด)
    /// ต้องผ่านสองด่าน เพราะแต่ละแอปบอกข้อมูลคนละทาง (ทดลอง 17 ธ.ค. 69):
    /// - ไล่ดูของในแถบบนของหน้าต่าง แล้วเลี่ยงกรอบของปุ่ม/แท็บ — Edge บอกแท็บทางนี้ทางเดียว (ถามตามจุดได้แค่ "กลุ่ม")
    /// - ถามระบบว่าใต้จุดนั้นเป็นอะไร และเป็นของหน้าต่างนี้จริง — VS Code (Electron) บอกทางนี้ หลังขอให้เปิดข้อมูลชั่วคราว
    static func grip(on window: AXWindow, frame: CGRect) -> CGPoint? {
        let strip = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: 40)
        var controls: [CGRect] = []
        var informative = false   // เห็นของที่ลึกกว่าปุ่มปิด/ย่อ/ขยาย = แอปบอกโครงของแถบบนมาแล้ว
        var visited = 0
        func walk(_ element: AXUIElement, _ depth: Int) {
            visited += 1
            guard depth <= 12, visited < 400 else { return }
            func value(_ name: String) -> CFTypeRef? {
                var value: CFTypeRef?
                return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
            }
            var box = CGRect.zero
            if let p = value(kAXPositionAttribute), let s = value(kAXSizeAttribute),
               CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() {
                AXValueGetValue(p as! AXValue, .cgPoint, &box.origin)
                AXValueGetValue(s as! AXValue, .cgSize, &box.size)
            }
            guard depth == 0 || box.intersects(strip) else { return }
            let role = (value(kAXRoleAttribute) as? String ?? "").replacingOccurrences(of: "AX", with: "")
            if depth > 0, !passive.contains(role) {
                controls.append(box)
                if depth > 1 { informative = true }
                return   // ของข้างในปุ่มไม่ต้องดูต่อ
            }
            for child in (value(kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(child, depth + 1) }
        }
        walk(window.element, 0)

        // แอปตระกูล Electron ไม่บอกอะไรจนกว่าจะขอ (AXManualAccessibility เป็นช่องทางที่ Electron เตรียมไว้ให้) — เปิดชั่วคราว
        let app = AXUIElementCreateApplication(window.pid)
        let opened = !informative
            && AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success
        if opened { Thread.sleep(forTimeInterval: 0.8) }
        defer {
            if opened { AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanFalse) }
        }

        var fallback: CGPoint?
        for dy in [14.0, 6, 22] {
            for fraction in [0.5, 0.3, 0.7, 0.15, 0.85] {
                let point = CGPoint(x: frame.minX + frame.width * fraction, y: frame.minY + dy)
                guard !controls.contains(where: { $0.insetBy(dx: -4, dy: -4).contains(point) }) else { continue }
                let hit = Spaces.element(at: point)
                guard hit.window == window, passive.contains(hit.role) else { continue }
                if hit.role != "Group" { return point }   // ตัวหน้าต่าง แถบเครื่องมือ ชื่อหน้าต่าง = แน่ใจกว่ากลุ่มเปล่า
                if fallback == nil { fallback = point }
            }
        }
        return fallback
    }

    /// เลื่อนจอ `display` ไป Desktop ลำดับ `index` (นับจาก 0) โดยไม่พาหน้าต่างไปด้วย — เมาส์ถูกย้ายไปจอนั้นชั่วครู่
    /// เพราะคีย์ลัดมีผลกับจอที่เมาส์อยู่
    static func show(desktop index: Int, on display: String) -> Bool {
        guard blocker == nil, let bounds = Spaces.bounds(ofDisplay: display),
              let spaces = Spaces.displays().first(where: { $0.id == display }), index >= 0, index < spaces.desktops.count
        else { return false }
        let home = cursor
        if !bounds.contains(home) {
            mouse(.mouseMoved, CGPoint(x: bounds.midX, y: bounds.midY))
            Thread.sleep(forTimeInterval: 0.1)
        }
        let done = scroll(display, to: spaces.desktops[index])
        CGWarpMouseCursorPosition(home)
        return done
    }

    /// กดคีย์ลัดจนจอ `display` เปิด Space ที่ต้องการ (เมาส์ต้องอยู่บนจอนั้นแล้ว)
    @discardableResult
    private static func scroll(_ display: String, to space: Int) -> Bool {
        for _ in 0..<16 {   // กันวนไม่จบ ถ้าระบบไม่ยอมหยุดที่ Space นั้น
            guard let current = Spaces.displays().first(where: { $0.id == display }),
                  let position = current.all.firstIndex(of: current.currentSpace),
                  let target = current.all.firstIndex(of: space), position != target else { break }
            guard step(right: position < target, display: display) else { return false }
        }
        return Spaces.displays().first { $0.id == display }?.currentSpace == space
    }

    /// กด ⌃← / ⌃→ หนึ่งครั้ง แล้วรอจนจอนั้นเลื่อนไป Desktop ถัดไปจริง
    private static func step(right: Bool, display: String) -> Bool {
        func current() -> Int? { Spaces.displays().first { $0.id == display }?.currentSpace }
        let before = current()
        // ปุ่มลูกศรจริงส่งธง fn + numeric pad มาด้วย ไม่ใส่ระบบไม่รับเป็นคีย์ลัด (ทดลอง 17 ธ.ค. 69 · macOS 27.3)
        // ตอนปล่อยปุ่มต้องไม่มีธง ⌃ ค้าง — ระบบจำธงจากเหตุการณ์คีย์ล่าสุด ถ้าค้าง คลิกถัดไป (ของเราและของผู้ใช้) จะกลายเป็น
        // ⌃-คลิก = คลิกขวา และจับแถบชื่อไม่ติด (เจอจริง 17 ธ.ค. 69: พาสำเร็จครั้งแรก แล้วจับไม่ติดอีกเลยจนผู้ใช้กดคีย์บอร์ด)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: right ? 124 : 123, keyDown: down)
            event?.flags = down ? [.maskControl, .maskSecondaryFn, .maskNumericPad] : []
            event?.post(tap: .cghidEventTap)
        }
        releaseModifiers()
        guard wait(1.5, { current() != before }) else { return false }
        Thread.sleep(forTimeInterval: 0.5)   // ให้ภาพเลื่อนจบก่อนกดครั้งต่อไปหรือปล่อยเมาส์
        return true
    }

    /// บอกระบบว่าปุ่ม ⌃ และ fn ถูกปล่อยแล้ว — กันธงตัวดัดแปลงจากคีย์ลัดที่เราจำลองค้างอยู่ในระบบ
    static func releaseModifiers() {
        for key: CGKeyCode in [59, 63] {   // control, fn
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            event?.type = .flagsChanged
            event?.flags = []
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func wait(_ seconds: TimeInterval, _ done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if done() { return true }
            Thread.sleep(forTimeInterval: 0.03)
        }
        return done()
    }

    private static func mouse(_ type: CGEventType, _ point: CGPoint) {
        let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.flags = []   // ไม่รับธงตัวดัดแปลงที่ค้างในระบบ (ดู step)
        if type == .leftMouseDown { gesture += 1 }
        // ให้เหมือนเหตุการณ์จากเมาส์จริง: เลขชุดเดียวกันตลอดการกดหนึ่งครั้ง แรงกด และจำนวนคลิก — ไม่ใส่ แอป Electron
        // (VS Code) ไม่ยอมให้ลากหน้าต่าง ทั้งที่แถบชื่อปกติและ Edge ลากได้ (ทดลอง 17 ธ.ค. 69)
        if type != .mouseMoved {
            event?.setIntegerValueField(.mouseEventNumber, value: gesture)
            event?.setIntegerValueField(.mouseEventClickState, value: 1)
            event?.setDoubleValueField(.mouseEventPressure, value: type == .leftMouseUp ? 0 : 1)
        }
        event?.post(tap: .cghidEventTap)
        parked = point
    }

    /// อ่านอย่างเดียว ไว้ตรวจปัญหา: หน้าต่างที่ Accessibility เห็น อยู่ Desktop ไหน และใต้แถบบนสุดแต่ละจุดเป็นอะไร
    /// (บทบาทในวงเล็บ = จุดนั้นเป็นของหน้าต่างอื่นที่บังอยู่)
    static func probe() {
        let displays = Spaces.displays()
        let summary = displays.map { "\($0.id.prefix(8)) มี \($0.desktops.count) เปิด \($0.current.map { String($0 + 1) } ?? "เต็มจอ")" }
        log.notice("จอ: \(summary.joined(separator: " | "), privacy: .public) · พาได้ไหม: \(blocker ?? "ได้", privacy: .public)")
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let seen = Set(AXWindow.all(pid: app.processIdentifier, timeout: 1).compactMap { Spaces.windowID($0) })
            let extra = Spaces.places(pids: [app.processIdentifier]).filter { !seen.contains($0.key) }
                .map { "D\($0.value.desk.index + 1) \(Int($0.value.frame.width))x\(Int($0.value.frame.height))" }.sorted()
            if !extra.isEmpty {
                log.notice("\(app.localizedName ?? "?", privacy: .public): ระบบเห็นอีก \(extra.count) บานที่ Accessibility ไม่เห็นตอนนี้ · \(extra.joined(separator: " "), privacy: .public)")
            }
            for window in AXWindow.all(pid: app.processIdentifier, timeout: 1) {
                guard let frame = window.frame else { continue }
                let id = Spaces.windowID(window)
                let desk = id.flatMap { Spaces.desk(of: $0, in: displays) }
                let rows = [6.0, 14, 22].map { dy in
                    "y\(Int(dy)): " + [0.15, 0.3, 0.5, 0.7, 0.85].map { fraction in
                        let hit = Spaces.element(at: CGPoint(x: frame.minX + frame.width * fraction, y: frame.minY + dy))
                        return hit.window == window ? hit.role : "(\(hit.role))"
                    }.joined(separator: ",")
                }
                let grip = grip(on: window, frame: frame).map { "\(Int($0.x - frame.minX)),\(Int($0.y - frame.minY))" } ?? "ไม่มี"
                log.notice("\(app.localizedName ?? "?", privacy: .public) pid \(app.processIdentifier) wid \(id ?? 0) desk \(desk.map { String($0.index + 1) } ?? "-", privacy: .public) · จุดจับ \(grip, privacy: .public) · \(rows.joined(separator: " · "), privacy: .public)")
            }
        }
    }
}

/// ป้ายบอกสั้น ๆ กลางล่างของจอหลัก ระหว่างที่ Puri Tatami ใช้เมาส์เอง — เห็นได้ทุก Desktop
/// (วางไว้ล่างจอ เพราะแถบชื่อหน้าต่างที่เราต้องจับแทบไม่เคยอยู่ตรงนั้น)
enum Notice {
    private static var window: NSWindow?

    static func show(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = CGSize(width: label.frame.width + 36, height: label.frame.height + 20)
        let box = NSView(frame: CGRect(origin: .zero, size: size))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        box.layer?.cornerRadius = size.height / 2
        label.setFrameOrigin(CGPoint(x: 18, y: 10))
        box.addSubview(label)

        let screen = NSScreen.screens.first?.visibleFrame ?? .zero
        let panel = window ?? NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = box
        panel.setFrame(CGRect(x: screen.midX - size.width / 2, y: screen.minY + 28, width: size.width, height: size.height),
                       display: true)
        panel.orderFrontRegardless()
        window = panel
    }

    static func hide() { window?.orderOut(nil) }
}
