import Carbon.HIToolbox
import OSLog

/// คีย์ลัดที่ใช้ได้ทั้งเครื่อง ผ่าน RegisterEventHotKey ของ Carbon
/// (ระบบส่งมาให้เฉพาะปุ่มที่ลงทะเบียน จึงไม่ต้องดักแป้นพิมพ์ทั้งหมด และไม่กินเครื่องตอนอยู่เฉย ๆ)
final class HotkeyCenter {
    private var refs: [EventHotKeyRef] = []
    private var handlers: [UInt32: () -> Void] = [:]
    private var installed = false
    private let log = Logger(subsystem: "com.purivaro.puritidy", category: "hotkeys")

    /// จำนวนคีย์ลัดที่ลงทะเบียนสำเร็จอยู่ตอนนี้
    var count: Int { refs.count }

    /// ยกเลิกชุดเดิมทั้งหมดแล้วลงทะเบียนชุดใหม่
    func set(_ bindings: [(shortcut: Shortcut, handler: () -> Void)]) {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        handlers.removeAll()
        guard !bindings.isEmpty else { return }
        installHandlerIfNeeded()

        for (index, binding) in bindings.enumerated() {
            let id = UInt32(index + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(binding.shortcut.keyCode, binding.shortcut.modifiers,
                                             EventHotKeyID(signature: 0x5054_4459 /* 'PTDY' */, id: id),
                                             GetEventDispatcherTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                handlers[id] = binding.handler
            } else {
                // มักแปลว่าแอปอื่นจองปุ่มชุดนี้ไว้แล้ว
                log.error("ลงทะเบียนคีย์ลัด \(binding.shortcut.display, privacy: .public) ไม่ได้ (\(status))")
            }
        }
    }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue().handlers[id.id]?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }
}
