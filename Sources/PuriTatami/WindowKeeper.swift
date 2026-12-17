import AppKit
import OSLog

/// จำว่าหน้าต่างไหนอยู่ตรงไหน แล้วจัดคืนเมื่อจอกลับมา (ตื่นจากพักจอ / ปลดล็อก / ต่อจอใหม่)
///
/// macOS ย้ายหน้าต่างไปกองจอเดียวตอนจอนอกดับ แล้วมักย้ายกลับไม่ครบตอนจอติด — กันจำผิดด้วยหลัก 4 ข้อ:
/// 1. จำแยกตาม "การจัดวางจอ" (จอเดียว / สองจอ …) ตำแหน่งตอนจอไม่ครบจึงไม่มีวันทับตำแหน่งตอนจอครบ
/// 2. ระบุหน้าต่างด้วยตัวหน้าต่างเอง (AXUIElement) ไม่ใช่ชื่อหรือลำดับ จึงไม่สลับกันแม้ชื่อซ้ำ
/// 3. จำทันทีหลังหน้าต่างถูกย้าย (ปล่อยเมาส์ / Puri Tatami จัดให้) + ตามรอบ — ไม่รอสัญญาณจอพัก
///    เพราะตอนสัญญาณนั้นมาถึง ระบบไม่ให้อ่านหน้าต่างแล้ว (อ่านได้ 0 บานทุกครั้ง — พักจอจริง 17 ธ.ค. 69)
/// 4. หยุดจำตั้งแต่จอพัก/ล็อก หรือจอเริ่มเปลี่ยน จนจัดคืนเสร็จ และตอนจอเปลี่ยนกะทันหัน (ถอดสาย) ถอยไปใช้ภาพที่
///    เก่ากว่า `rollback` วินาที (ภาพที่เพิ่งจำอาจจำตอนระบบเริ่มย้ายไปแล้ว) — ภาพล่าสุดตอนจอพัก/ล็อกไม่ถูกถอย
final class WindowKeeper: NSObject {
    static let shared = WindowKeeper()

    private struct Snapshot {
        var frames: [AXWindow: CGRect]
        /// หน้าต่างทุกบานบนทุก Desktop ตามที่ระบบรายงาน — ใช้พากลับ Desktop เดิม
        var places: [CGWindowID: Place]
        var date: Date
        /// เป็นภาพล่าสุดตอนได้สัญญาณ "จอพัก/ล็อก" = ภาพสุดท้ายก่อนจอดับ ไม่ถูกถอยแม้เพิ่งจำ
        var trusted = false
    }

    /// ภาพที่จำไว้ของแต่ละการจัดวางจอ เก่าไปใหม่ — เก็บภาพช่วง `rollback` วินาทีล่าสุด กับภาพล่าสุดที่เก่ากว่านั้นอีกหนึ่งภาพ
    private var snapshots: [String: [Snapshot]] = [:]
    private var asleep = false
    private var locked = false
    /// จอเพิ่งเปลี่ยน ยังไม่ได้จัดคืน — ห้ามจำ (ตำแหน่งตอนนี้คือตำแหน่งที่ระบบย้ายมั่ว)
    private var pendingRestore = false
    /// หน้าต่างที่ควรพากลับ Desktop เดิมแต่ยังไม่ได้พา (ผู้ใช้ขยับเมาส์ / หาจุดจับไม่ได้) — สั่งพาอีกรอบได้จากเมนู
    private var unreturned: [SpaceMover.Job] = []
    /// หน้าต่างที่ Accessibility เคยแสดงเป็นหน้าต่างปกติ (เติมทุกครั้งที่จำ) — ใช้กรองรายการของระบบ ซึ่งมีแผงลอย
    /// หน้าต่างซ่อน และหน้าต่าง 1×1 ของแอปปนอยู่ (17 ธ.ค. 69: Edge 5 บาน Finder 4 บาน ที่ Accessibility ไม่เคยแสดง)
    /// ต้องจำแยก เพราะหน้าต่างที่อยู่ Desktop ที่ไม่ได้เปิด Accessibility ไม่ตอบเลย จึงหลุดจาก `frames` ของภาพที่จำ
    private var confirmed: Set<CGWindowID> = []
    private var generation = 0
    private var restoreWork: DispatchWorkItem?
    private var moveWork: DispatchWorkItem?
    private var mouseMonitor: Any?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var loggedFirstCapture = false
    private let queue = DispatchQueue(label: "com.purivaro.puritidy.keeper", qos: .utility)
    private let log = Logger(subsystem: "com.purivaro.puritidy", category: "keeper")

    /// จำซ้ำทุกกี่วินาที — เผื่อหน้าต่างที่ถูกย้ายโดยไม่ผ่านเมาส์หรือ Puri Tatami (คีย์ลัดของแอปอื่น หน้าต่างเปิดใหม่)
    private let interval: TimeInterval = 30
    /// รอหลังหน้าต่างถูกย้ายก่อนจำ — ให้พ้นการตั้งซ้ำของตัวย้าย (0.15 วิ) และของชุดการจัดวาง (0.4 วิ)
    private let moveDelay: TimeInterval = 0.8
    /// ตอนจอเปลี่ยนกะทันหัน ไม่เชื่อภาพที่จำภายในกี่วินาทีก่อนหน้า
    private static let rollback: TimeInterval = 5
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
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

        // หน้าต่างถูกย้าย: Puri Tatami จัดให้ (คีย์ลัด เมนู ลากชนขอบ ชุดการจัดวาง) หรือผู้ใช้ลาก/ย่อขยายเองแล้วปล่อยเมาส์
        NotificationCenter.default.addObserver(self, selector: #selector(placed), name: .windowsPlaced, object: nil)
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            self?.windowsMoved("ปล่อยเมาส์")
        }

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
        NotificationCenter.default.removeObserver(self)
        mouseMonitor.map(NSEvent.removeMonitor)
        mouseMonitor = nil
        moveWork?.cancel()
        CGDisplayRemoveReconfigurationCallback(Self.reconfigured, Unmanaged.passUnretained(self).toOpaque())
        timer?.invalidate()
        timer = nil
        restoreWork?.cancel()
        snapshots.removeAll()
        pendingRestore = false
        unreturned = []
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

    /// จอพักหรือล็อกแล้ว: หยุดจำจนกว่าจะกลับมา — จำใหม่ตอนนี้ไม่ได้ (ระบบไม่ให้อ่านหน้าต่างแล้ว)
    /// ภาพล่าสุดที่มีจึงเป็นภาพสุดท้ายก่อนดับ ล็อกไว้ไม่ให้ถูกถอยตอนจอตื่น
    private func goingDark(_ event: String, _ mark: (WindowKeeper) -> Void) {
        guard isEnabled else { return }
        log.notice("\(event, privacy: .public) · จอ \(Self.displaySignature(), privacy: .public)")
        moveWork?.cancel()
        for key in snapshots.keys where !(snapshots[key]?.isEmpty ?? true) {
            snapshots[key]![snapshots[key]!.count - 1].trusted = true
        }
        mark(self)
    }

    @objc private func placed() { windowsMoved("Puri Tatami จัด") }

    /// หน้าต่างเพิ่งถูกย้าย: จำใหม่หลังนิ่งครู่หนึ่ง (ปล่อยเมาส์เกิดทุกคลิก จึงรวบเป็นครั้งเดียว)
    private func windowsMoved(_ reason: String) {
        guard isEnabled, !pendingRestore, !asleep, !locked, !SpaceMover.busy else { return }
        moveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.capture(reason) }
        moveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + moveDelay, execute: work)
    }

    /// จำตำแหน่งหน้าต่างทั้งหมดตอนนี้ ไว้กับการจัดวางจอปัจจุบัน
    func capture(_ reason: String = "ตามรอบ", completion: (() -> Void)? = nil) {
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
        let known = snapshots[signature]?.last.map { Array($0.frames.keys) } ?? []
        let started = Date()
        let generation = generation
        queue.async { [weak self] in
            var frames: [AXWindow: CGRect] = [:]
            for window in pids.flatMap({ AXWindow.all(pid: $0) }) + known where frames[window] == nil {
                if let frame = window.frame, !window.isFullscreen { frames[window] = frame }
            }
            let places = Spaces.places(pids: Set(pids))
            let listed = Set(frames.keys.compactMap { Spaces.windowID($0) })
            // จอเปลี่ยนระหว่างอ่าน = บางบานอาจถูกระบบย้ายไปแล้ว ทิ้งทั้งชุด
            let stable = Self.displaySignature() == signature
            DispatchQueue.main.async {
                defer { completion?() }
                // จอพัก/ล็อกระหว่างอ่าน = อาจอ่านได้ไม่ครบ (ตอนนั้นระบบไม่ให้อ่านหน้าต่าง) ทิ้งเช่นกัน
                // มีการจัดคืนเริ่มหลังเราเริ่มอ่าน (generation เปลี่ยน) = ที่อ่านมาอาจเป็นตำแหน่งก่อนจัดคืน ทิ้ง
                guard let self, self.isEnabled, stable, !frames.isEmpty, generation == self.generation,
                      !self.pendingRestore, !self.asleep, !self.locked else { return }
                self.confirmed = self.confirmed.union(listed).intersection(places.keys)   // ตัดบานที่ปิดไปแล้ว
                let now = Date()
                var list = self.snapshots[signature] ?? []
                list.append(Snapshot(frames: frames, places: places, date: now))
                self.snapshots[signature] = Self.pruned(list.map(\.date), now: now).map { list[$0] }
                let ms = Int(now.timeIntervalSince(started) * 1000)
                if !self.loggedFirstCapture {
                    self.loggedFirstCapture = true
                    self.log.notice("จำ \(frames.count) หน้าต่าง · \(ms) ms · จอ \(signature, privacy: .public)")
                } else {
                    self.log.debug("จำ \(frames.count) หน้าต่าง (ทุก Desktop \(places.count)) · \(reason, privacy: .public) · \(ms) ms")
                }
            }
        }
    }

    /// ภาพไหนควรเก็บต่อ (คืนลำดับใน `dates` ที่เรียงเก่าไปใหม่): ทุกภาพในช่วง `rollback` วินาทีล่าสุด
    /// กับภาพล่าสุดที่เก่ากว่านั้นอีกหนึ่งภาพ — ภาพนั้นคือภาพที่ถอยไปใช้เมื่อจอเปลี่ยนกะทันหัน
    static func pruned(_ dates: [Date], now: Date) -> [Int] {
        let recent = dates.indices.filter { now.timeIntervalSince(dates[$0]) < rollback }
        let older = dates.indices.last { now.timeIntervalSince(dates[$0]) >= rollback }
        return (older.map { [$0] } ?? []) + recent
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
        moveWork?.cancel()
        // ภาพที่จำก่อนหน้านี้ไม่กี่วินาทีอาจจำตอนระบบเริ่มย้ายหน้าต่างไปแล้ว — ถอยไปใช้ภาพที่เก่ากว่านั้น
        // (ภาพล่าสุดตอนจอพัก/ล็อกไม่ถอย: ตั้งแต่ตอนนั้นไม่มีการจำอีก · ไม่มีภาพเก่ากว่าเลย = ใช้ภาพที่มี)
        let cutoff = Date().addingTimeInterval(-Self.rollback)
        for (signature, list) in snapshots {
            let kept = list.filter { $0.trusted || $0.date <= cutoff }
            if !kept.isEmpty { snapshots[signature] = kept }
        }
        restoreWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.restore() }
        restoreWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay, execute: work)
    }

    /// ย้ายหน้าต่างที่ไม่อยู่ตรงที่จำไว้กลับที่เดิม
    func restore(completion: (() -> Void)? = nil) {
        generation += 1   // การจำที่อ่านค้างอยู่ตอนนี้ต้องไม่มาทับหลังจัดคืน
        let generation = generation
        let signature = Self.displaySignature()
        func finish() {
            if generation == self.generation { pendingRestore = false }   // ถ้าจอเปลี่ยนอีกระหว่างนี้ ให้รอบใหม่เป็นคนปลด
            completion?()
        }
        guard isEnabled, AXIsProcessTrusted(), let snapshot = snapshots[signature]?.last else {
            log.notice("จอ \(signature, privacy: .public) · ยังไม่เคยจำตำแหน่งสำหรับการจัดวางจอนี้")
            return finish()
        }
        // ตอนจอยังพักหรือล็อกอยู่ ห้ามส่งเมาส์/คีย์ (จะไปกดบนหน้าล็อก) — รอบจัดคืนหลังปลดล็อกจะพาเอง
        let carry = Settings.shared.keepDesktops && !asleep && !locked
        let confirmed = confirmed
        queue.async { [weak self] in
            func pass() -> [String] {
                var moved: [String] = []
                for (window, saved) in snapshot.frames {
                    guard let now = window.frame, !now.isClose(to: saved), !window.isFullscreen else { continue }
                    window.setFrame(saved)
                    moved.append(window.bundleID ?? "?")
                }
                return moved
            }
            let moved = pass()
            if !moved.isEmpty {
                // บางแอปยังบีบขนาดตามจอที่หน้าต่างเพิ่งจากมา ตั้งซ้ำอีกรอบหลังย้ายเสร็จ (แบบเดียวกับตอนย้ายจอ)
                Thread.sleep(forTimeInterval: 0.5)
                _ = pass()
            }
            let jobs = carry ? Self.misplaced(snapshot, confirmed: confirmed) : []
            let brought = SpaceMover.bring(jobs) {
                DispatchQueue.main.sync { self.map { $0.asleep || $0.locked || $0.generation != generation } ?? true }
            }
            DispatchQueue.main.async {
                if !jobs.isEmpty, let self {
                    self.unreturned = brought.left
                    self.log.notice("พากลับ Desktop เดิม \(brought.moved) จาก \(jobs.count) หน้าต่าง")
                }
                // บอกด้วยว่าย้ายแอปไหน และใช้ภาพที่จำเมื่อไร — ถ้าจัดคืนผิด จะรู้ว่าภาพเก่าไปหรือเปล่า
                let apps = moved.isEmpty ? "" : " (\(moved.sorted().joined(separator: ", ")))"
                self?.log.notice("จัดคืน \(moved.count) จาก \(snapshot.frames.count) หน้าต่าง\(apps, privacy: .public) · ภาพเมื่อ \(Self.clock.string(from: snapshot.date), privacy: .public) · จอ \(signature, privacy: .public)")
                finish()
            }
        }
    }

    /// หน้าต่างที่ตอนนี้ไม่ได้อยู่ Desktop ที่จำไว้ (เช่นถูกระบบย้ายมากองรวมตอนจอหาย) และยังเอื้อมถึงผ่าน Accessibility
    private static func misplaced(_ snapshot: Snapshot, confirmed: Set<CGWindowID>) -> [SpaceMover.Job] {
        let displays = Spaces.displays()
        var known: [CGWindowID: AXWindow] = [:]
        for window in snapshot.frames.keys {
            if let id = Spaces.windowID(window) { known[id] = window }
        }
        var jobs: [SpaceMover.Job] = []
        for (id, place) in snapshot.places.sorted(by: { $0.key < $1.key }) {
            guard let now = Spaces.desk(of: id, in: displays), now != place.desk else { continue }
            // มองเห็นตอนนี้ = พาได้เลย · มองไม่เห็น (กองอยู่บน Desktop ที่ไม่ได้เปิด) = พาเฉพาะบานที่เคยยืนยันว่าเป็นหน้าต่างปกติ
            // ตัวพาจะหาตัวหน้าต่างอีกทีหลังเลื่อนจอไปถึง — ไม่กรอง จะสลับ Desktop ไปหาแผงลอย/หน้าต่างซ่อนเปล่า ๆ
            let window = known[id] ?? AXWindow.all(pid: place.pid, timeout: 1).first(where: { Spaces.windowID($0) == id })
            guard window.map({ !$0.isMinimized }) ?? confirmed.contains(id) else { continue }
            // อยู่ผิดจอด้วย: ตั้งตำแหน่งก่อน ให้ไปอยู่จอที่ถูก แล้วค่อยพาข้าม
            if now.display != place.desk.display { window?.setFrame(place.frame) }
            jobs.append(SpaceMover.Job(pid: place.pid, window: window, id: id, desk: place.desk))
        }
        return jobs
    }

    /// หน้าต่างที่ยังรอพากลับ Desktop เดิม — ไม่นับบานที่ปิดไปแล้ว กลับถึงแล้ว หรือ Desktop ปลายทางไม่อยู่แล้ว
    var waiting: [SpaceMover.Job] {
        let displays = Spaces.displays()
        return unreturned.filter { job in
            guard let now = Spaces.desk(of: job.id, in: displays), now != job.desk else { return false }
            return displays.contains { $0.id == job.desk.display && job.desk.index < $0.desktops.count }
        }
    }

    /// พาหน้าต่างที่ยังค้างจากรอบจัดคืนล่าสุดกลับ Desktop เดิมอีกรอบ (สั่งจากเมนู)
    func bringBack() {
        let jobs = waiting
        guard isEnabled, !jobs.isEmpty else { return }
        run(jobs) { [weak self] left in self?.unreturned = left }
    }

    /// พาหน้าต่างหน้าสุดของแอป `pid` ไป Desktop ลำดับ `desktop` (นับจาก 1) ของจอที่มันอยู่
    func send(pid: pid_t, toDesktop desktop: Int) {
        // ไม่มีหน้าต่างบน Desktop ที่เปิดอยู่ = ใช้บานใหญ่สุดของแอปจากรายการของระบบ (ตัวพาจะเลื่อนจอไปหาเอง)
        let window = AXWindow.all(pid: pid).first
        let listed = Spaces.places(pids: [pid])
            .max { $0.value.frame.width * $0.value.frame.height < $1.value.frame.width * $1.value.frame.height }?.key
        guard let id = window.flatMap({ Spaces.windowID($0) }) ?? listed,
              let now = Spaces.desk(of: id, in: Spaces.displays()), desktop >= 1 else { return NSSound.beep() }
        run([SpaceMover.Job(pid: pid, window: window, id: id, desk: Desk(display: now.display, index: desktop - 1))]) { _ in }
    }

    /// เลื่อนจอลำดับ `display` (นับจากซ้าย เริ่มที่ 1 · nil = จอที่เมาส์อยู่) ไป Desktop ลำดับ `desktop` (เริ่มที่ 1)
    func show(desktop: Int, display: Int?) {
        let cursor = CGEvent(source: nil)?.location ?? .zero
        let displays = Spaces.displays().compactMap { item in Spaces.bounds(ofDisplay: item.id).map { (item.id, $0) } }
            .sorted { ($0.1.minX, $0.1.minY) < ($1.1.minX, $1.1.minY) }
        let chosen = display.map { $0 >= 1 && $0 <= displays.count ? displays[$0 - 1] : nil } ?? displays.first { $0.1.contains(cursor) }
        guard let chosen else { return NSSound.beep() }
        queue.async { [weak self] in
            let done = SpaceMover.show(desktop: desktop - 1, on: chosen.0)
            DispatchQueue.main.async { self?.log.notice("เลื่อนจอไป Desktop \(desktop): \(done ? "ได้" : "ไม่ได้", privacy: .public)") }
        }
    }

    /// พาหน้าต่างตามคำสั่งของผู้ใช้ แล้วจำตำแหน่งใหม่ (ระหว่างพา หยุดจำ — ตำแหน่งกำลังเปลี่ยน)
    private func run(_ jobs: [SpaceMover.Job], done: @escaping ([SpaceMover.Job]) -> Void) {
        generation += 1
        queue.async { [weak self] in
            let brought = SpaceMover.bring(jobs)
            DispatchQueue.main.async {
                self?.log.notice("พาไป Desktop ที่สั่ง \(brought.moved) จาก \(jobs.count) หน้าต่าง")
                done(brought.left)
                self?.capture("พาไป Desktop")
            }
        }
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

extension Notification.Name {
    /// Puri Tatami เพิ่งย้ายหน้าต่าง (ตัวย้าย / ชุดการจัดวาง) — ตัวจำตำแหน่งใช้จำใหม่ทันที
    static let windowsPlaced = Notification.Name("com.purivaro.puritidy.windowsPlaced")
}
