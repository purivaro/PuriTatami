import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // อยู่บนแถบเมนูอย่างเดียว ไม่มีไอคอนใน Dock
app.run()
