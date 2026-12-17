// หน้าต่างทดสอบของ scripts/e2e-desktops.sh: holder <วินาที> <x> <y> [fullscreen]  (x,y นับจากมุมบนซ้ายของจอหลัก)
// SIGUSR1 = ย้ายตัวเองมา Desktop ที่เปิดอยู่ (จำลองระบบย้ายหน้าต่างมากองรวม) · SIGUSR2 = ดึงตัวเองขึ้นหน้าสุด
import AppKit
let args = CommandLine.arguments
let life = Double(args.count > 1 ? args[1] : "") ?? 20
let x = Double(args.count > 2 ? args[2] : "") ?? 900, y = Double(args.count > 3 ? args[3] : "") ?? 300
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let top = NSScreen.screens[0].frame.height
let window = NSWindow(contentRect: NSRect(x: x, y: top - y - 312, width: 460, height: 280),
                      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
window.title = "Puri Tatami Space Test"
window.collectionBehavior = [.fullScreenPrimary]
window.orderFrontRegardless()
// แผงลอยติดหน้าต่าง (ไม่มีแถบชื่อ = ไม่ใช่หน้าต่างปกติ) ตามหน้าต่างหลักไปทุก Desktop — Puri Tatami ต้องไม่นับเป็นบานที่ต้องพา
let panel = NSWindow(contentRect: NSRect(x: x + 20, y: top - y - 300, width: 90, height: 26),
                     styleMask: [.borderless], backing: .buffered, defer: false)
panel.backgroundColor = .systemOrange
window.addChildWindow(panel, ordered: .above)
if args.contains("fullscreen") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { window.toggleFullScreen(nil) } }
signal(SIGUSR1, SIG_IGN); signal(SIGUSR2, SIG_IGN)
let usr1 = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
usr1.setEventHandler {
    window.collectionBehavior = [.moveToActiveSpace]
    window.orderOut(nil)
    window.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { window.collectionBehavior = [.fullScreenPrimary] }
}
usr1.resume()
let usr2 = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main)
usr2.setEventHandler { app.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil) }
usr2.resume()
DispatchQueue.main.asyncAfter(deadline: .now() + life) { exit(0) }
app.run()
