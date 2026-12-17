import AppKit
import TidyCore

/// ลากหน้าต่างไปชนขอบจอ → โชว์เงาช่องที่จะวาง → ปล่อยเมาส์แล้วจัดให้
final class DragSnapper {
    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            isEnabled ? start() : stop()
        }
    }

    private let mover: WindowMover
    private let overlay = SnapOverlay()
    private var monitors: [Any] = []

    // สถานะของการลากครั้งปัจจุบัน
    private var window: AXWindow?
    private var frameAtMouseDown: CGRect?
    private var isMovingWindow = false
    private var lastMoveCheck: TimeInterval = 0
    /// โซนที่เมาส์อยู่ตอนนี้
    private var zone: (action: TidyAction, screen: Screens.Info)?
    /// โซนที่โชว์เงาแล้ว = ปล่อยเมาส์ตอนนี้จะจัดตามนี้
    private var pending: (action: TidyAction, screen: Screens.Info)?
    private var linger: DispatchWorkItem?

    /// ขอบที่ต่อกับอีกจอ: โซนกว้างขึ้นให้หยุดเมาส์ได้ง่าย แต่ต้องค้างไว้ครู่หนึ่งก่อนเงาจะขึ้น
    /// (ลากผ่านไปอีกจอเฉย ๆ จะไม่มีเงาแวบ และปล่อยใกล้รอยต่อไม่ถูกจัดโดยไม่ตั้งใจ)
    private let sharedEdgeWidth: CGFloat = 24
    private let sharedEdgeDelay: TimeInterval = 0.3

    init(mover: WindowMover) { self.mover = mover }

    private func start() {
        let handlers: [(NSEvent.EventTypeMask, (NSEvent) -> Void)] = [
            (.leftMouseDown, { [weak self] _ in self?.mouseDown() }),
            (.leftMouseDragged, { [weak self] event in self?.mouseDragged(event) }),
            (.leftMouseUp, { [weak self] _ in self?.mouseUp() }),
        ]
        monitors = handlers.compactMap { NSEvent.addGlobalMonitorForEvents(matching: $0.0, handler: $0.1) }
    }

    private func stop() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        reset()
    }

    private func reset() {
        window = nil
        frameAtMouseDown = nil
        isMovingWindow = false
        leaveZone()
    }

    private func leaveZone() {
        linger?.cancel()
        linger = nil
        zone = nil
        pending = nil
        overlay.hide()
    }

    private func mouseDown() {
        guard !SpaceMover.busy else { return }
        reset()
        guard AXIsProcessTrusted(), let found = AXWindow.at(Screens.mouse), let frame = found.frame else { return }
        window = found
        frameAtMouseDown = frame
    }

    private func mouseDragged(_ event: NSEvent) {
        guard !SpaceMover.busy else { return }
        guard let window, let frameAtMouseDown else { return }
        let point = Screens.mouse
        guard let screen = Screens.containing(point) else { return leaveZone() }
        let others = Screens.all.map(\.frame).filter { $0 != screen.frame }
        let shared = Layout.touchesSharedEdge(at: point, in: screen.frame, others: others, edge: sharedEdgeWidth)
        guard let action = shared
            ? Layout.dragAction(at: point, in: screen.frame, edge: sharedEdgeWidth)
            : Layout.dragAction(at: point, in: screen.frame) else { return leaveZone() }

        // เมาส์ชิดขอบแล้ว แต่ต้องแน่ใจก่อนว่ากำลัง "ย้ายหน้าต่าง" จริง (ไม่ใช่ลากเลือกข้อความ หรือลากขอบเพื่อปรับขนาด):
        // ตำแหน่งเปลี่ยนแต่ขนาดเท่าเดิม — ถามแอปเฉพาะตอนเมาส์อยู่ชิดขอบ และไม่ถี่กว่า 20 ครั้ง/วินาที
        if !isMovingWindow {
            guard event.timestamp - lastMoveCheck > 0.05 else { return }
            lastMoveCheck = event.timestamp
            guard let now = window.frame,
                  abs(now.width - frameAtMouseDown.width) < 1, abs(now.height - frameAtMouseDown.height) < 1,
                  now.origin != frameAtMouseDown.origin,
                  window.isResizable, mover.canManage(window) else { return }
            isMovingWindow = true
        }

        if let zone, zone.action == action, zone.screen == screen { return }   // ยังอยู่โซนเดิม
        guard let target = Layout.frame(for: action, in: screen.visible, gap: CGFloat(Settings.shared.gap)) else {
            return leaveZone()
        }
        linger?.cancel()
        zone = (action, screen)
        let commit = DispatchWorkItem { [weak self] in
            self?.pending = (action, screen)
            self?.overlay.show(at: Screens.flip(target))
        }
        if shared {
            pending = nil
            overlay.hide()
            linger = commit
            DispatchQueue.main.asyncAfter(deadline: .now() + sharedEdgeDelay, execute: commit)
        } else {
            commit.perform()
        }
    }

    private func mouseUp() {
        guard !SpaceMover.busy else { return }
        let drop = pending
        let dropped = window
        let before = frameAtMouseDown
        reset()
        guard let drop, let dropped else { return }
        // รอให้ระบบจบการลากของมันก่อน ไม่งั้นตำแหน่งที่เราตั้งจะถูกทับด้วยตำแหน่งตอนปล่อยเมาส์
        DispatchQueue.main.async { [mover] in
            mover.perform(drop.action, on: dropped, screen: drop.screen, frameBefore: before)
        }
    }
}

/// เงาโปร่งแสงบอกตำแหน่งที่หน้าต่างจะไปอยู่
private final class SnapOverlay {
    private lazy var window: NSWindow = {
        let w = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        w.isReleasedWhenClosed = false

        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 14
        view.layer?.cornerCurve = .continuous
        view.layer?.borderWidth = 2
        w.contentView = view
        return w
    }()

    func show(at frame: CGRect) {
        let accent = NSColor.controlAccentColor
        window.contentView?.layer?.backgroundColor = accent.withAlphaComponent(0.20).cgColor
        window.contentView?.layer?.borderColor = accent.withAlphaComponent(0.75).cgColor

        let inset = frame.insetBy(dx: 4, dy: 4)
        if window.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                window.animator().setFrame(inset, display: true)
            }
        } else {
            window.setFrame(inset, display: true)
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                window.animator().alphaValue = 1
            }
        }
    }

    func hide() {
        guard window.isVisible else { return }
        window.orderOut(nil)
    }
}
