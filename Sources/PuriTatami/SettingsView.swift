import AppKit
import Combine
import SwiftUI
import TidyCore
import UniformTypeIdentifiers

/// แท็บที่เปิดอยู่ของหน้าตั้งค่า — แยกออกมาเพื่อให้เมนูสั่งเปิดตรงไปที่แท็บได้
final class SettingsNav: ObservableObject {
    enum Tab { case general, shortcuts, layouts, ignored }
    static let shared = SettingsNav()
    @Published var tab = Tab.general
}

struct SettingsView: View {
    @ObservedObject private var nav = SettingsNav.shared

    var body: some View {
        TabView(selection: $nav.tab) {
            GeneralTab().tabItem { Label("ทั่วไป", systemImage: "gearshape") }.tag(SettingsNav.Tab.general)
            ShortcutsTab().tabItem { Label("คีย์ลัด", systemImage: "keyboard") }.tag(SettingsNav.Tab.shortcuts)
            LayoutsTab().tabItem { Label("การจัดวาง", systemImage: "rectangle.3.group") }.tag(SettingsNav.Tab.layouts)
            IgnoredTab().tabItem { Label("แอปที่ยกเว้น", systemImage: "nosign") }.tag(SettingsNav.Tab.ignored)
        }
        .frame(width: 540, height: 600)
        .onAppear { SystemStatus.shared.startWatching() }
        .onDisappear { SystemStatus.shared.stopWatching() }
    }
}

// MARK: - การจัดวางที่บันทึกไว้

struct LayoutsTab: View {
    @ObservedObject private var layouts = LayoutStore.shared
    @StateObject private var recorder = ShortcutRecorder()
    @State private var deleting: SavedLayout?
    @State private var overwriting: SavedLayout?
    @FocusState private var focused: UUID?

    private let noPermission = "ยังไม่ได้รับสิทธิ์ควบคุมหน้าต่าง (Accessibility)"

    var body: some View {
        VStack(spacing: 0) {
            if layouts.items.isEmpty {
                ContentUnavailableView {
                    Label("ยังไม่มีการจัดวางที่บันทึกไว้", systemImage: "rectangle.3.group")
                } description: {
                    Text("จัดหน้าต่างของทุกแอปให้เข้าที่ แล้วบันทึกไว้เป็นชุด\nเรียกคืนได้ทุกเมื่อจากเมนูหรือหน้านี้")
                }
                .frame(maxHeight: .infinity)
            } else {
                Form {
                    Section {
                        ForEach($layouts.items) { $layout in row($layout) }
                    } footer: {
                        Text("เรียกคืน = ย้ายหน้าต่างของแอปที่เปิดอยู่ไปตามที่บันทึก (ไม่เปิดแอปให้) · แอปที่มีหลายหน้าต่างจับคู่ตามชื่อหน้าต่างก่อน แล้วตามลำดับ · ตั้งคีย์ลัดแล้วกดเรียกคืนได้ขณะใช้แอปอื่น (ยกเว้นแอปในแท็บแอปที่ยกเว้น) ถ้าจัดไม่ครบจะมีเสียงเตือน")
                    }
                }
                .formStyle(.grouped)
            }

            Divider()
            HStack(spacing: 12) {
                if recorder.recording != nil {
                    Text(recorder.note ?? "กดปุ่มที่ต้องการ · ⌫ ลบ · esc ยกเลิก")
                        .font(.callout)
                        .foregroundStyle(recorder.note == nil ? Color.secondary : Color.orange)
                } else if let message = layouts.message {
                    Text(message).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Button("บันทึกการจัดวางตอนนี้") {
                    layouts.message = layouts.saveCurrent() == nil
                        ? (AXIsProcessTrusted() ? "ไม่มีหน้าต่างเปิดอยู่ให้บันทึก" : noPermission)
                        : "บันทึกแล้ว ตั้งชื่อได้เลย"
                }
                .fixedSize()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .onAppear { focused = layouts.justAdded }
        .onChange(of: layouts.justAdded) { _, id in focused = id }
        .onChange(of: recorder.recording) { _, target in if target == nil { layouts.message = recorder.note } }
        .onDisappear { recorder.stop() }
        .confirmationDialog("ลบ “\(deleting?.name ?? "")”?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("ลบ", role: .destructive) {
                recorder.stop()
                if let deleting { layouts.delete(deleting.id) }
                layouts.message = nil
            }
            Button("ยกเลิก", role: .cancel) {}
        } message: {
            Text("ลบเฉพาะชุดที่บันทึกไว้ หน้าต่างที่เปิดอยู่ไม่ถูกแตะ")
        }
        .confirmationDialog("บันทึกทับ “\(overwriting?.name ?? "")”?", isPresented: Binding(
            get: { overwriting != nil }, set: { if !$0 { overwriting = nil } })) {
            Button("บันทึกทับ") {
                guard let overwriting else { return }
                layouts.message = layouts.overwrite(overwriting.id)
                    ? "บันทึกทับ “\(overwriting.name)” แล้ว"
                    : (AXIsProcessTrusted() ? "ไม่มีหน้าต่างเปิดอยู่ให้บันทึก" : noPermission)
            }
            Button("ยกเลิก", role: .cancel) {}
        } message: {
            Text("ตำแหน่งที่บันทึกไว้เดิมจะถูกแทนด้วยการจัดวางตอนนี้")
        }
    }

    private func row(_ layout: Binding<SavedLayout>) -> some View {
        let value = layout.wrappedValue
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("ชื่อชุด", text: layout.name, prompt: Text("ตั้งชื่อชุดนี้").foregroundStyle(.tertiary))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.leading)
                    .fontWeight(.medium)
                    .focused($focused, equals: value.id)
                Text("\(value.windows.count) หน้าต่าง · \(value.appNames.joined(separator: ", "))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 12)
            ShortcutField(target: .layout(value.id), emptyText: "ตั้งคีย์ลัด", minWidth: 64, recorder: recorder)
                .fixedSize()
            Button("เรียกคืน") { if layouts.restore(value) == nil { layouts.message = noPermission } }
            Menu {
                Button("บันทึกทับด้วยการจัดวางตอนนี้") { overwriting = value }
                Button("ลบ", role: .destructive) { deleting = value }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("บันทึกทับ หรือลบชุดนี้")
        }
    }
}

// MARK: - ทั่วไป

struct GeneralTab: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var status = SystemStatus.shared
    @State private var launchAtLogin = LaunchAtLogin.isOn
    @State private var launchError: String?

    var body: some View {
        Form {
            Section {
                Toggle("เปิด Puri Tatami เมื่อเข้าสู่ระบบ", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        launchError = LaunchAtLogin.set(on)
                        launchAtLogin = LaunchAtLogin.isOn
                    }))
                if let launchError {
                    Label("ตั้งไม่สำเร็จ: \(launchError)", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                Toggle(isOn: $settings.dragEnabled) {
                    Text("ลากหน้าต่างไปชนขอบจอเพื่อจัดช่อง")
                    Text("ขอบซ้าย/ขวา = ครึ่งจอ · มุม = หนึ่งในสี่ · ขอบบน = เต็มจอ · ขอบล่าง = หนึ่งในสาม")
                }
                Toggle(isOn: $settings.keepWindows) {
                    Text("จำตำแหน่งหน้าต่าง")
                    Text("จัดหน้าต่างคืนที่เดิมเมื่อจอกลับมาจากพักจอ ปลดล็อก หรือต่อจอใหม่")
                }
                Toggle(isOn: $settings.keepDesktops) {
                    Text("พากลับ Desktop เดิมด้วย")
                    Text("ถ้าหน้าต่างถูกย้ายมากองรวมกันบน Desktop เดียว Puri Tatami จะจับแถบชื่อแล้วพากลับทีละบาน ระหว่างนั้นหน้าจอสลับ Desktop และเมาส์ถูกใช้ครู่หนึ่ง ขยับเมาส์เพื่อหยุดได้")
                }
                .disabled(!settings.keepWindows)
                if settings.keepWindows, settings.keepDesktops, !Spaces.arrowShortcutsEnabled {
                    Label("ต้องเปิดคีย์ลัด “เลื่อนไปทางซ้าย/ขวาหนึ่ง Space” (⌃← ⌃→) ใน การตั้งค่าระบบ › แป้นพิมพ์ › ปุ่มลัดแป้นพิมพ์ › Mission Control",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }

            Section("ระยะห่าง") {
                LabeledContent {
                    HStack(spacing: 12) {
                        Slider(value: $settings.gap, in: 0...32, step: 2)
                        Text(settings.gap == 0 ? "ชิดกัน" : "\(Int(settings.gap)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                } label: {
                    Text("ระหว่างหน้าต่างและขอบจอ")
                }
            }

            Section("สถานะ") {
                StatusRow(ok: status.accessibilityGranted,
                          title: "สิทธิ์ควบคุมหน้าต่าง (Accessibility)",
                          okText: "ได้รับแล้ว",
                          problemText: "ยังไม่ได้รับ — Puri Tatami จัดหน้าต่างไม่ได้",
                          button: "เปิดการตั้งค่า") { status.requestAccessibility() }
                if settings.dragEnabled {
                    StatusRow(ok: !status.systemEdgeTilingOn,
                              title: "การลากชนขอบจอของ macOS เอง",
                              okText: "ปิดแล้ว ไม่แย่งกับ Puri Tatami",
                              problemText: "ยังเปิดอยู่ — จะจัดหน้าต่างซ้อนกับ Puri Tatami",
                              button: "เปิด Desktop & Dock") { status.openDesktopAndDockSettings() }
                    if status.systemEdgeTilingOn {
                        Text("ในหัวข้อ Windows ให้ปิด “Drag windows to screen edges to tile” และ “Drag windows to menu bar to fill screen”")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("รุ่น") { Text(AppVersion.text).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
    }
}

struct StatusRow: View {
    let ok: Bool
    let title: String
    let okText: String
    let problemText: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(ok ? okText : problemText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !ok { Button(button, action: action) }
        }
    }
}

// MARK: - คีย์ลัด

/// รอรับปุ่มที่ผู้ใช้กดเพื่อตั้งเป็นคีย์ลัดใหม่
final class ShortcutRecorder: ObservableObject {
    @Published private(set) var recording: ShortcutTarget?
    @Published var note: String?
    private var monitor: Any?
    private var leaving: AnyCancellable?

    func toggle(_ target: ShortcutTarget) {
        recording == target ? stop() : start(target)
    }

    private func start(_ target: ShortcutTarget) {
        stop()
        recording = target
        Settings.shared.recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
            return nil
        }
        // ปิดหน้าต่างหรือสลับไปแอปอื่นทั้งที่ยังรอปุ่มอยู่ = เลิกรอ ไม่งั้นคีย์ลัดทั้งหมดค้างปิด (onDisappear ไม่มาตอนปิดหน้าต่าง)
        leaving = NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification))
            .sink { [weak self] _ in self?.stop() }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        leaving = nil
        note = nil
        recording = nil
        if Settings.shared.recording { Settings.shared.recording = false }
    }

    private func handle(_ event: NSEvent) {
        guard let target = recording else { return }
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if flags.isEmpty, event.keyCode == 53 {             // esc = ยกเลิก
            stop()
            return
        }
        if flags.isEmpty, event.keyCode == 51 || event.keyCode == 117 {   // ⌫ = ลบคีย์ลัด
            Settings.shared.setShortcut(nil, for: target)
            stop()
            return
        }
        guard !flags.intersection([.control, .option, .command]).isEmpty else {
            note = "คีย์ลัดต้องมีปุ่ม ⌃ ⌥ หรือ ⌘ อย่างน้อยหนึ่งปุ่ม"
            return
        }
        let shortcut = Shortcut(keyCode: Int(event.keyCode), flags: flags)
        let previousOwner = Settings.shared.setShortcut(shortcut, for: target)
        stop()
        note = previousOwner.map { "\(shortcut.display) เคยเป็นของ “\($0.title)” — ย้ายมาให้ “\(target.title)” แล้ว" }
    }
}

/// ช่องตั้งคีย์ลัด: กดแล้วรอรับปุ่ม + ปุ่มลบ — ใช้ทั้งแท็บคีย์ลัดและแท็บการจัดวาง
private struct ShortcutField: View {
    let target: ShortcutTarget
    let emptyText: String
    let minWidth: CGFloat
    @ObservedObject var recorder: ShortcutRecorder
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        let isRecording = recorder.recording == target
        let shortcut = settings.allShortcuts[target]
        HStack(spacing: 6) {
            Button { recorder.toggle(target) } label: {
                Text(isRecording ? "กดปุ่มที่ต้องการ…" : (shortcut?.display ?? emptyText))
                    .foregroundStyle(isRecording ? Color.accentColor : (shortcut == nil ? .secondary : .primary))
                    .frame(minWidth: minWidth)
            }
            Button {
                recorder.stop()
                settings.setShortcut(nil, for: target)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tertiary)
            .opacity(shortcut == nil ? 0 : 1)
            .disabled(shortcut == nil)
            .help("ลบคีย์ลัดนี้")
        }
    }
}

struct ShortcutsTab: View {
    @ObservedObject private var settings = Settings.shared
    @StateObject private var recorder = ShortcutRecorder()

    var body: some View {
        VStack(spacing: 0) {
            Form {
                ForEach(TidyAction.groups, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.actions, id: \.self) { action in
                            row(action)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Text(recorder.note ?? "กดที่ช่องแล้วกดปุ่มที่ต้องการ · ⌫ ลบ · esc ยกเลิก")
                    .font(.callout)
                    .foregroundStyle(recorder.note == nil ? Color.secondary : Color.orange)
                    .lineLimit(2)
                Spacer()
                Button("คืนค่าตั้งต้น") {
                    recorder.stop()
                    let names = settings.resetShortcuts().map { "“\(ShortcutTarget.layout($0).title)”" }
                    recorder.note = names.isEmpty
                        ? nil : "ชุดการจัดวาง \(names.joined(separator: ", ")) ใช้ปุ่มซ้ำกับค่าตั้งต้น จึงไม่มีคีย์ลัดแล้ว"
                }
                .disabled(settings.shortcuts == Shortcut.defaults)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .onDisappear { recorder.stop() }
    }

    private func row(_ action: TidyAction) -> some View {
        LabeledContent {
            ShortcutField(target: .action(action), emptyText: "ไม่ได้ตั้ง", minWidth: 118, recorder: recorder)
        } label: {
            Label { Text(action.title) } icon: { Image(nsImage: action.glyph).frame(width: 22) }
        }
    }
}

// MARK: - แอปที่ยกเว้น

struct IgnoredTab: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        VStack(spacing: 0) {
            if settings.ignored.isEmpty {
                ContentUnavailableView {
                    Label("ยังไม่มีแอปที่ยกเว้น", systemImage: "app.dashed")
                } description: {
                    Text("Puri Tatami จะไม่จัดหน้าต่างของแอปที่เพิ่มไว้ที่นี่\nคีย์ลัดจะส่งต่อให้แอปนั้นใช้เองตามปกติ")
                }
                .frame(maxHeight: .infinity)
            } else {
                Form {
                    Section {
                        ForEach(settings.ignored, id: \.self) { id in
                            row(id)
                        }
                    } footer: {
                        Text("Puri Tatami จะไม่จัดหน้าต่างของแอปเหล่านี้ และคีย์ลัดจะส่งต่อให้แอปนั้นใช้เองตามปกติ")
                    }
                }
                .formStyle(.grouped)
            }

            Divider()
            HStack {
                Spacer()
                Menu("เพิ่มแอป") {
                    let running = runningApps
                    if !running.isEmpty {
                        Section("แอปที่เปิดอยู่") {
                            ForEach(running, id: \.id) { app in
                                Button(app.name) { settings.ignored.append(app.id) }
                            }
                        }
                    }
                    Button("เลือกจากโฟลเดอร์ Applications…") { pickApp() }
                }
                .fixedSize()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }

    private func row(_ id: String) -> some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        return HStack(spacing: 10) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 24, height: 24)
            } else {
                Image(systemName: "app.dashed").frame(width: 24, height: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? id)
                if url == nil {
                    Text("ไม่พบแอปนี้ในเครื่องแล้ว").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                settings.ignored.removeAll { $0 == id }
            } label: {
                Image(systemName: "minus.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("เอาออกจากรายการ")
        }
    }

    private var runningApps: [(id: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let id = app.bundleIdentifier, !settings.ignored.contains(id),
                      id != Bundle.main.bundleIdentifier else { return nil }
                return (id, app.localizedName ?? id)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "ยกเว้นแอปนี้"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !settings.ignored.contains(id) {
                settings.ignored.append(id)
            }
        }
    }
}
