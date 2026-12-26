#!/bin/zsh
# build → "build/Puri Tatami.app" (เซ็นแล้ว)
#   scripts/build-app.sh             build อย่างเดียว
#   scripts/build-app.sh --install   build แล้วติดตั้งที่ /Applications และเปิด
#
# การเซ็น: macOS ผูกสิทธิ์ Accessibility ไว้กับลายเซ็นของแอป
#   - มีใบรับรอง "Developer ID Application" หรือ "Apple Development" ใน keychain → ใช้ใบนั้น สิทธิ์อยู่ต่อแม้ build ใหม่
#   - ไม่มี → เซ็นชั่วคราว (ad-hoc) ต้องอนุญาต Accessibility ใหม่ทุกครั้งที่ build
#   บังคับใบที่ใช้: SIGN_IDENTITY="ชื่อใบรับรอง" scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="0.2.0"     # เปลี่ยนเมื่อความสามารถเปลี่ยน — BUILD กับ COMMIT ตามมาเองจาก git ใช้แยกว่าเครื่องไหนใช้ build ไหน
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 0)"
COMMIT="$(git describe --always --dirty --exclude '*' 2>/dev/null || echo 'ไม่ทราบ')"
# bundle id คงชื่อเดิม (แอปเคยชื่อ PuriTidy): เปลี่ยนแล้วสิทธิ์ Accessibility ค่าตั้ง และชุดการจัดวางที่บันทึกไว้จะหลุด
BUNDLE_ID="com.purivaro.puritidy"
APP="build/Puri Tatami.app"

# Apple silicon เท่านั้น — Xcode รุ่นนี้เลิกรองรับการ build ให้ Intel แล้ว
swift build -c release
BIN=".build/release/PuriTatami"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PuriTatami"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Puri Tatami</string>
  <key>CFBundleDisplayName</key><string>Puri Tatami</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleExecutable</key><string>PuriTatami</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>PTCommit</key><string>${COMMIT}</string>
  <key>CFBundleDevelopmentRegion</key><string>th</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Purivaro</string>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>${BUNDLE_ID}</string>
    <key>CFBundleURLSchemes</key><array><string>puritatami</string><string>puritidy</string></array>
  </dict></array>
</dict></plist>
PLIST

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  for kind in "Developer ID Application" "Apple Development"; do
    SIGN_IDENTITY="$(print -r -- "$IDENTITIES" | sed -n "s/.*\"\(${kind}[^\"]*\)\".*/\1/p" | head -1)"
    [[ -n "$SIGN_IDENTITY" ]] && break
  done
fi

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP"
  echo "เซ็นด้วย: $SIGN_IDENTITY"
else
  codesign --force --sign - "$APP"
  echo "⚠ ไม่พบใบรับรองใน keychain — เซ็นชั่วคราว (ต้องอนุญาต Accessibility ใหม่ทุกครั้งที่ build)"
fi

if [[ "${1:-}" == "--install" ]]; then
  pkill -x PuriTatami 2>/dev/null || true
  pkill -x PuriTidy 2>/dev/null || true          # ชื่อเดิม: ปิดและลบตัวเก่า ไม่งั้นมีสองแอป bundle id เดียวกัน
  rm -rf "/Applications/PuriTidy.app" "/Applications/Puri Tatami.app"
  cp -R "$APP" /Applications/
  open "/Applications/Puri Tatami.app"
  echo "ติดตั้งและเปิดแล้ว: /Applications/Puri Tatami.app · รุ่น $VERSION ($BUILD · $COMMIT)"
else
  echo "build แล้ว: $APP · รุ่น $VERSION ($BUILD · $COMMIT)"
fi
