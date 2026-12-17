# PuriTidy

แอปจัดหน้าต่างสำหรับ macOS อยู่บนแถบเมนู ใช้คีย์ลัดหรือลากหน้าต่างไปชนขอบจอเพื่อจัดเข้าช่อง
(แนวเดียวกับ [Tiles](https://www.sempliva.com/tiles/)) เขียนด้วย Swift ล้วน ไม่มี dependency ภายนอก

> โฟลเดอร์อยู่ใต้ `~/Dev/Rust/` เพราะตอนเริ่มยังไม่ได้เลือกภาษา — ตัวแอปเป็น Swift

## ทำอะไรได้

| จัดแบบ | คีย์ลัดตั้งต้น | ลากไปชน |
|---|---|---|
| ครึ่งซ้าย / ขวา | ⌥⌘← / ⌥⌘→ | ขอบซ้าย / ขวา |
| ครึ่งบน / ล่าง | ⌥⌘↑ / ⌥⌘↓ | — |
| มุมทั้งสี่ (หนึ่งในสี่) | ⌥⌘U I J K | มุมจอ |
| หนึ่งในสาม ถัดไป / ก่อนหน้า (ซ้าย → กลาง → ขวา → วน) | ⌃⌥→ / ⌃⌥← | — |
| หนึ่งในสาม ซ้าย / กลาง / ขวา แบบเจาะจง | ไม่ได้ตั้ง (ตั้งเองได้) | ขอบล่าง (ตามตำแหน่งซ้าย/กลาง/ขวา) |
| สองในสาม ซ้าย / กลาง / ขวา | ⌃⌘← / ⌃⌘↑ / ⌃⌘→ | — |
| เต็มจอ | ⌥⌘F | ขอบบน |
| กลางจอ (คงขนาด) | ⌥⌘C | — |
| คืนขนาดเดิม | ⌥⌘Y | — |
| ย้ายไปจอถัดไป / ก่อนหน้า | ⌃⌥⌘→ / ⌃⌥⌘← | ลากข้ามไปปล่อยที่ขอบของอีกจอ |

คีย์ลัดตั้งต้นเป็นชุดเดียวกับแอป Tiles (หลวงพี่เลือก 17 ธ.ค. 69) — ⌥⌘ ทับคีย์ลัดของบางแอป เช่น ⌥⌘I / ⌥⌘J / ⌥⌘U (เครื่องมือนักพัฒนาของเบราว์เซอร์) และ ⌥⌘← / ⌥⌘→ (สลับแท็บ): เพิ่มแอปนั้นใน "แอปที่ยกเว้น" หรือเปลี่ยนปุ่มในหน้าตั้งค่า

- เมนูบนแถบเมนูมีทุกคำสั่งพร้อมคีย์ลัด · หยุดชั่วคราวได้
- ตั้งค่า: คีย์ลัดทุกปุ่ม · ระยะห่างระหว่างหน้าต่าง · แอปที่ยกเว้น · เปิดเมื่อเข้าสู่ระบบ
- ขอบจอที่ต่อกับอีกจอ: ต้องค้างเมาส์ไว้ที่ขอบราว 0.3 วินาทีเงาจึงขึ้น (ลากผ่านไปอีกจอเฉย ๆ จะไม่ถูกจัด)
- สั่งจากสคริปต์ได้: `open -g "puritidy://leftHalf"` (ชื่อคำสั่ง = case ของ `TidyAction`)
- ใช้ Accessibility API ทางการ ไม่ต้องปิด SIP · ตอนอยู่เฉย ๆ ไม่มี timer ไม่ดักแป้นพิมพ์ทั้งหมด

**ไม่ได้ทำ (ตั้งใจ):** จัดเรียงอัตโนมัติแบบ BSP · ลากสลับหน้าต่าง · จำ layout แยกตาม Space
(macOS ไม่มี API ทางการสำหรับ Spaces) · รุ่น Windows · ลากหน้าต่างออกจากช่องแล้วคืนขนาดเดิมเอง (ใช้ ⌃⌥⌫ แทน)

## ต้องตั้งค่าในเครื่องสองอย่าง (หน้าต้อนรับพาไป)

1. System Settings → Privacy & Security → **Accessibility** → เปิดสวิตช์ PuriTidy
2. System Settings → Desktop & Dock → หัวข้อ Windows → ปิด *Drag windows to screen edges to tile* และ
   *Drag windows to menu bar to fill screen* — ไม่งั้นระบบของ macOS จะจัดหน้าต่างซ้อนกับ PuriTidy

## build

```bash
scripts/build-app.sh             # → build/PuriTidy.app
scripts/build-app.sh --install   # ติดตั้งที่ /Applications แล้วเปิด
```

ต้องมี Xcode (ใช้ `swift build`) · Apple silicon เท่านั้น · macOS 14 ขึ้นไป

### การเซ็นกับสิทธิ์ Accessibility

macOS ผูกสิทธิ์ Accessibility กับลายเซ็นของแอป สคริปต์เลือกใบรับรองเองตามลำดับ:
`Developer ID Application` → `Apple Development` → ไม่มีเลย = เซ็นชั่วคราว (ad-hoc)

- มีใบรับรอง: อนุญาตครั้งเดียว build ใหม่กี่รอบสิทธิ์ก็อยู่
- ad-hoc: **ทุกครั้งที่ build ใหม่ สิทธิ์หลุด** ต้องเข้า Accessibility ลบ PuriTidy ออกด้วยปุ่ม − แล้วเพิ่ม/เปิดใหม่
- สร้างใบรับรอง: Xcode → Settings → Accounts → ล็อกอิน → Manage Certificates… → + → Apple Development
- ใบรับรองขึ้นใน Keychain แต่ `security find-identity -v -p codesigning` ได้ 0 และมี `CSSMERR_TP_NOT_TRUSTED` = เครื่องขาดใบรับรองกลาง **Apple WWDR G3** — ดาวน์โหลด `AppleWWDRCAG3.cer` จาก www.apple.com/certificateauthority แล้วเพิ่มลง login keychain (เจอจริงบน Mac Studio 17 ธ.ค. 69)
- เปลี่ยนวิธีเซ็น (ad-hoc → ใบรับรอง หรือเปลี่ยนใบ): สวิตช์เดิมใน Accessibility ยังเปิดอยู่แต่ใช้ไม่ได้ ต้องลบรายการ PuriTidy ออกก่อนแล้วเพิ่ม `/Applications/PuriTidy.app` ใหม่
- ตรวจว่ารุ่นที่รันอยู่ได้สิทธิ์และคีย์ลัดครบ: `log show --last 5m --predicate 'subsystem == "com.purivaro.puritidy"'` → บรรทัด `เริ่มทำงาน · Accessibility true · คีย์ลัด 18/18`
- จะแจกให้เครื่องอื่นต้องเซ็นด้วย Developer ID แล้ว notarize (ยังไม่ได้ทำสคริปต์ส่วนนี้) · ขึ้น Mac App Store ไม่ได้ เพราะแอปที่คุมหน้าต่างแอปอื่นอยู่ใน sandbox ไม่ได้

## ทดสอบ

```bash
swift test                                                         # คำนวณตำแหน่ง + เมนู + คีย์ลัด
SNAPSHOT_DIR="$PWD/screenshots" swift test --filter ScreenTests   # วาดหน้าตั้งค่า/หน้าต้อนรับลง PNG ไว้เปิดดู
scripts/e2e.sh                                                     # กับแอปจริงที่เปิดอยู่ (ต้องได้สิทธิ์ Accessibility แล้ว)
```

`scripts/e2e.sh` เปิดหน้าต่าง "PuriTidy Test" สั่งจัดทุกแบบบนทุกจอผ่าน `puritidy://` แล้วอ่านกรอบจริงกลับมาเทียบ
ค่าที่ขึ้น `ok±1` = หน้าต่างสูงเต็มจอบนจอที่มี Dock ได้ความสูงขาด 1 pt (เช่น 1319 จาก 1320) — เกิดเฉพาะตอนระยะห่างเป็น 0 (ตั้งระยะห่าง 12 แล้วตรงพอดีทุกแบบ ทดสอบ 17 ธ.ค. 69) และเห็นกับหน้าต่างทดสอบของชุดนี้เท่านั้น ยังไม่ได้ยืนยันกับแอปอื่น

ทดสอบระยะห่าง: `defaults write com.purivaro.puritidy gap -float 12` → เปิดแอปใหม่ → `scripts/e2e.sh` → `defaults delete com.purivaro.puritidy gap`

ดูว่าแอปทำอะไรไปบ้าง (ทุกครั้งที่จัดหน้าต่าง รวมการลากไปปล่อยที่ขึ้นต้นด้วย `ลาก→`): `log show --last 10m --predicate 'subsystem == "com.purivaro.puritidy"'`

**ที่ชุดทดสอบไม่ครอบคลุม ต้องลองด้วยมือ:** ลากชนขอบ (ต้องใช้เมาส์จริง) · กดคีย์ลัดจริง · หน้าบันทึกคีย์ลัดใหม่

## โครงโค้ด

| ที่ | หน้าที่ |
|---|---|
| `Sources/TidyCore/Layout.swift` | คำนวณกรอบล้วน ๆ (ช่อง · ระยะห่าง · ย้ายจอ · โซนลากชนขอบ) ไม่แตะระบบ |
| `Sources/PuriTidy/WindowMover.swift` | ลงมือจัด + จำขนาดเดิม · จุดเดียวที่คีย์ลัด เมนู การลาก และ URL มาเรียก |
| `AXWindow.swift` · `Screens.swift` | คุยกับ Accessibility API · แปลงพิกัดจอ (AppKit y ขึ้น ↔ Accessibility y ลง) |
| `HotkeyCenter.swift` · `Shortcut.swift` | คีย์ลัดทั้งเครื่อง (Carbon `RegisterEventHotKey`) · ชุดตั้งต้น · ชื่อปุ่ม |
| `DragSnapper.swift` | ลากชนขอบ + เงาบอกตำแหน่ง |
| `StatusMenu.swift` · `SettingsView.swift` · `OnboardingView.swift` | หน้าตา |
| `Settings.swift` | ค่าตั้ง (UserDefaults `com.purivaro.puritidy`) · สถานะสิทธิ์ · เปิดเมื่อเข้าสู่ระบบ |
| `scripts/make-icon.swift` | วาดไอคอนแอป → `Resources/AppIcon.icns` |
