import AppKit
import OSLog

/// จำว่าหน้าต่างไหนอยู่ตรงไหน แล้วจัดคืนเมื่อจอกลับมา (ตื่นจากพักจอ / ปลดล็อก / ต่อจอใหม่)
///
/// macOS ย้ายหน้าต่างไปกองจอเดียวตอนจอนอกดับ แล้วมักย้ายกลับไม่ครบตอนจอติด — กันจำผิดด้วยหลัก 3 ข้อ:
/// 1. จำแยกตาม "การจัดวางจอ" (จอเดียว / สองจอ …) ตำแหน่งตอนจอไม่ครบจึงไม่มีวันทับตำแหน่งตอนจอครบ
/// 2. ระบุหน้าต่างด้วยตัวหน้าต่างเอง (AXUIElement) ไม่ใช่ชื่อหรือลำดับ จึงไม่สลับกันแม้ชื่อซ้ำ
/// 3. หยุดจำตั้งแต่จอเริ่มเปลี่ยนจนจัดคืนเสร็จ ทิ้งภาพที่จอเปลี่ยนระหว่างอ่าน (ดู `keeps`)
///    และทิ้งภาพที่เพิ่งจำก่อนจอเปลี่ยนไม่กี่วินาที (อาจจำตอนกำลังรวน)
final class WindowKeeper: NSObject {
    private struct Snapshot {
        var frames: [AXWindow: CGRect]
        var date: Date
        /// จำตอนได้สัญญาณ "จอกำลังจะพัก/ล็อก" — เป็นภาพสุดท้ายก่อนจอดับจริง ไม่ทิ้งแม้เพิ่งจำ
        var trusted: Bool
    }

    private var snapshots: [String: (current: Snapshot, previous: Snapshot?)] = [:]
    private var asleep = false
    private var locked = false
    /// จอเพิ่งเปลี่ยน ยังไม่ได้จัดคืน — ห้ามจำ (ตำแหน่งตอนนี้คือตำแหน่งที่ระบบย้ายมั่ว)
    private var pendingRestore = false
    private var generation = 0
    private var restoreWork: DispatchWorkItem?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var loggedFirstCapture = false
    private let queue = DispatchQueue(label: "com.purivaro.puritidy.keeper", qos: .utility)
    private let log = Logger(subsystem: "com.purivaro.puritidy", category: "keeper")

    /// จำซ้ำทุกกี่วินาทีตอนใช้งานปกติ (ตอนจอกำลังจะพักจำอีกรอบทันที)
    private let interval: TimeInterval = 30
    /// รอให้จอนิ่งก่อนจัดคืน — จอนอกมักกลับมาทีละจอ
    private let settleDelay: TimeInterval = 2

    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            isEnabled ? start() : stop()
        }
    }

    private func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ handler: @escaping (WindowKeeper) -> Void) {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                if let self { handler(self) }
            })
        }
        on(NSWorkspace.screensDidSleepNotification) { $0.goingDark("จอพัก") { $0.asleep = true } }
        on(NSWorkspace.willSleepNotification) { $0.goingDark("เครื่องจะหลับ") { $0.asleep = true } }
        on(NSWorkspace.screensDidWakeNotification) { $0.asleep = false; $0.displaysChanged("จอตื่น") }
        on(NSWorkspace.didWakeNotification) { $0.asleep = false; $0.displaysChanged("เครื่องตื่น") }
        // แอปแถบเมนูแทบไม่เคยเป็นแอปหน้าสุด — ถ้าไม่ขอ deliverImmediately ระบบจะเก็บสัญญาณล็อกไว้ส่งทีหลัง
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(screenLocked), name: .init("com.apple.screenIsLocked"),
                                object: nil, suspensionBehavior: .deliverImmediately)
        distributed.addObserver(self, selector: #selector(screenUnlocked), name: .init("com.apple.screenIsUnlocked"),
                                object: nil, suspensionBehavior: .deliverImmediately)
        // จอถูกถอด ต่อ ย้าย หรือเปลี่ยนจอหลัก — ใช้ของ CoreGraphics เพราะบอกทุกครั้งที่จอเปลี่ยนจริง
        // (didChangeScreenParameters ของ AppKit ยิงตอน Dock เปลี่ยนขนาดด้วย และรวบเหตุการณ์ถอดแล้วต่อเร็ว ๆ เป็นครั้งเดียว)
        CGDisplayRegisterReconfigurationCallback(Self.reconfigured, Unmanaged.passUnretained(self).toOpaque())

        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.capture() }
        timer.tolerance = interval / 3   // ให้ระบบรวบไปปลุกพร้อมงานอื่นได้
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        capture()
    }

    private func stop() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        DistributedNotificationCenter.default().removeObserver(self)
        CGDisplayRemoveReconfigurationCallback(Self.reconfigured, Unmanaged.passUnretained(self).toOpaque())
        timer?.invalidate()
        timer = nil
        restoreWork?.cancel()
        snapshots.removeAll()
        pendingRestore = false
    }

    private static let reconfigured: CGDisplayReconfigurationCallBack = { _, flags, info in
        guard !flags.contains(.beginConfigurationFlag), let info else { return }
        let keeper = Unmanaged<WindowKeeper>.fromOpaque(info).takeUnretainedValue()
        DispatchQueue.main.async { keeper.displaysChanged("จอเปลี่ยน") }
    }

    @objc private func screenLocked() {
        DispatchQueue.main.async { self.goingDark("ล็อกจอ") { $0.locked = true } }
    }

    @objc private func screenUnlocked() {
        DispatchQueue.main.async {
            self.locked = false
            self.displaysChanged("ปลดล็อก")
        }
    }

    /// จอกำลังจะพักหรือล็อก: จำภาพสุดท้ายไว้ก่อน แล้วหยุดจำจนกว่าจะกลับมา
    private func goingDark(_ event: String, _ mark: (WindowKeeper) -> Void) {
        guard isEnabled else { return }
        log.notice("\(event, privacy: .public) · จอ \(Self.displaySignature(), privacy: .public)")
        capture(trusted: true)
        mark(self)
    }

    /// จำตำแหน่งหน้าต่างทั้งหมดตอนนี้ ไว้กับการจัดวางจอปัจจุบัน
    func capture(trusted: Bool = false, completion: (() -> Void)? = nil) {
        guard isEnabled, AXIsProcessTrusted(), !pendingRestore, !asleep, !locked else {
            completion?()
            return
        }
        let signature = Self.displaySignature()
        let ignored = Set(Settings.shared.ignored)
        let pids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !ignored.contains($0.bundleIdentifier ?? "") }
            .map(\.processIdentifier)
        // หน้าต่างที่เคยจำไว้แต่ไม่อยู่ในรายการรอบนี้ (เช่นอยู่อีก Desktop) — ถ้ายังมีตัวตนก็จำต่อ
        let known = snapshots[signature].map { Array($0.current.frames.keys) } ?? []
        let started = Date()
        let generation = generation
        queue.async { [weak self] in
            var frames: [AXWindow: CGRect] = [:]
            for window in pids.flatMap(AXWindow.all(pid:)) + known where frames[window] == nil {
                if let frame = window.frame, !window.isFullscreen { frames[window] = frame }
            }
            let after = Self.displaySignature()
            DispatchQueue.main.async {
                defer { completion?() }
                guard let self, self.isEnabled else { return }
                let keep = Self.keeps(before: signature, after: after, trusted: trusted,
                                      displaysChanged: self.pendingRestore || generation != self.generation)
                guard keep, !frames.isEmpty else {
                    // ภาพก่อนจอพักที่ถูกทิ้งต้องเห็นใน log — ไม่งั้นตื่นมาจัดคืนผิดแล้วไม่รู้ว่าเพราะอะไร
                    if trusted {
                        self.log.notice("ทิ้งภาพก่อนจอพัก/ล็อก · อ่านได้ \(frames.count) หน้าต่าง · จอ \(signature, privacy: .public) → \(after.isEmpty ? "(ดับหมด)" : after, privacy: .public)")
                    }
                    return
                }
                let snapshot = Snapshot(frames: frames, date: Date(), trusted: trusted)
                self.snapshots[signature] = (snapshot, self.snapshots[signature]?.current)
                if trusted || !self.loggedFirstCapture {
                    self.loggedFirstCapture = true
                    let ms = Int(Date().timeIntervalSince(started) * 1000)
                    self.log.notice("จำ \(frames.count) หน้าต่าง\(trusted ? " ก่อนจอพัก/ล็อก" : "", privacy: .public) · \(ms) ms · จอ \(signature, privacy: .public)")
                }
            }
        }
    }

    /// จอเปลี่ยน (ดับ ติด ถอด ต่อ ตื่น ปลดล็อก): หยุดจำ รอให้จอนิ่ง แล้วจัดคืนตามที่จำไว้สำหรับการจัดวางจอนั้น
    private func displaysChanged(_ event: String) {
        guard isEnabled else { return }
        // จอเปลี่ยนหนึ่งครั้งระบบแจ้งมาหลายรอบ (รอบละจอ) — บันทึกเฉพาะรอบแรกของชุด
        if !pendingRestore || event != "จอเปลี่ยน" {
            log.notice("\(event, privacy: .public) · จอ \(Self.displaySignature(), privacy: .public) · พัก \(self.asleep) ล็อก \(self.locked)")
        }
        pendingRestore = true
        generation += 1
        // ภาพที่จำก่อนหน้านี้ไม่กี่วินาทีอาจจำตอนระบบเริ่มย้ายหน้าต่างไปแล้ว — ถอยไปใช้ภาพก่อนหน้า
        let cutoff = Date().addingTimeInterval(-5)
        for (signature, pair) in snapshots where !pair.current.trusted && pair.current.date > cutoff {
            if let previous = pair.previous { snapshots[signature] = (previous, nil) }
        }
        restoreWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.restore() }
        restoreWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay, execute: work)
    }

    /// ย้ายหน้าต่างที่ไม่อยู่ตรงที่จำไว้กลับที่เดิม
    func restore(completion: (() -> Void)? = nil) {
        let generation = generation
        let signature = Self.displaySignature()
        func finish() {
            if generation == self.generation { pendingRestore = false }   // ถ้าจอเปลี่ยนอีกระหว่างนี้ ให้รอบใหม่เป็นคนปลด
            completion?()
        }
        guard isEnabled, AXIsProcessTrusted(), let snapshot = snapshots[signature]?.current else {
            log.notice("จอ \(signature, privacy: .public) · ยังไม่เคยจำตำแหน่งสำหรับการจัดวางจอนี้")
            return finish()
        }
        queue.async { [weak self] in
            func pass() -> Int {
                var moved = 0
                for (window, saved) in snapshot.frames {
                    guard let now = window.frame, !now.isClose(to: saved), !window.isFullscreen else { continue }
                    window.setFrame(saved)
                    moved += 1
                }
                return moved
            }
            let moved = pass()
            if moved > 0 {
                // บางแอปยังบีบขนาดตามจอที่หน้าต่างเพิ่งจากมา ตั้งซ้ำอีกรอบหลังย้ายเสร็จ (แบบเดียวกับตอนย้ายจอ)
                Thread.sleep(forTimeInterval: 0.5)
                _ = pass()
            }
            DispatchQueue.main.async {
                self?.log.notice("จัดคืน \(moved) จาก \(snapshot.frames.count) หน้าต่าง · จอ \(signature, privacy: .public)")
                finish()
            }
        }
    }

    /// ภาพที่อ่านมาควรเก็บไหม — `before`/`after` = การจัดวางจอตอนเริ่มอ่านและตอนอ่านเสร็จ
    /// จอเปลี่ยนระหว่างอ่าน = บางบานอาจถูกระบบย้ายไปแล้ว ทิ้งทั้งชุด
    /// ยกเว้นภาพก่อนจอพัก/ล็อกที่จอ "ดับหมด" ระหว่างอ่าน: ไม่มีจอเหลือให้ระบบย้ายหน้าต่างไป ตำแหน่งที่อ่านได้จึงยังเป็นของจริง
    /// (จอพักจริงรายการจอว่างภายในเสี้ยววินาที ถ้าไม่ยกเว้น ภาพสุดท้ายก่อนจอดับจะถูกทิ้งทุกครั้ง — เจอ 17 ธ.ค. 69)
    static func keeps(before: String, after: String, trusted: Bool, displaysChanged: Bool) -> Bool {
        guard !displaysChanged, !before.isEmpty else { return false }
        return after == before || (trusted && after.isEmpty)
    }

    /// การจัดวางจอตอนนี้ อ่านสดจาก CoreGraphics (ไม่รอ AppKit อัปเดต) เช่น "-3440,-214,3440x1440 0,0,1920x1080"
    static func displaySignature() -> String {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.prefix(Int(count)).map(CGDisplayBounds)
            .sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
            .map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width))x\(Int($0.height))" }
            .joined(separator: " ")
    }
}
