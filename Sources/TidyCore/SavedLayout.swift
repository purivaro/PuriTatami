import CoreGraphics
import Foundation

/// การจัดวางหน้าต่างหลายแอปที่ผู้ใช้บันทึกไว้เป็นชุด มีชื่อ เรียกคืนได้ภายหลัง (แม้ปิดแอปแล้วเปิดใหม่)
public struct SavedLayout: Codable, Identifiable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        /// bundle id ของแอป
        public var app: String
        public var appName: String
        public var title: String
        public var frame: CGRect
        /// กรอบเต็มของจอที่หน้าต่างอยู่ตอนบันทึก และลำดับของจอนั้นเมื่อเรียงซ้ายไปขวา
        public var screen: CGRect
        public var screenIndex: Int

        public init(app: String, appName: String, title: String, frame: CGRect, screen: CGRect, screenIndex: Int) {
            self.app = app
            self.appName = appName
            self.title = title
            self.frame = frame
            self.screen = screen
            self.screenIndex = screenIndex
        }
    }

    public var id: UUID
    public var name: String
    public var windows: [Window]

    public init(id: UUID = UUID(), name: String, windows: [Window]) {
        self.id = id
        self.name = name
        self.windows = windows
    }

    /// ชื่อแอปในชุดนี้ ไม่ซ้ำ เรียงตามที่บันทึก
    public var appNames: [String] {
        var seen = Set<String>()
        return windows.filter { seen.insert($0.app).inserted }.map(\.appName)
    }
}

public enum LayoutMatch {
    /// จับคู่หน้าต่างที่บันทึกไว้ของแอปหนึ่ง กับหน้าต่างที่แอปนั้นเปิดอยู่ตอนนี้
    /// คืนลำดับของหน้าต่างปัจจุบันสำหรับแต่ละบานที่บันทึก (nil = ตอนนี้ไม่มีบานให้จับคู่)
    ///
    /// หน้าต่างที่ปิดแล้วเปิดใหม่ไม่มีอะไรยืนยันตัวตนได้นอกจากชื่อ จึงจับคู่ชื่อตรงกันก่อน ที่เหลือเรียงตามลำดับ
    /// (แอปหน้าต่างเดียวจึงถูกเสมอ แอปหลายหน้าต่างที่ชื่อเปลี่ยนไปแล้วอาจสลับบานกันได้)
    public static func assign(saved: [String], to current: [String]) -> [Int?] {
        var result = [Int?](repeating: nil, count: saved.count)
        var free = Array(current.indices)
        for (i, title) in saved.enumerated() where !title.isEmpty {
            if let at = free.firstIndex(where: { current[$0] == title }) { result[i] = free.remove(at: at) }
        }
        for i in saved.indices where result[i] == nil && !free.isEmpty { result[i] = free.removeFirst() }
        return result
    }

    /// กรอบที่บันทึกไว้ควรไปอยู่ตรงไหนบนจอชุดปัจจุบัน (`screens` = กรอบเต็มของทุกจอ เรียงซ้ายไปขวา)
    /// จอเดิมยังอยู่ที่เดิม → ใช้ตามที่บันทึก · จอขนาดเดิมแต่ย้ายที่ (เช่นสลับจอหลัก) → เลื่อนตามจอ
    /// ไม่มีจอขนาดนั้นแล้ว → ย่อขยายตามสัดส่วนลงจอที่ลำดับใกล้ที่สุด
    public static func remap(_ frame: CGRect, from screen: CGRect, index: Int, onto screens: [CGRect]) -> CGRect {
        guard !screens.isEmpty, !screens.contains(screen) else { return frame }
        let sameSize = screens.enumerated().filter { $0.element.size == screen.size }
        if let target = sameSize.first(where: { $0.offset == index }) ?? sameSize.first {
            return frame.offsetBy(dx: target.element.minX - screen.minX, dy: target.element.minY - screen.minY)
        }
        return Layout.moved(frame, from: screen, to: screens[min(max(index, 0), screens.count - 1)])
    }
}
