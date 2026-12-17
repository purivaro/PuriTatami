import AppKit

/// จอทั้งหมด ในพิกัดแบบ Accessibility (จุดเริ่มมุมบนซ้ายของจอหลัก แกน y ชี้ลง)
/// AppKit ใช้จุดเริ่มมุมล่างซ้าย แกน y ชี้ขึ้น — แปลงไปกลับด้วย `flip` (สูตรเดียวกันทั้งสองทาง)
enum Screens {
    struct Info: Equatable {
        let frame: CGRect      // เต็มจอ
        let visible: CGRect    // ไม่รวมแถบเมนูและ Dock
    }

    /// ความสูงของจอหลัก (จอที่มีแถบเมนู = ตัวแรกเสมอ)
    private static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func flip(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    static func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: primaryHeight - p.y) }

    /// เรียงซ้ายไปขวา (แล้วบนลงล่าง) — "จอถัดไป" คือลำดับนี้
    static var all: [Info] {
        NSScreen.screens
            .map { Info(frame: flip($0.frame), visible: flip($0.visibleFrame)) }
            .sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
    }

    /// จอที่หน้าต่างอยู่ = จอที่กรอบทับมากที่สุด
    static func containing(_ rect: CGRect) -> Info? {
        let screens = all
        func overlap(_ s: Info) -> CGFloat {
            let i = s.frame.intersection(rect)
            return i.isNull ? 0 : i.width * i.height
        }
        if let best = screens.max(by: { overlap($0) < overlap($1) }), overlap(best) > 0 { return best }
        return screens.first
    }

    static func containing(_ point: CGPoint) -> Info? {
        all.first { $0.frame.minX <= point.x && point.x < $0.frame.maxX
            && $0.frame.minY <= point.y && point.y < $0.frame.maxY }
    }

    /// ตำแหน่งเมาส์ตอนนี้ ในพิกัดแบบ Accessibility
    static var mouse: CGPoint { flip(NSEvent.mouseLocation) }
}
