#!/bin/zsh
# ทดสอบการจัดหน้าต่างกับ Puri Tatami ที่เปิดอยู่จริง (จะมีหน้าต่าง "Puri Tatami Test" ขึ้นมาราว 40 วินาที)
# คำสั่งจัดช่องส่ง pid ของตัวทดสอบไปด้วยทุกครั้ง จึงไม่ไปจัดหน้าต่างที่กำลังใช้งานอยู่
# ช่วงท้าย (จำ/จัดคืน และชุดที่บันทึกไว้) ทำกับทุกหน้าต่างบนเครื่อง แต่ย้ายเฉพาะบานที่ไม่อยู่ที่เดิม = หน้าต่างทดสอบ
# ท้ายสุดปิด Puri Tatami แล้วเปิดใหม่หนึ่งครั้ง
# ระหว่างรัน อย่าคลิกเมาส์หรือสลับ Desktop: Puri Tatami จำตำแหน่งใหม่ทุกครั้งที่ปล่อยเมาส์ ถ้าคลิกตรงจังหวะที่ตัวทดสอบ
# เพิ่งย้ายหน้าต่าง (เลียนแบบระบบย้ายตอนจอดับ) ตำแหน่งที่ย้ายจะถูกจำ แล้วข้อ "จำแล้วจัดคืน" กับข้อถัดไปจะไม่ผ่าน
set -euo pipefail
cd "$(dirname "$0")/.."
pgrep -x PuriTatami >/dev/null || { echo "Puri Tatami ยังไม่ได้เปิด"; exit 2; }
# ห่อเป็น .app ที่มี bundle id — ชุดที่บันทึกไว้อ้างแอปด้วย bundle id แอปที่ไม่มีจะไม่ถูกบันทึก
APP=.build/e2e/PuriTatamiE2E.app/Contents
mkdir -p "$APP/MacOS"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.purivaro.puritidy.e2e</string>
  <key>CFBundleName</key><string>Puri Tatami Test</string>
  <key>CFBundleExecutable</key><string>PuriTatamiE2E</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
swiftc -O scripts/e2e/main.swift -o "$APP/MacOS/PuriTatamiE2E"
exec "$APP/MacOS/PuriTatamiE2E"
