import AppKit
import TidyCore

/// ไอคอนบนแถบเมนู + เมนู
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let perform: (TidyAction) -> Void

    init(perform: @escaping (TidyAction) -> Void) {
        self.perform = perform
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refreshIcon()
    }

    func refreshIcon() {
        let image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Puri Tatami")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.appearsDisabled = Settings.shared.paused
        item.button?.toolTip = Settings.shared.paused ? "Puri Tatami (หยุดชั่วคราว)" : "Puri Tatami"
    }

    // สร้างใหม่ทุกครั้งที่เปิด — คีย์ลัด จำนวนจอ และสถานะสิทธิ์ เปลี่ยนได้ตลอด
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !AXIsProcessTrusted() {
            let warn = add(to: menu, "ยังไม่ได้รับสิทธิ์ควบคุมหน้าต่าง…", #selector(showOnboarding))
            warn.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            menu.addItem(.separator())
        }

        for group in TidyAction.groups {
            if group.title == "หลายจอ", NSScreen.screens.count < 2 { continue }
            if group.title == "มุมจอ" || group.title == "แบ่งสาม" {
                let parent = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
                parent.image = group.actions[0].glyph
                parent.submenu = NSMenu()
                group.actions.forEach { parent.submenu?.addItem(actionItem($0)) }
                menu.addItem(parent)
                if group.title == "แบ่งสาม" { menu.addItem(.separator()) }
            } else {
                group.actions.forEach { menu.addItem(actionItem($0)) }
                menu.addItem(.separator())
            }
        }

        let waiting = WindowKeeper.shared.waiting.count
        if waiting > 0 {
            let back = add(to: menu, "พา \(waiting) หน้าต่างกลับ Desktop เดิม", #selector(bringBack))
            back.image = NSImage(systemSymbolName: "arrow.uturn.backward.square", accessibilityDescription: nil)
            back.toolTip = "หน้าต่างที่ถูกย้ายมากองรวมกันและยังไม่ได้พากลับ — ระหว่างพา หน้าจอจะสลับ Desktop และเมาส์ถูกใช้ครู่หนึ่ง"
            menu.addItem(.separator())
        }

        let saved = NSMenuItem(title: "การจัดวางที่บันทึกไว้", action: nil, keyEquivalent: "")
        saved.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: nil)
        saved.submenu = NSMenu()
        for layout in LayoutStore.shared.items {
            let entry = add(to: saved.submenu!, layout.displayName, #selector(restoreLayout(_:)))
            show(Settings.shared.layoutShortcuts[layout.id], on: entry)
            entry.representedObject = layout.id
            entry.toolTip = "\(layout.windows.count) หน้าต่าง · \(layout.appNames.joined(separator: ", "))"
        }
        if !LayoutStore.shared.items.isEmpty { saved.submenu?.addItem(.separator()) }
        add(to: saved.submenu!, "บันทึกการจัดวางตอนนี้…", #selector(saveLayout))
        add(to: saved.submenu!, "จัดการชุดที่บันทึกไว้…", #selector(showLayouts))
        menu.addItem(saved)
        menu.addItem(.separator())

        let pause = add(to: menu, "หยุดชั่วคราว", #selector(togglePause))
        pause.state = Settings.shared.paused ? .on : .off
        menu.addItem(.separator())
        add(to: menu, "ตั้งค่า…", #selector(showSettings), key: ",")
        add(to: menu, "ออกจาก Puri Tatami", #selector(quit), key: "q")
    }

    private func actionItem(_ action: TidyAction) -> NSMenuItem {
        let item = NSMenuItem(title: action.title, action: #selector(run(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action.rawValue
        item.image = action.glyph
        show(Settings.shared.shortcuts[action], on: item)
        return item
    }

    private func show(_ shortcut: Shortcut?, on item: NSMenuItem) {
        guard let shortcut, let key = shortcut.menuKeyEquivalent else { return }
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = shortcut.flags
    }

    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func run(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = TidyAction(rawValue: raw) else { return }
        perform(action)
    }

    @objc private func restoreLayout(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let layout = LayoutStore.shared.items.first(where: { $0.id == id }) else { return }
        guard let outcome = LayoutStore.shared.restore(layout) else { return Windows.showOnboarding() }
        // จัดไม่ครบ (แอปยังไม่ได้เปิด / หน้าต่างเปิดไม่ครบ): เปิดแท็บการจัดวางให้เห็นว่าบานไหนไม่ได้จัด
        if !outcome.isComplete { Windows.showSettings(tab: .layouts) }
    }

    /// บันทึกแล้วเปิดหน้าตั้งค่าที่แท็บการจัดวาง ให้ตั้งชื่อชุดใหม่ได้ทันที
    @objc private func saveLayout() {
        guard AXIsProcessTrusted() else { return Windows.showOnboarding() }
        if LayoutStore.shared.saveCurrent() == nil { NSSound.beep() }
        Windows.showSettings(tab: .layouts)
    }

    @objc private func showLayouts() { Windows.showSettings(tab: .layouts) }
    @objc private func bringBack() { WindowKeeper.shared.bringBack() }
    @objc private func togglePause() { Settings.shared.paused.toggle() }
    @objc private func showSettings() { Windows.showSettings() }
    @objc private func showOnboarding() { Windows.showOnboarding() }
    @objc private func quit() { NSApp.terminate(nil) }
}
