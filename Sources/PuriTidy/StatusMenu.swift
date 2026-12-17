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
        let image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "PuriTidy")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.appearsDisabled = Settings.shared.paused
        item.button?.toolTip = Settings.shared.paused ? "PuriTidy (หยุดชั่วคราว)" : "PuriTidy"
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

        let pause = add(to: menu, "หยุดชั่วคราว", #selector(togglePause))
        pause.state = Settings.shared.paused ? .on : .off
        menu.addItem(.separator())
        add(to: menu, "ตั้งค่า…", #selector(showSettings), key: ",")
        add(to: menu, "ออกจาก PuriTidy", #selector(quit), key: "q")
    }

    private func actionItem(_ action: TidyAction) -> NSMenuItem {
        let item = NSMenuItem(title: action.title, action: #selector(run(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action.rawValue
        item.image = action.glyph
        if let shortcut = Settings.shared.shortcuts[action], let key = shortcut.menuKeyEquivalent {
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = shortcut.flags
        }
        return item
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

    @objc private func togglePause() { Settings.shared.paused.toggle() }
    @objc private func showSettings() { Windows.showSettings() }
    @objc private func showOnboarding() { Windows.showOnboarding() }
    @objc private func quit() { NSApp.terminate(nil) }
}
