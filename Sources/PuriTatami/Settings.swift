import AppKit
import Combine
import ServiceManagement
import TidyCore

/// สิ่งที่คีย์ลัดหนึ่งชุดสั่งได้: จัดหน้าต่างที่ใช้งานอยู่ หรือเรียกคืนการจัดวางที่บันทึกไว้ (อ้างด้วย id ของชุด)
enum ShortcutTarget: Hashable {
    case action(TidyAction)
    case layout(UUID)

    var title: String {
        switch self {
        case .action(let action): return action.title
        case .layout(let id): return LayoutStore.shared.items.first { $0.id == id }?.displayName ?? ""
        }
    }
}

/// ค่าตั้งของผู้ใช้ เก็บใน UserDefaults
final class Settings: ObservableObject {
    static let shared = Settings()
    private let store = UserDefaults.standard

    /// ระยะห่างจากขอบจอและระหว่างหน้าต่าง (pt)
    @Published var gap: Double { didSet { store.set(gap, forKey: "gap") } }
    /// ลากหน้าต่างไปชนขอบจอเพื่อจัดช่อง
    @Published var dragEnabled: Bool { didSet { store.set(dragEnabled, forKey: "dragEnabled") } }
    /// จำตำแหน่งหน้าต่าง แล้วจัดคืนเมื่อจอกลับมาจากพักจอหรือต่อจอใหม่
    @Published var keepWindows: Bool { didSet { store.set(keepWindows, forKey: "keepWindows") } }
    /// ตอนจัดคืน พาหน้าต่างที่ถูกย้ายไปกอง Desktop เดียวกลับ Desktop เดิมด้วย (ใช้เมาส์และสลับหน้าจอครู่หนึ่ง)
    @Published var keepDesktops: Bool { didSet { store.set(keepDesktops, forKey: "keepDesktops") } }
    /// bundle id ของแอปที่ Puri Tatami ไม่แตะ
    @Published var ignored: [String] { didSet { store.set(ignored, forKey: "ignored") } }
    /// action ที่ไม่มีในนี้ = ไม่ได้ตั้งคีย์ลัด
    @Published var shortcuts: [TidyAction: Shortcut] { didSet { saveShortcuts() } }
    /// คีย์ลัดประจำการจัดวางที่บันทึกไว้ (คีย์ = id ของชุด)
    @Published var layoutShortcuts: [UUID: Shortcut] {
        didSet { store.set(try? JSONEncoder().encode(layoutShortcuts), forKey: "layoutShortcuts") }
    }
    /// ผ่านหน้าต้อนรับแล้ว
    @Published var onboarded: Bool { didSet { store.set(onboarded, forKey: "onboarded") } }

    // ไม่เก็บข้ามการเปิดแอป
    @Published var paused = false
    /// กำลังรอให้กดคีย์ลัดใหม่ในหน้าตั้งค่า — ต้องปล่อยคีย์ลัดทั้งหมดก่อน ไม่งั้นปุ่มที่กดจะไปจัดหน้าต่างแทน
    @Published var recording = false

    private init() {
        gap = store.object(forKey: "gap") as? Double ?? 0
        dragEnabled = store.object(forKey: "dragEnabled") as? Bool ?? true
        keepWindows = store.object(forKey: "keepWindows") as? Bool ?? true
        keepDesktops = store.object(forKey: "keepDesktops") as? Bool ?? true
        ignored = store.stringArray(forKey: "ignored") ?? []
        onboarded = store.bool(forKey: "onboarded")
        if let data = store.data(forKey: "shortcuts"),
           let saved = try? JSONDecoder().decode([String: Shortcut].self, from: data) {
            shortcuts = Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in
                TidyAction(rawValue: key).map { ($0, value) }
            })
        } else {
            shortcuts = Shortcut.defaults
        }
        layoutShortcuts = store.data(forKey: "layoutShortcuts")
            .flatMap { try? JSONDecoder().decode([UUID: Shortcut].self, from: $0) } ?? [:]
    }

    /// คีย์ลัดทั้งหมดที่ใช้งานได้ ทั้งของคำสั่งจัดหน้าต่างและของชุดการจัดวาง (ชุดที่ไม่มีอยู่แล้วไม่นับ จะได้ไม่จองปุ่มทิ้งไว้)
    var allShortcuts: [ShortcutTarget: Shortcut] {
        var all = Dictionary(uniqueKeysWithValues: shortcuts.map { (ShortcutTarget.action($0.key), $0.value) })
        for layout in LayoutStore.shared.items { all[.layout(layout.id)] = layoutShortcuts[layout.id] }
        return all
    }

    /// ตั้งคีย์ลัด (nil = ลบ) — ปุ่มชุดหนึ่งมีเจ้าของได้ที่เดียว ถ้าย้ายมาจากที่อื่นจะคืนเจ้าของเดิม
    @discardableResult
    func setShortcut(_ shortcut: Shortcut?, for target: ShortcutTarget) -> ShortcutTarget? {
        let previousOwner = shortcut.flatMap { wanted in
            allShortcuts.first { $0.value == wanted && $0.key != target }?.key
        }
        if let previousOwner { setShortcut(nil, for: previousOwner) }
        switch target {
        case .action(let action): shortcuts[action] = shortcut
        case .layout(let id): layoutShortcuts[id] = shortcut
        }
        return previousOwner
    }

    /// คืนคีย์ลัดของคำสั่งจัดหน้าต่างเป็นชุดตั้งต้น — ชุดการจัดวางที่ใช้ปุ่มซ้ำกับชุดตั้งต้นต้องคืนปุ่มให้ (คืน id ของชุดเหล่านั้น)
    @discardableResult
    func resetShortcuts() -> [UUID] {
        let clashing = layoutShortcuts.filter { Shortcut.defaults.values.contains($0.value) }.map(\.key)
        clashing.forEach { layoutShortcuts[$0] = nil }
        shortcuts = Shortcut.defaults
        return clashing
    }

    private func saveShortcuts() {
        let plain = Dictionary(uniqueKeysWithValues: shortcuts.map { ($0.key.rawValue, $0.value) })
        store.set(try? JSONEncoder().encode(plain), forKey: "shortcuts")
    }
}

/// สถานะของระบบที่ผู้ใช้ต้องตั้งเองนอกแอป — เช็คซ้ำเป็นระยะเฉพาะตอนมีหน้าต่างของเราเปิดอยู่
final class SystemStatus: ObservableObject {
    static let shared = SystemStatus()

    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    /// ระบบลากชนขอบจอของ macOS เอง (Desktop & Dock) ยังเปิดอยู่ — จะแย่งกับของเรา
    @Published private(set) var systemEdgeTilingOn = SystemStatus.readSystemEdgeTiling()

    private var timer: Timer?
    private var watchers = 0

    func startWatching() {
        watchers += 1
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stopWatching() {
        watchers = max(0, watchers - 1)
        if watchers == 0 {
            timer?.invalidate()
            timer = nil
        }
    }

    func refresh() {
        let granted = AXIsProcessTrusted()
        if granted != accessibilityGranted { accessibilityGranted = granted }
        let tiling = Self.readSystemEdgeTiling()
        if tiling != systemEdgeTilingOn { systemEdgeTilingOn = tiling }
    }

    private static func readSystemEdgeTiling() -> Bool {
        let domain = "com.apple.WindowManager" as CFString
        CFPreferencesAppSynchronize(domain)
        // ไม่มีค่า = ค่าตั้งต้นของ macOS คือเปิด
        func on(_ key: String) -> Bool { CFPreferencesCopyAppValue(key as CFString, domain) as? Bool ?? true }
        return on("EnableTilingByEdgeDrag") || on("EnableTopTilingByEdgeDrag")
    }

    /// ขึ้นกล่องขอสิทธิ์ของระบบ (ทำให้ Puri Tatami ไปอยู่ในรายการ) แล้วเปิดหน้า Accessibility
    func requestAccessibility() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    func openDesktopAndDockSettings() {
        open("x-apple.systempreferences:com.apple.Desktop-Settings.extension")
    }

    private func open(_ url: String) {
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }
}

enum AppVersion {
    /// เช่น `0.2.0 (28 · 1a2b3c4)` — ในวงเล็บคือลำดับและรหัส commit ที่ build (ลงท้าย `-dirty` = มีโค้ดที่ยังไม่ commit)
    static let text: String = {
        func value(_ key: String) -> String { Bundle.main.infoDictionary?[key] as? String ?? "?" }
        return "\(value("CFBundleShortVersionString")) (\(value("CFBundleVersion")) · \(value("PTCommit")))"
    }()
}

enum LaunchAtLogin {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// คืนข้อความผิดพลาดถ้าตั้งไม่ได้
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
