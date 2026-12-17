import SwiftUI
import TidyCore

/// หน้าต้อนรับ: พาตั้งค่าสองอย่างที่ต้องทำนอกแอป แล้วบอกวิธีใช้สั้น ๆ
struct OnboardingView: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var status = SystemStatus.shared
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("ยินดีต้อนรับสู่ Puri Tatami").font(.title2.bold())
                    Text("จัดหน้าต่างให้เป็นระเบียบด้วยคีย์ลัด หรือลากไปชนขอบจอ")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                step(number: 1) {
                    StatusRow(ok: status.accessibilityGranted,
                              title: "อนุญาตให้ Puri Tatami ควบคุมหน้าต่าง",
                              okText: "ได้รับสิทธิ์ Accessibility แล้ว",
                              problemText: "กดปุ่มแล้วเปิดสวิตช์ของ Puri Tatami ในรายการ Accessibility",
                              button: "เปิดการตั้งค่า") { status.requestAccessibility() }
                }
                Divider().padding(.leading, 44)
                step(number: 2) {
                    StatusRow(ok: !status.systemEdgeTilingOn || !settings.dragEnabled,
                              title: "ปิดการลากชนขอบจอของ macOS เอง",
                              okText: settings.dragEnabled ? "ปิดแล้ว ไม่แย่งกับ Puri Tatami" : "ไม่จำเป็น เพราะปิดการลากของ Puri Tatami ไว้",
                              problemText: "ในหัวข้อ Windows ปิด “Drag windows to screen edges to tile” และ “Drag windows to menu bar to fill screen”",
                              button: "เปิด Desktop & Dock") { status.openDesktopAndDockSettings() }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                Text("ลองใช้").font(.headline)
                hint(.leftHalf, "ครึ่งซ้าย / ขวา", keys: [.leftHalf, .rightHalf])
                hint(.centerThird, "เลื่อนช่องหนึ่งในสาม ก่อนหน้า / ถัดไป", keys: [.previousThird, .nextThird])
                hint(.maximize, "เต็มจอ", keys: [.maximize])
                Text("คีย์ลัดทั้งหมดดูและแก้ได้จากไอคอน \(Image(systemName: "rectangle.split.2x1")) บนแถบเมนู")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button(status.accessibilityGranted ? "เริ่มใช้งาน" : "ไว้ทีหลัง") { done() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(28)
        .frame(width: 600)
        .onAppear { status.startWatching() }
        .onDisappear { status.stopWatching() }
    }

    private func step<Content: View>(number: Int, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.callout.bold())
                .foregroundStyle(.secondary)
                .frame(width: 20)
            content()
        }
        .padding(14)
    }

    private func hint(_ icon: TidyAction, _ text: String, keys: [TidyAction]) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: icon.glyph).frame(width: 22)
            Text(text)
            Spacer()
            Text(keys.compactMap { settings.shortcuts[$0]?.display }.joined(separator: "   "))
                .foregroundStyle(.secondary)
        }
    }
}
