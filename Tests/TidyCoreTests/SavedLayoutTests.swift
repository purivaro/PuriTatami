import XCTest
@testable import TidyCore

final class SavedLayoutTests: XCTestCase {
    // MARK: จับคู่หน้าต่าง

    func testSingleWindowAlwaysMatchesEvenWhenTitleChanged() {
        XCTAssertEqual(LayoutMatch.assign(saved: ["Inbox (3)"], to: ["Inbox (12)"]), [0])
    }

    func testTitlesMatchRegardlessOfOrder() {
        // ตอนบันทึก: A อยู่หน้า B · ตอนนี้ B อยู่หน้า A — ต้องไม่สลับกัน
        XCTAssertEqual(LayoutMatch.assign(saved: ["A", "B"], to: ["B", "A"]), [1, 0])
    }

    func testUnmatchedTitlesFallBackToOrder() {
        XCTAssertEqual(LayoutMatch.assign(saved: ["A", "old"], to: ["new", "A"]), [1, 0])
        // ชื่อเปลี่ยนหมดทุกบาน: ตามลำดับ
        XCTAssertEqual(LayoutMatch.assign(saved: ["x", "y"], to: ["p", "q"]), [0, 1])
    }

    func testDuplicateTitlesAreUsedOnce() {
        XCTAssertEqual(LayoutMatch.assign(saved: ["Untitled", "Untitled"], to: ["Untitled", "Untitled"]), [0, 1])
    }

    func testFewerOrMoreWindowsThanSaved() {
        XCTAssertEqual(LayoutMatch.assign(saved: ["A", "B", "C"], to: ["C"]), [nil, nil, 0])
        XCTAssertEqual(LayoutMatch.assign(saved: ["A", "B"], to: ["zzz"]), [0, nil])
        XCTAssertEqual(LayoutMatch.assign(saved: ["A"], to: ["x", "A", "y"]), [1])
        XCTAssertEqual(LayoutMatch.assign(saved: ["A"], to: []), [nil])
    }

    func testEmptyTitlesMatchByOrderOnly() {
        XCTAssertEqual(LayoutMatch.assign(saved: ["", ""], to: ["", "named"]), [0, 1])
    }

    // MARK: ย้ายตามจอ

    // จอจริงของหลวงพี่: เดิม BenQ เป็นจอหลัก LG อยู่ซ้าย → ต่อมาสลับให้ LG เป็นจอหลัก BenQ อยู่ขวา
    private let lgLeft = CGRect(x: -3440, y: -214, width: 3440, height: 1440)
    private let benqMain = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let lgMain = CGRect(x: 0, y: 0, width: 3440, height: 1440)
    private let benqRight = CGRect(x: 3440, y: 214, width: 1920, height: 1080)

    func testSameScreensKeepFrame() {
        let frame = CGRect(x: -3440, y: -184, width: 1720, height: 1320)
        XCTAssertEqual(LayoutMatch.remap(frame, from: lgLeft, index: 0, onto: [lgLeft, benqMain]), frame)
    }

    func testMainDisplaySwitchedMovesWithItsScreen() {
        // ครึ่งซ้ายของ LG
        XCTAssertEqual(
            LayoutMatch.remap(CGRect(x: -3440, y: -184, width: 1720, height: 1320), from: lgLeft, index: 0,
                              onto: [lgMain, benqRight]),
            CGRect(x: 0, y: 30, width: 1720, height: 1320))
        // ครึ่งขวาของ BenQ
        XCTAssertEqual(
            LayoutMatch.remap(CGRect(x: 960, y: 30, width: 960, height: 1050), from: benqMain, index: 1,
                              onto: [lgMain, benqRight]),
            CGRect(x: 4400, y: 244, width: 960, height: 1050))
    }

    func testTwoIdenticalScreensUseSameOrder() {
        let a = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let b = CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        // บันทึกตอนสองจอนี้อยู่ที่อื่น: หน้าต่างบนจอที่สอง (ขวา) ต้องไปจอขวา
        let oldRight = CGRect(x: 5000, y: 300, width: 1920, height: 1080)
        let got = LayoutMatch.remap(CGRect(x: 5100, y: 400, width: 800, height: 600), from: oldRight, index: 1,
                                    onto: [a, b])
        XCTAssertEqual(got, CGRect(x: 2020, y: 100, width: 800, height: 600))
    }

    func testMissingScreenScalesIntoNearest() {
        // ถอด LG ออก เหลือ BenQ จอเดียว: ครึ่งซ้ายของ LG → ครึ่งซ้ายของ BenQ
        XCTAssertEqual(
            LayoutMatch.remap(CGRect(x: -3440, y: -214, width: 1720, height: 1440), from: lgLeft, index: 0,
                              onto: [benqMain]),
            CGRect(x: 0, y: 0, width: 960, height: 1080))
        // ไม่มีจอเลย (เครื่องไม่ต่อจอ): ไม่แตะ
        let frame = CGRect(x: 5, y: 5, width: 50, height: 50)
        XCTAssertEqual(LayoutMatch.remap(frame, from: lgLeft, index: 0, onto: []), frame)
    }

    func testCodableRoundTrip() throws {
        let layout = SavedLayout(name: "เขียนโค้ด", windows: [
            .init(app: "com.apple.Safari", appName: "Safari", title: "Docs",
                  frame: CGRect(x: 0, y: 30, width: 960, height: 1050), screen: benqMain, screenIndex: 1),
            .init(app: "com.apple.Safari", appName: "Safari", title: "Mail",
                  frame: CGRect(x: 960, y: 30, width: 960, height: 1050), screen: benqMain, screenIndex: 1),
            .init(app: "com.apple.Terminal", appName: "Terminal", title: "zsh",
                  frame: CGRect(x: -3440, y: -184, width: 1720, height: 1320), screen: lgLeft, screenIndex: 0),
        ])
        let decoded = try JSONDecoder().decode(SavedLayout.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(decoded, layout)
        XCTAssertEqual(layout.appNames, ["Safari", "Terminal"])
    }
}
