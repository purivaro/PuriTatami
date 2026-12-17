#!/bin/zsh
# ทดสอบการจัดหน้าต่างกับ PuriTidy ที่เปิดอยู่จริง (จะมีหน้าต่าง "PuriTidy Test" ขึ้นมาราว 40 วินาที)
# ตัวทดสอบสั่งเฉพาะหน้าต่างของตัวเอง (ส่ง pid ไปกับทุกคำสั่ง) จึงทำงานต่อระหว่างทดสอบได้
set -euo pipefail
cd "$(dirname "$0")/.."
pgrep -x PuriTidy >/dev/null || { echo "PuriTidy ยังไม่ได้เปิด"; exit 2; }
# ห่อเป็น .app ที่มี bundle id — ชุดที่บันทึกไว้อ้างแอปด้วย bundle id แอปที่ไม่มีจะไม่ถูกบันทึก
APP=.build/e2e/PuriTidyE2E.app/Contents
mkdir -p "$APP/MacOS"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.purivaro.puritidy.e2e</string>
  <key>CFBundleName</key><string>PuriTidy Test</string>
  <key>CFBundleExecutable</key><string>PuriTidyE2E</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
swiftc -O scripts/e2e/main.swift -o "$APP/MacOS/PuriTidyE2E"
exec "$APP/MacOS/PuriTidyE2E"
