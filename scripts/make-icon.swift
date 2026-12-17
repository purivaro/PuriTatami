// วาดไอคอนแอป → Resources/AppIcon.icns
// ใช้: swift scripts/make-icon.swift   (รันจากโฟลเดอร์โปรเจค · ต้องรันใหม่เฉพาะตอนแก้รูป)
import AppKit

func render(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels) / 1024   // วาดบนกริด 1024 แล้วย่อ

    // พื้น: สี่เหลี่ยมมุมมนตามกริดไอคอนของ macOS (824 ในกรอบ 1024)
    let body = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let shape = NSBezierPath(roundedRect: body, xRadius: 186 * s, yRadius: 186 * s)
    NSGradient(colors: [NSColor(srgbRed: 0.29, green: 0.42, blue: 0.98, alpha: 1),
                        NSColor(srgbRed: 0.16, green: 0.21, blue: 0.62, alpha: 1)])!
        .draw(in: shape, angle: -90)

    // หน้าต่างสามบานที่จัดเข้าช่องแล้ว: บานสูงซ้าย + สองบานซ้อนขวา
    func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, alpha: CGFloat) {
        NSColor.white.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s),
                     xRadius: 44 * s, yRadius: 44 * s).fill()
    }
    tile(236, 236, 264, 552, alpha: 1.0)
    tile(524, 524, 264, 264, alpha: 0.82)
    tile(524, 236, 264, 264, alpha: 0.62)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: "Resources/AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try render(points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
try? fm.removeItem(at: iconset)
print(iconutil.terminationStatus == 0 ? "สร้างแล้ว: Resources/AppIcon.icns" : "iconutil ล้มเหลว")
