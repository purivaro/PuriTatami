import AppKit
import OSLog
import TidyCore

/// ลงมือจัดหน้าต่างตาม action และจำขนาดก่อนจัดไว้ให้ "คืนขนาดเดิม"
final class WindowMover {
    /// เรียกเมื่อจะจัดหน้าต่างแต่ยังไม่ได้สิทธิ์ Accessibility
    var onPermissionNeeded: () -> Void = {}

    private struct Memory {
        var original: CGRect      // กรอบก่อนถูกจัดครั้งแรก
        var placed: CGRect        // กรอบหลังจัดครั้งล่าสุด (ค่าที่อ่านกลับจากแอปจริง)
        var layout: TidyAction?   // ช่องที่จัดไว้ (nil = ย้ายจอทั้งที่ยังไม่เคยจัดช่อง)
    }
    private var memory: [AXWindow: Memory] = [:]
    /// ดูย้อนหลัง: log show --last 5m --debug --predicate 'subsystem == "com.purivaro.puritidy"'
    private let log = Logger(subsystem: "com.purivaro.puritidy", category: "mover")

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.memory = self?.memory.filter { $0.key.pid != app.processIdentifier } ?? [:]
        }
    }

    /// จัดหน้าต่าง — ไม่ระบุ `window` = หน้าต่างที่ใช้งานอยู่
    /// ตอนลากไปปล่อย: `screen` = จอที่ปล่อย · `frameBefore` = กรอบก่อนเริ่มลาก (ใช้เป็น "ขนาดเดิม" แทนกรอบตอนปล่อย)
    @discardableResult
    func perform(_ action: TidyAction, on window: AXWindow? = nil, screen: Screens.Info? = nil,
                 frameBefore: CGRect? = nil) -> Bool {
        guard AXIsProcessTrusted() else {
            onPermissionNeeded()
            return false
        }
        guard let window = window ?? AXWindow.focused(),
              canManage(window),
              let frame = window.frame,
              let current = screen ?? Screens.containing(frame) else {
            NSSound.beep()
            return false
        }
        defer { NotificationCenter.default.post(name: .windowsPlaced, object: nil) }
        let gap = CGFloat(Settings.shared.gap)
        // สิ่งที่จำไว้ใช้ได้ต่อเมื่อหน้าต่างยังอยู่ตรงที่เราจัดไว้ครั้งก่อน (ผู้ใช้ยังไม่ได้ขยับเอง)
        let before = frameBefore ?? frame
        let remembered = memory[window].flatMap { $0.placed.isClose(to: before) ? $0 : nil }
        // เลื่อนหนึ่งในสาม: ดูจากช่องที่จัดไว้ล่าสุด แล้วไปช่องถัดไป
        let action = action == .nextThird || action == .previousThird
            ? Layout.cycledThird(from: remembered?.layout, forward: action == .nextThird) : action

        let target: CGRect
        var layout: TidyAction? = action
        switch action {
        case .restore:
            guard let original = memory.removeValue(forKey: window)?.original else {
                NSSound.beep()
                return false
            }
            window.setFrame(original)
            return true
        case .nextDisplay, .previousDisplay:
            let screens = Screens.all
            guard screens.count > 1, let index = screens.firstIndex(of: current) else {
                NSSound.beep()
                return false
            }
            let step = action == .nextDisplay ? 1 : screens.count - 1
            let destination = screens[(index + step) % screens.count].visible
            // หน้าต่างที่จัดช่องไว้แล้ว → จัดช่องเดิมบนจอใหม่ (ขนาดตรงพอดี) · นอกนั้นย้ายแบบคงสัดส่วน
            layout = remembered?.layout
            target = layout.flatMap { Layout.frame(for: $0, in: destination, gap: gap, windowSize: frame.size) }
                ?? Layout.moved(frame, from: current.visible, to: destination)
        default:
            guard action == .center || window.isResizable,
                  let rect = Layout.frame(for: action, in: current.visible, gap: gap, windowSize: frame.size) else {
                NSSound.beep()
                return false
            }
            target = rect
        }

        window.setFrame(target)
        let placed = window.frame ?? target
        memory[window] = Memory(original: remembered?.original ?? before, placed: placed, layout: layout)
        log.notice("\(frameBefore == nil ? "" : "ลาก→", privacy: .public)\(action.rawValue, privacy: .public) target=\(target.debugDescription, privacy: .public) got=\(placed.debugDescription, privacy: .public)")

        // ย้ายข้ามจอ: แอปปลายทางยังบีบขนาดตามจอเดิมอยู่ชั่วครู่ ผลรอบแรกจึงเตี้ย/แคบกว่าที่ขอ → จัดซ้ำอีกรอบเดียว
        // (ข้ามถ้าระหว่างรอมีการจัดครั้งใหม่เข้ามา)
        if !placed.isClose(to: target) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, self.memory[window]?.placed == placed else { return }
                window.setFrame(target)
                let retried = window.frame ?? target
                self.memory[window]?.placed = retried
                self.log.notice("retry got=\(retried.debugDescription, privacy: .public)")
            }
        }
        return true
    }

    func canManage(_ window: AXWindow) -> Bool {
        if window.isFullscreen { return false }
        if let id = window.bundleID, Settings.shared.ignored.contains(id) { return false }
        return true
    }
}

extension CGRect {
    /// แอปบางตัวปัดขนาดเอง (Terminal ปัดตามช่องตัวอักษร) จึงเทียบแบบมีส่วนเผื่อ
    func isClose(to other: CGRect, tolerance: CGFloat = 2) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}
