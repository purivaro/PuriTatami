import CoreGraphics

/// สิ่งที่ Puri Tatami ทำกับหน้าต่างได้ — ชื่อ case ใช้เป็นคีย์เก็บค่าตั้งและใน URL `puritidy://<ชื่อ>`
public enum TidyAction: String, CaseIterable, Codable, Sendable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case leftThird, centerThird, rightThird, leftTwoThirds, centerTwoThirds, rightTwoThirds
    /// เลื่อนหน้าต่างไปช่องหนึ่งในสามถัดไป / ก่อนหน้า (ซ้าย → กลาง → ขวา → วนกลับ)
    case nextThird, previousThird
    case maximize, center
    case nextDisplay, previousDisplay
    case restore
}

/// คำนวณตำแหน่งหน้าต่าง ทุกค่าใช้พิกัดแบบ Accessibility/CoreGraphics: จุดเริ่มมุมบนซ้ายของจอหลัก แกน y ชี้ลง
public enum Layout {
    /// ช่องในจอ เป็นสัดส่วน 0…1 เก็บเป็นขอบ (ไม่ใช่ความกว้าง) เพื่อเช็ค "ชิดขอบจอ" ได้ตรงตัว
    struct Cell { let x0, x1, y0, y1: CGFloat }

    static func cell(for action: TidyAction) -> Cell? {
        let third: CGFloat = 1.0 / 3.0
        switch action {
        case .leftHalf: return Cell(x0: 0, x1: 0.5, y0: 0, y1: 1)
        case .rightHalf: return Cell(x0: 0.5, x1: 1, y0: 0, y1: 1)
        case .topHalf: return Cell(x0: 0, x1: 1, y0: 0, y1: 0.5)
        case .bottomHalf: return Cell(x0: 0, x1: 1, y0: 0.5, y1: 1)
        case .topLeft: return Cell(x0: 0, x1: 0.5, y0: 0, y1: 0.5)
        case .topRight: return Cell(x0: 0.5, x1: 1, y0: 0, y1: 0.5)
        case .bottomLeft: return Cell(x0: 0, x1: 0.5, y0: 0.5, y1: 1)
        case .bottomRight: return Cell(x0: 0.5, x1: 1, y0: 0.5, y1: 1)
        case .leftThird: return Cell(x0: 0, x1: third, y0: 0, y1: 1)
        case .centerThird: return Cell(x0: third, x1: 2 * third, y0: 0, y1: 1)
        case .rightThird: return Cell(x0: 2 * third, x1: 1, y0: 0, y1: 1)
        case .leftTwoThirds: return Cell(x0: 0, x1: 2 * third, y0: 0, y1: 1)
        case .centerTwoThirds: return Cell(x0: third / 2, x1: 1 - third / 2, y0: 0, y1: 1)
        case .rightTwoThirds: return Cell(x0: third, x1: 1, y0: 0, y1: 1)
        case .maximize: return Cell(x0: 0, x1: 1, y0: 0, y1: 1)
        case .center, .nextThird, .previousThird, .nextDisplay, .previousDisplay, .restore: return nil
        }
    }

    /// ช่องหนึ่งในสามที่ `.nextThird` / `.previousThird` จะพาไป — `current` = ช่องที่หน้าต่างถูกจัดไว้ล่าสุด
    /// ยังไม่ได้อยู่ในช่องหนึ่งในสาม: ถัดไปเริ่มที่ซ้าย ก่อนหน้าเริ่มที่ขวา
    public static func cycledThird(from current: TidyAction?, forward: Bool) -> TidyAction {
        let order: [TidyAction] = [.leftThird, .centerThird, .rightThird]
        guard let current, let index = order.firstIndex(of: current) else { return forward ? .leftThird : .rightThird }
        return order[(index + (forward ? 1 : order.count - 1)) % order.count]
    }

    /// ช่องของ action เป็นสัดส่วน 0…1 (สำหรับวาดไอคอน) — nil ถ้า action นั้นไม่ใช่การจัดช่อง
    public static func unitRect(for action: TidyAction) -> CGRect? {
        guard let c = cell(for: action) else { return nil }
        return CGRect(x: c.x0, y: c.y0, width: c.x1 - c.x0, height: c.y1 - c.y0)
    }

    /// กรอบที่หน้าต่างควรไปอยู่ใน `area` (พื้นที่ใช้งานของจอ ไม่รวมแถบเมนูและ Dock)
    /// `gap` = ระยะห่างจากขอบจอ และระยะห่างระหว่างหน้าต่างที่อยู่ติดกัน (ฝั่งละครึ่ง)
    /// `windowSize` ใช้เฉพาะ `.center` — คืน nil สำหรับ action ที่ไม่ได้ขึ้นกับจอเดียว (ย้ายจอ / คืนขนาดเดิม)
    public static func frame(for action: TidyAction, in area: CGRect, gap: CGFloat = 0,
                             windowSize: CGSize = .zero) -> CGRect? {
        if action == .center {
            let w = min(windowSize.width, area.width - 2 * gap)
            let h = min(windowSize.height, area.height - 2 * gap)
            return CGRect(x: (area.midX - w / 2).rounded(), y: (area.midY - h / 2).rounded(), width: w, height: h)
        }
        guard let c = cell(for: action) else { return nil }
        let minX = (area.minX + c.x0 * area.width + (c.x0 == 0 ? gap : gap / 2)).rounded()
        let maxX = (area.minX + c.x1 * area.width - (c.x1 == 1 ? gap : gap / 2)).rounded()
        let minY = (area.minY + c.y0 * area.height + (c.y0 == 0 ? gap : gap / 2)).rounded()
        let maxY = (area.minY + c.y1 * area.height - (c.y1 == 1 ? gap : gap / 2)).rounded()
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// ย้ายกรอบจากจอหนึ่งไปอีกจอ โดยคงตำแหน่งและขนาดเป็นสัดส่วนของจอ (ครึ่งซ้ายของจอเดิม → ครึ่งซ้ายของจอใหม่)
    public static func moved(_ frame: CGRect, from: CGRect, to: CGRect) -> CGRect {
        guard from.width > 0, from.height > 0 else { return frame }
        let sx = to.width / from.width, sy = to.height / from.height
        let w = min((frame.width * sx).rounded(), to.width)
        let h = min((frame.height * sy).rounded(), to.height)
        let x = (to.minX + (frame.minX - from.minX) * sx).rounded()
        let y = (to.minY + (frame.minY - from.minY) * sy).rounded()
        // กันหลุดขอบจอปลายทาง (หน้าต่างที่เดิมคร่อมสองจอ)
        return CGRect(x: min(max(x, to.minX), to.maxX - w), y: min(max(y, to.minY), to.maxY - h), width: w, height: h)
    }

    /// ขอบที่เมาส์ชิดอยู่ (ภายใน `edge`) ต่อกับอีกจอหรือไม่ — ขอบแบบนี้เมาส์ลากข้ามไปได้
    /// จึงต้องแยกให้ออกว่าผู้ใช้ "ตั้งใจหยุดที่ขอบ" หรือแค่ "ลากผ่านไปอีกจอ"
    public static func touchesSharedEdge(at point: CGPoint, in screen: CGRect, others: [CGRect],
                                         edge: CGFloat) -> Bool {
        var probes: [CGPoint] = []   // จุดที่อยู่เลยขอบออกไปนิดเดียว
        if point.x <= screen.minX + edge { probes.append(CGPoint(x: screen.minX - 1, y: point.y)) }
        if point.x >= screen.maxX - 1 - edge { probes.append(CGPoint(x: screen.maxX, y: point.y)) }
        if point.y <= screen.minY + edge { probes.append(CGPoint(x: point.x, y: screen.minY - 1)) }
        if point.y >= screen.maxY - 1 - edge { probes.append(CGPoint(x: point.x, y: screen.maxY)) }
        return probes.contains { probe in others.contains { $0.contains(probe) } }
    }

    /// ลากหน้าต่างแล้วเมาส์อยู่ที่ `point` ของจอ `screen` (กรอบเต็มจอ) ควรจัดแบบไหน — nil ถ้าไม่ได้อยู่ชิดขอบ
    /// ขอบซ้าย/ขวา = ครึ่งจอ · มุม = หนึ่งในสี่ · ขอบบน = เต็มจอ · ขอบล่าง = หนึ่งในสาม ตามตำแหน่งซ้าย/กลาง/ขวา
    public static func dragAction(at point: CGPoint, in screen: CGRect,
                                  edge: CGFloat = 6, corner: CGFloat = 110) -> TidyAction? {
        let left = point.x <= screen.minX + edge
        let right = point.x >= screen.maxX - 1 - edge
        let top = point.y <= screen.minY + edge
        let bottom = point.y >= screen.maxY - 1 - edge
        guard left || right || top || bottom else { return nil }

        let nearLeft = point.x <= screen.minX + corner
        let nearRight = point.x >= screen.maxX - 1 - corner
        let nearTop = point.y <= screen.minY + corner
        let nearBottom = point.y >= screen.maxY - 1 - corner

        if (left && nearTop) || (top && nearLeft) { return .topLeft }
        if (right && nearTop) || (top && nearRight) { return .topRight }
        if (left && nearBottom) || (bottom && nearLeft) { return .bottomLeft }
        if (right && nearBottom) || (bottom && nearRight) { return .bottomRight }
        if left { return .leftHalf }
        if right { return .rightHalf }
        if top { return .maximize }
        let t = (point.x - screen.minX) / screen.width
        return t < 1.0 / 3.0 ? .leftThird : (t < 2.0 / 3.0 ? .centerThird : .rightThird)
    }
}
