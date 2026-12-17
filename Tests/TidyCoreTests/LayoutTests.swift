import XCTest
@testable import TidyCore

final class LayoutTests: XCTestCase {
    // จอจริงของเครื่องที่พัฒนา (พิกัดแบบ y ชี้ลง): จอหลัก 1920×1080 และจอกว้างพิเศษอยู่ทางซ้าย
    let main = CGRect(x: 0, y: 30, width: 1920, height: 1050)
    let wide = CGRect(x: -3440, y: -214, width: 3440, height: 1350)

    func testHalvesFillTheAreaExactly() {
        let l = Layout.frame(for: .leftHalf, in: main)!
        let r = Layout.frame(for: .rightHalf, in: main)!
        XCTAssertEqual(l, CGRect(x: 0, y: 30, width: 960, height: 1050))
        XCTAssertEqual(r, CGRect(x: 960, y: 30, width: 960, height: 1050))
        XCTAssertEqual(Layout.frame(for: .topHalf, in: main)!, CGRect(x: 0, y: 30, width: 1920, height: 525))
        XCTAssertEqual(Layout.frame(for: .bottomHalf, in: main)!, CGRect(x: 0, y: 555, width: 1920, height: 525))
        XCTAssertEqual(Layout.frame(for: .maximize, in: main)!, main)
    }

    func testQuartersTileWithoutOverlap() {
        let frames = [TidyAction.topLeft, .topRight, .bottomLeft, .bottomRight].map { Layout.frame(for: $0, in: main)! }
        XCTAssertEqual(frames.reduce(0) { $0 + $1.width * $1.height }, main.width * main.height)
        for (i, a) in frames.enumerated() {
            for b in frames[(i + 1)...] { XCTAssertTrue(a.intersection(b).isEmpty) }
        }
    }

    func testThirdsOnAScreenLeftOfTheMainOne() {
        let l = Layout.frame(for: .leftThird, in: wide)!
        let c = Layout.frame(for: .centerThird, in: wide)!
        let r = Layout.frame(for: .rightThird, in: wide)!
        XCTAssertEqual(l.minX, -3440)
        XCTAssertEqual(l.maxX, c.minX)
        XCTAssertEqual(c.maxX, r.minX)
        XCTAssertEqual(r.maxX, 0)
        XCTAssertEqual(l.minY, -214)
        XCTAssertEqual(l.height, 1350)
        XCTAssertEqual(Layout.frame(for: .leftTwoThirds, in: wide)!.maxX, c.maxX)
        XCTAssertEqual(Layout.frame(for: .rightTwoThirds, in: wide)!.minX, c.minX)
    }

    func testGapIsEqualAtScreenEdgesAndBetweenWindows() {
        let l = Layout.frame(for: .leftHalf, in: main, gap: 10)!
        let r = Layout.frame(for: .rightHalf, in: main, gap: 10)!
        XCTAssertEqual(l.minX - main.minX, 10)
        XCTAssertEqual(main.maxX - r.maxX, 10)
        XCTAssertEqual(r.minX - l.maxX, 10)
        XCTAssertEqual(l.minY - main.minY, 10)
        XCTAssertEqual(main.maxY - l.maxY, 10)
        XCTAssertEqual(Layout.frame(for: .maximize, in: main, gap: 10)!, main.insetBy(dx: 10, dy: 10))
    }

    func testCenterKeepsSizeAndClampsOversizedWindows() {
        let small = Layout.frame(for: .center, in: main, windowSize: CGSize(width: 800, height: 600))!
        XCTAssertEqual(small, CGRect(x: 560, y: 255, width: 800, height: 600))
        let huge = Layout.frame(for: .center, in: main, gap: 8, windowSize: CGSize(width: 5000, height: 5000))!
        XCTAssertEqual(huge, main.insetBy(dx: 8, dy: 8))
    }

    func testActionsWithoutAFrameReturnNil() {
        for a in [TidyAction.nextDisplay, .previousDisplay, .restore] {
            XCTAssertNil(Layout.frame(for: a, in: main))
            XCTAssertNil(Layout.unitRect(for: a))
        }
    }

    func testMovingToAnotherDisplayKeepsProportions() {
        let leftHalfOfWide = Layout.frame(for: .leftHalf, in: wide)!
        XCTAssertEqual(Layout.moved(leftHalfOfWide, from: wide, to: main), Layout.frame(for: .leftHalf, in: main)!)
        let rightThirdOfMain = Layout.frame(for: .rightThird, in: main)!
        XCTAssertEqual(Layout.moved(rightThirdOfMain, from: main, to: wide), Layout.frame(for: .rightThird, in: wide)!)
    }

    func testMovingAWindowThatHangsOffItsScreenStaysInsideTheTarget() {
        let hanging = CGRect(x: 1700, y: 900, width: 800, height: 600)
        let moved = Layout.moved(hanging, from: main, to: wide)
        XCTAssertTrue(wide.contains(moved))
    }

    func testDragZones() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        XCTAssertNil(Layout.dragAction(at: CGPoint(x: 900, y: 500), in: screen))
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 0, y: 500), in: screen), .leftHalf)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 1919, y: 500), in: screen), .rightHalf)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 900, y: 0), in: screen), .maximize)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 0, y: 40), in: screen), .topLeft)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 60, y: 0), in: screen), .topLeft)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 1919, y: 20), in: screen), .topRight)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 0, y: 1079), in: screen), .bottomLeft)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 1919, y: 1000), in: screen), .bottomRight)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 300, y: 1079), in: screen), .leftThird)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 960, y: 1079), in: screen), .centerThird)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: 1600, y: 1079), in: screen), .rightThird)
    }

    func testDragZonesOnAScreenWithNegativeOrigin() {
        let screen = CGRect(x: -3440, y: -214, width: 3440, height: 1440)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: -3440, y: 400), in: screen), .leftHalf)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: -1, y: 400), in: screen), .rightHalf)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: -1720, y: -214), in: screen), .maximize)
        XCTAssertEqual(Layout.dragAction(at: CGPoint(x: -1720, y: 1225), in: screen), .centerThird)
        XCTAssertNil(Layout.dragAction(at: CGPoint(x: -1720, y: 400), in: screen))
    }

    // จอจริง: จอกว้างอยู่ทางซ้ายของจอหลัก สูงกว่าทั้งด้านบนและด้านล่าง
    func testSharedEdgeBetweenTwoDisplays() {
        let benq = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let lg = CGRect(x: -3440, y: -214, width: 3440, height: 1440)

        // ขอบซ้ายของจอหลักต่อกับจอกว้างตลอดแนว
        XCTAssertTrue(Layout.touchesSharedEdge(at: CGPoint(x: 3, y: 500), in: benq, others: [lg], edge: 24))
        // ขอบขวา ขอบบน ขอบล่าง ของจอหลักไม่ต่อกับจอไหน
        XCTAssertFalse(Layout.touchesSharedEdge(at: CGPoint(x: 1919, y: 500), in: benq, others: [lg], edge: 24))
        XCTAssertFalse(Layout.touchesSharedEdge(at: CGPoint(x: 900, y: 0), in: benq, others: [lg], edge: 24))
        XCTAssertFalse(Layout.touchesSharedEdge(at: CGPoint(x: 900, y: 1079), in: benq, others: [lg], edge: 24))
        // ขอบขวาของจอกว้าง: ต่อกับจอหลักเฉพาะช่วงความสูงที่ซ้อนกัน
        XCTAssertTrue(Layout.touchesSharedEdge(at: CGPoint(x: -2, y: 500), in: lg, others: [benq], edge: 24))
        XCTAssertFalse(Layout.touchesSharedEdge(at: CGPoint(x: -2, y: -100), in: lg, others: [benq], edge: 24))
        XCTAssertFalse(Layout.touchesSharedEdge(at: CGPoint(x: -2, y: 1150), in: lg, others: [benq], edge: 24))
        // กลางจอ และจอเดี่ยว
        XCTAssertFalse(Layout.touchesSharedEdge(at: CGPoint(x: -1700, y: 500), in: lg, others: [benq], edge: 24))
        XCTAssertFalse(Layout.touchesSharedEdge(at: CGPoint(x: 0, y: 500), in: benq, others: [], edge: 24))
    }

    func testCenterTwoThirds() {
        let area = CGRect(x: 0, y: 30, width: 1920, height: 1050)
        XCTAssertEqual(Layout.frame(for: .centerTwoThirds, in: area), CGRect(x: 320, y: 30, width: 1280, height: 1050))
    }

    func testCycledThird() {
        // ยังไม่ได้อยู่ในช่องหนึ่งในสาม
        XCTAssertEqual(Layout.cycledThird(from: nil, forward: true), .leftThird)
        XCTAssertEqual(Layout.cycledThird(from: .leftHalf, forward: true), .leftThird)
        XCTAssertEqual(Layout.cycledThird(from: nil, forward: false), .rightThird)
        // เดินหน้า แล้ววนกลับ
        XCTAssertEqual(Layout.cycledThird(from: .leftThird, forward: true), .centerThird)
        XCTAssertEqual(Layout.cycledThird(from: .centerThird, forward: true), .rightThird)
        XCTAssertEqual(Layout.cycledThird(from: .rightThird, forward: true), .leftThird)
        // ถอยหลัง
        XCTAssertEqual(Layout.cycledThird(from: .rightThird, forward: false), .centerThird)
        XCTAssertEqual(Layout.cycledThird(from: .leftThird, forward: false), .rightThird)
        // ตัวคำสั่งเลื่อนเองไม่ใช่ช่อง
        XCTAssertNil(Layout.frame(for: .nextThird, in: CGRect(x: 0, y: 0, width: 900, height: 600)))
    }
}
