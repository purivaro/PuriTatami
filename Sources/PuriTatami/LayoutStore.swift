import AppKit
import OSLog
import TidyCore

extension SavedLayout {
    /// ชื่อที่ใช้แสดง (ผู้ใช้ลบชื่อจนว่างได้)
    var displayName: String { name.isEmpty ? "(ยังไม่ได้ตั้งชื่อ)" : name }
}

/// การจัดวางที่ผู้ใช้บันทึกไว้เป็นชุด (เก็บใน UserDefaults) + ลงมือบันทึกและเรียกคืน
final class LayoutStore: ObservableObject {
    static let shared = LayoutStore()

    /// ผลของการเรียกคืนหนึ่งครั้ง — บอกผู้ใช้ตรง ๆ ว่าบานไหนไม่ได้จัดเพราะอะไร
    struct Outcome: Equatable {
        var placed = 0
        var closedApps: [String] = []
        var missingWindows = 0

        var isComplete: Bool { closedApps.isEmpty && missingWindows == 0 }

        var summary: String {
            var parts = [placed > 0 ? "จัดแล้ว \(placed) หน้าต่าง" : "ไม่มีหน้าต่างให้จัด"]
            if !closedApps.isEmpty { parts.append("ยังไม่ได้เปิด: \(closedApps.joined(separator: ", "))") }
            if missingWindows > 0 { parts.append("เปิดไม่ครบ \(missingWindows) บาน") }
            return parts.joined(separator: " · ")
        }
    }

    @Published var items: [SavedLayout] {
        didSet { store.set(try? JSONEncoder().encode(items), forKey: "layouts") }
    }
    /// ชุดที่เพิ่งสร้าง — หน้าตั้งค่าใช้พาเคอร์เซอร์ไปที่ช่องชื่อ
    @Published var justAdded: UUID?
    /// ผลของคำสั่งล่าสุด แสดงที่ท้ายแท็บการจัดวาง
    @Published var message: String?

    private let store = UserDefaults.standard
    private let log = Logger(subsystem: "com.purivaro.puritidy", category: "layouts")

    private init() {
        items = store.data(forKey: "layouts").flatMap { try? JSONDecoder().decode([SavedLayout].self, from: $0) } ?? []
    }

    /// หน้าต่างปกติทุกบานที่เปิดอยู่ตอนนี้ (ไม่รวมแอปที่ยกเว้น บานที่ย่อเก็บ และบานเต็มจอ) — nil = ยังไม่ได้สิทธิ์
    private func currentWindows() -> [SavedLayout.Window]? {
        guard AXIsProcessTrusted() else { return nil }
        let screens = Screens.all
        let ignored = Set(Settings.shared.ignored)
        var windows: [SavedLayout.Window] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, !ignored.contains(id) else { continue }
            for window in AXWindow.all(pid: app.processIdentifier, timeout: 1) where !window.isFullscreen {
                guard let frame = window.frame, let screen = Screens.containing(frame) else { continue }
                windows.append(.init(app: id, appName: app.localizedName ?? id, title: window.title, frame: frame,
                                     screen: screen.frame, screenIndex: screens.firstIndex(of: screen) ?? 0))
            }
        }
        return windows
    }

    /// บันทึกการจัดวางตอนนี้เป็นชุดใหม่ — nil = ยังไม่ได้สิทธิ์ หรือไม่มีหน้าต่างเปิดอยู่เลย
    @discardableResult
    func saveCurrent(name: String? = nil) -> SavedLayout? {
        guard let windows = currentWindows(), !windows.isEmpty else { return nil }
        let layout = SavedLayout(name: name ?? nextName(), windows: windows)
        items.append(layout)
        justAdded = layout.id
        log.notice("บันทึกชุด \(layout.name, privacy: .public) · \(windows.count) หน้าต่าง")
        return layout
    }

    /// บันทึกทับชุดเดิมด้วยการจัดวางตอนนี้ (ชื่อเดิม)
    @discardableResult
    func overwrite(_ id: UUID) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }),
              let windows = currentWindows(), !windows.isEmpty else { return false }
        items[index].windows = windows
        return true
    }

    /// ลบชุดพร้อมคีย์ลัดของชุด ไม่งั้นปุ่มนั้นถูกจองไว้ทั้งเครื่องโดยไม่มีอะไรให้เรียก
    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        Settings.shared.layoutShortcuts[id] = nil
    }

    private func nextName() -> String {
        let used = Set(items.map(\.name))
        return (1...).lazy.map { "การจัดวาง \($0)" }.first { !used.contains($0) }!
    }

    /// จัดหน้าต่างตามชุดที่บันทึก — nil = ยังไม่ได้สิทธิ์
    @discardableResult
    func restore(_ layout: SavedLayout) -> Outcome? {
        guard AXIsProcessTrusted() else { return nil }
        let screens = Screens.all.map(\.frame)
        var outcome = Outcome()
        var targets: [(window: AXWindow, frame: CGRect)] = []
        var matched = 0
        var seen = Set<String>()
        for app in layout.windows.map(\.app) where seen.insert(app).inserted {
            let saved = layout.windows.filter { $0.app == app }
            guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app).first else {
                outcome.closedApps.append(saved[0].appName)
                continue
            }
            let current = AXWindow.all(pid: running.processIdentifier, timeout: 1)
            let picks = LayoutMatch.assign(saved: saved.map(\.title), to: current.map(\.title))
            for (window, pick) in zip(saved, picks) {
                guard let pick else {
                    outcome.missingWindows += 1
                    continue
                }
                matched += 1
                let target = LayoutMatch.remap(window.frame, from: window.screen, index: window.screenIndex,
                                               onto: screens)
                // บานที่อยู่ตรงที่อยู่แล้วไม่ต้องแตะ
                if current[pick].frame.map({ $0.isClose(to: target) }) != true { targets.append((current[pick], target)) }
            }
        }
        targets.forEach { $0.window.setFrame($0.frame) }
        NotificationCenter.default.post(name: .windowsPlaced, object: nil)
        outcome.placed = matched
        // แอปที่ยังบีบขนาดตามจอเดิมตอนย้ายข้ามจอ: ตั้งซ้ำอีกรอบ (แบบเดียวกับคำสั่งย้ายจอ)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            for target in targets where target.window.frame.map({ !$0.isClose(to: target.frame) }) == true {
                target.window.setFrame(target.frame)
            }
        }
        log.notice("เรียกคืนชุด \(layout.name, privacy: .public) · \(outcome.summary, privacy: .public) · ย้ายจริง \(targets.count)")
        message = "“\(layout.name)” — \(outcome.summary)"
        return outcome
    }
}
