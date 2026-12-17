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
    private var pending: (action: TidyAction, screen: Screens.Info)?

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
        pending = nil
        overlay.hide()
    }

    private func mouseDown() {
        reset()
        guard AXIsProcessTrusted(), let found = AXWindow.at(Screens.mouse), let frame = found.frame else { return }
        window = found
        frameAtMouseDown = frame
    }

    private func mouseDragged(_ event: NSEvent) {
        guard let window, let frameAtMouseDown else { return }
        let point = Screens.mouse
        guard let screen = Screens.containing(point),
              let action = Layout.dragAction(at: point, in: screen.frame) else {
            pending = nil
            overlay.hide()
            return
        }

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

        guard let target = Layout.frame(for: action, in: screen.visible, gap: CGFloat(Settings.shared.gap)) else {
            return
        }
        if pending?.action != action || pending?.screen != screen {
            pending = (action, screen)
            overlay.show(at: Screens.flip(target))
        }
    }

    private func mouseUp() {
        let drop = pending
        let dropped = window
        reset()
        guard let drop, let dropped else { return }
        // รอให้ระบบจบการลากของมันก่อน ไม่งั้นตำแหน่งที่เราตั้งจะถูกทับด้วยตำแหน่งตอนปล่อยเมาส์
        DispatchQueue.main.async { [mover] in
            mover.perform(drop.action, on: dropped, screen: drop.screen)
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
