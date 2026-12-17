import AppKit
import TidyCore

extension TidyAction {
    var title: String {
        switch self {
        case .leftHalf: return "ครึ่งซ้าย"
        case .rightHalf: return "ครึ่งขวา"
        case .topHalf: return "ครึ่งบน"
        case .bottomHalf: return "ครึ่งล่าง"
        case .topLeft: return "มุมบนซ้าย"
        case .topRight: return "มุมบนขวา"
        case .bottomLeft: return "มุมล่างซ้าย"
        case .bottomRight: return "มุมล่างขวา"
        case .leftThird: return "หนึ่งในสาม ซ้าย"
        case .centerThird: return "หนึ่งในสาม กลาง"
        case .rightThird: return "หนึ่งในสาม ขวา"
        case .leftTwoThirds: return "สองในสาม ซ้าย"
        case .centerTwoThirds: return "สองในสาม กลาง"
        case .rightTwoThirds: return "สองในสาม ขวา"
        case .nextThird: return "หนึ่งในสาม ถัดไป"
        case .previousThird: return "หนึ่งในสาม ก่อนหน้า"
        case .maximize: return "เต็มจอ"
        case .center: return "กลางจอ"
        case .nextDisplay: return "ย้ายไปจอถัดไป"
        case .previousDisplay: return "ย้ายไปจอก่อนหน้า"
        case .restore: return "คืนขนาดเดิม"
        }
    }

    /// ไอคอนเล็กรูปจอ ระบายส่วนที่หน้าต่างจะไปอยู่ — ใช้ทั้งในเมนูและหน้าตั้งค่า
    var glyph: NSImage {
        switch self {
        case .nextDisplay: return Self.symbol("arrow.right.square")
        case .previousDisplay: return Self.symbol("arrow.left.square")
        case .restore: return Self.symbol("arrow.uturn.backward.square")
        case .nextThird: return Self.symbol("arrow.right.to.line")
        case .previousThird: return Self.symbol("arrow.left.to.line")
        default: break
        }
        let unit = Layout.unitRect(for: self) ?? CGRect(x: 0.25, y: 0.22, width: 0.5, height: 0.56)   // กลางจอ
        let image = NSImage(size: NSSize(width: 18, height: 14), flipped: true) { bounds in
            let screen = bounds.insetBy(dx: 0.75, dy: 0.75)
            let outline = NSBezierPath(roundedRect: screen, xRadius: 3, yRadius: 3)
            outline.lineWidth = 1.2
            NSColor.black.setStroke()
            outline.stroke()

            let inner = screen.insetBy(dx: 2, dy: 2)
            let fill = CGRect(x: inner.minX + unit.minX * inner.width, y: inner.minY + unit.minY * inner.height,
                              width: unit.width * inner.width, height: unit.height * inner.height)
            NSColor.black.setFill()
            NSBezierPath(roundedRect: fill, xRadius: 1.2, yRadius: 1.2).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func symbol(_ name: String) -> NSImage {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
        image.isTemplate = true
        return image
    }

    /// กลุ่มสำหรับเมนูและหน้าคีย์ลัด
    static let groups: [(title: String, actions: [TidyAction])] = [
        ("ครึ่งจอ", [.leftHalf, .rightHalf, .topHalf, .bottomHalf]),
        ("ทั้งจอ", [.maximize, .center, .restore]),
        ("มุมจอ", [.topLeft, .topRight, .bottomLeft, .bottomRight]),
        ("แบ่งสาม", [.nextThird, .previousThird, .leftTwoThirds, .centerTwoThirds, .rightTwoThirds,
                     .leftThird, .centerThird, .rightThird]),
        ("หลายจอ", [.nextDisplay, .previousDisplay]),
    ]
}
