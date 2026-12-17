import AppKit
import OSLog

/// พาหน้าต่างไป Desktop (Space) อื่น
///
/// macOS ไม่มีคำสั่งให้แอปย้ายหน้าต่างของแอปอื่นข้าม Desktop (ดู README หัวข้อ Desktop) จึงทำแบบที่คนทำ:
/// จับแถบชื่อหน้าต่างค้างไว้ แล้วกดคีย์ลัด "เลื่อนไป Desktop ซ้าย/ขวา" ของ Mission Control (⌃← / ⌃→) หน้าต่างจะติดไปด้วย
/// ระหว่างนั้นเมาส์ถูกใช้และหน้าจอสลับ Desktop ให้เห็น — ทุกฟังก์ชันที่ส่งเมาส์/คีย์ต้องเรียกนอก main thread (รอเป็นจังหวะ)
enum SpaceMover {
    struct Job {
        var window: AXWindow
        var id: CGWindowID
        var desk: Desk
        /// ตำแหน่งที่ต้องตั้งคืนหลังพาไปถึง (การจับลากทำให้หน้าต่างขยับ)
        var frame: CGRect
    }

    /// กำลังจำลองเมาส์อยู่ — ตัวจับการลากและตัวจำตำแหน่งต้องไม่ถือว่าเป็นการลากของผู้ใช้ (อ่าน/เขียนบน main thread)
    private(set) static var busy = false
    private static let log = Logger(subsystem: "com.purivaro.puritidy", category: "spaces")
    private static let source = CGEventSource(stateID: .hidSystemState)
    /// ระยะที่ลากเพื่อดูว่าหน้าต่างขยับตามจริงไหม (pt)
    private static let nudge: CGFloat = 8
    /// จุดล่าสุดที่เราวางเมาส์ไว้ — ถ้าเมาส์ไม่อยู่ตรงนี้แล้ว แปลว่าผู้ใช้ขยับเอง
    private static var parked = CGPoint.zero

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
            Notice.show("PuriTidy กำลังพาหน้าต่างกลับ Desktop เดิม · ขยับเมาส์เพื่อหยุด")
        }
        var moved = 0
        var left: [Job] = []
        for (index, job) in jobs.enumerated() {
            if cancelled() || screenLocked || userMovedMouse {
                log.notice("หยุดพาหน้าต่าง: ผู้ใช้ขยับเมาส์หรือจอกำลังพัก · เหลือ \(jobs.count - index) บาน")
                left += jobs[index...]
                break
            }
            let app = NSRunningApplication(processIdentifier: job.window.pid)?.localizedName ?? "?"
            if let problem = carry(job) {
                log.notice("พา \(app, privacy: .public) ไม่ได้: \(problem, privacy: .public)")
                left.append(job)
            } else {
                log.notice("พา \(app, privacy: .public) ไป Desktop \(job.desk.index + 1) แล้ว")
                moved += 1
            }
        }
        if !userMovedMouse {
            front?.activate()
            CGWarpMouseCursorPosition(home)
        }
        DispatchQueue.main.sync {
            busy = false
            Notice.hide()
        }
        return (moved, left)
    }

    /// พาหน้าต่างบานเดียว — คืนเหตุผลถ้าไม่สำเร็จ (ทุกทางออกปล่อยเมาส์และพาหน้าจอกลับ Desktop เดิมแล้ว)
    private static func carry(_ job: Job) -> String? {
        let displays = Spaces.displays()
        guard let display = displays.first(where: { $0.id == job.desk.display }),
              job.desk.index < display.desktops.count else { return "ไม่มี Desktop ปลายทางแล้ว" }
        guard let now = Spaces.desk(of: job.id, in: displays) else { return "อ่าน Desktop ของหน้าต่างไม่ได้" }
        if now == job.desk { return nil }
        guard now.display == display.id, now.index == display.current else {
            return "หน้าต่างไม่ได้อยู่บน Desktop ที่จอปลายทางเปิดอยู่"
        }
        guard let from = display.all.firstIndex(of: display.currentSpace),
              let to = display.all.firstIndex(of: display.desktops[job.desk.index]) else { return "อ่านลำดับ Desktop ไม่ได้" }
        let right = to > from

        // ยกหน้าต่างขึ้นบนสุดก่อน ไม่งั้นจุดที่จะจับอาจเป็นของหน้าต่างอื่น
        NSRunningApplication(processIdentifier: job.window.pid)?.activate()
        AXUIElementPerformAction(job.window.element, kAXRaiseAction as CFString)
        Thread.sleep(forTimeInterval: 0.35)
        guard let frame = job.window.frame, let grip = grip(on: job.window, frame: frame) else {
            return "หาจุดจับที่ปลอดภัยบนแถบชื่อไม่ได้"
        }
        guard let before = Spaces.bounds(of: job.id) else { return "อ่านตำแหน่งหน้าต่างไม่ได้" }
        let held = CGPoint(x: grip.x + nudge, y: grip.y)
        mouse(.mouseMoved, grip)
        Thread.sleep(forTimeInterval: 0.06)
        mouse(.leftMouseDown, grip)
        Thread.sleep(forTimeInterval: 0.12)
        mouse(.leftMouseDragged, CGPoint(x: grip.x + nudge / 2, y: grip.y))
        Thread.sleep(forTimeInterval: 0.05)
        mouse(.leftMouseDragged, held)
        // หน้าต่างต้องขยับตามระยะที่ลาก — ไม่ตาม = จับโดนอย่างอื่น (แท็บ ปุ่ม) ปล่อยทันที ไม่กดคีย์ลัด
        let follows = wait(0.4) { Spaces.bounds(of: job.id).map { abs($0.minX - before.minX - nudge) <= 3 } ?? false }
        guard follows else {
            mouse(.leftMouseUp, held)
            let shift = Spaces.bounds(of: job.id).map { "\(Int($0.minX - before.minX)),\(Int($0.minY - before.minY))" } ?? "?"
            return "จับแล้วหน้าต่างไม่ขยับตาม (จุด \(Int(grip.x - frame.minX)),\(Int(grip.y - frame.minY)) จากมุมหน้าต่าง · ขยับไป \(shift))"
        }
        var reached = true
        for _ in 0..<abs(to - from) where reached { reached = step(right: right, display: display.id) }
        mouse(.leftMouseUp, held)
        Thread.sleep(forTimeInterval: 0.3)
        let landed = Spaces.desk(of: job.id, in: Spaces.displays()) == job.desk
        if landed { job.window.setFrame(job.frame) }
        // พาหน้าจอกลับ Desktop ที่เปิดอยู่เดิม (เมาส์ยังอยู่บนจอนี้ คีย์ลัดจึงมีผลกับจอนี้)
        scroll(display.id, to: display.all[from])
        return landed ? nil : (reached ? "ปล่อยแล้วหน้าต่างไม่ได้อยู่ Desktop ปลายทาง" : "กดคีย์ลัดแล้วหน้าจอไม่เลื่อน Desktop")
    }

    /// จุดบนแถบชื่อที่กดค้างแล้วไม่ไปโดนปุ่ม แท็บ หรือช่องพิมพ์ — ต้องเป็นของหน้าต่างนี้ และเป็นพื้นที่เปล่าตาม Accessibility
    /// (กดเมาส์ลงแล้วยกเลิกไม่ได้ จึงเลือกก่อนกด: ตัวหน้าต่าง/แถบเครื่องมือ/ชื่อหน้าต่างก่อน แล้วค่อยกลุ่มเปล่า)
    private static func grip(on window: AXWindow, frame: CGRect) -> CGPoint? {
        let rank = ["Window": 0, "Toolbar": 0, "StaticText": 0, "Group": 1, "SplitGroup": 1]
        var fallback: CGPoint?
        for dy in [6.0, 14, 22] {
            for fraction in [0.5, 0.3, 0.7, 0.15, 0.85] {
                let point = CGPoint(x: frame.minX + frame.width * fraction, y: frame.minY + dy)
                guard point.x > frame.minX + 84 else { continue }   // ปุ่มปิด/ย่อ/ขยาย
                let hit = Spaces.element(at: point)
                guard hit.window == window, let rank = rank[hit.role] else { continue }
                if rank == 0 { return point }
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
        while let current = Spaces.displays().first(where: { $0.id == display }),
              let position = current.all.firstIndex(of: current.currentSpace),
              let target = current.all.firstIndex(of: space), position != target {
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

/// ป้ายบอกสั้น ๆ กลางล่างของจอหลัก ระหว่างที่ PuriTidy ใช้เมาส์เอง — เห็นได้ทุก Desktop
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
