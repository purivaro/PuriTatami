#!/bin/zsh
# ทดสอบการพาหน้าต่างข้าม Desktop กับ Puri Tatami ที่เปิดอยู่จริง (ราว 1 นาทีครึ่ง)
# ใช้หน้าต่างทดสอบของตัวเอง "Puri Tatami Space Test" ไม่แตะหน้าต่างอื่น — แต่ Puri Tatami จะใช้เมาส์เอง และจอที่ทดสอบจะสลับ
# Desktop ให้เห็น: ระหว่างรัน อย่าแตะเมาส์ (ขยับเมาส์ = Puri Tatami หยุดพา แล้วข้อนั้นไม่ผ่าน)
# ต้องมี: จอที่ทดสอบมี Desktop อย่างน้อย 2 อัน และกำลังเปิด Desktop 1 · คีย์ลัด ⌃← ⌃→ ของ Mission Control เปิดอยู่
# ใช้: scripts/e2e-desktops.sh [x y]   — มุมบนซ้ายของหน้าต่างทดสอบ (เลือกจอที่จะทดสอบ) ไม่ใส่ = 600 300 บนจอหลัก
set -uo pipefail
cd "$(dirname "$0")/.."
pgrep -x PuriTatami >/dev/null || { echo "Puri Tatami ยังไม่ได้เปิด"; exit 2; }
B=.build/e2e-desktops
mkdir -p $B
swiftc -O scripts/e2e-desktops/holder.swift -o $B/holder || exit 2
swiftc -O scripts/e2e-desktops/probe.swift -o $B/probe || exit 2
X=${1:-600} Y=${2:-300}
fail=0
T0=$(date "+%Y-%m-%d %H:%M:%S")
# บรรทัดของหน้าต่างทดสอบจากตัวอ่าน เช่น "จอ2-D2  holder  3700,300 460x312" (มี * = Desktop นั้นกำลังเปิดอยู่)
win() { $B/probe $H | tail -n +3 | tr '\n' ' '; }
check() {   # check <คำอธิบาย> <ข้อความที่ต้องพบ> [<ข้อความที่ต้องไม่พบ>] — รอผลได้ถึง 15 วินาที (Puri Tatami รอเมาส์นิ่งก่อนเริ่มพา)
  local got=""
  for _ in {1..30}; do
    got="$(win)"
    if [[ "$got" == *"$2"* && ( -z "${3:-}" || "$got" != *"$3"* ) ]]; then echo "ok    $1 · $got"; return; fi
    sleep 0.5
  done
  echo "FAIL  $1 · ได้ $got"; fail=$((fail+1)); return 1
}
# ลำดับของจอที่ทดสอบ นับจากซ้าย (แบบเดียวกับ showDesktop?display=)
D=$(swift -e 'import CoreGraphics
var ids = [CGDirectDisplayID](repeating: 0, count: 8); var n: UInt32 = 0
CGGetActiveDisplayList(8, &ids, &n)
let all = ids[..<Int(n)].map { CGDisplayBounds($0) }.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
print((all.firstIndex { $0.contains(CGPoint(x: '$X', y: '$Y')) } ?? 0) + 1)')
away=""   # ไม่ว่าง = สคริปต์เลื่อนจอไป Desktop 2 อยู่ ต้องพากลับตอนจบ
$B/holder 180 $X $Y & H=$!
trap 'kill $H 2>/dev/null; [[ -n "$away" ]] && open -g "puritatami://showDesktop?desktop=1&display=$D"' EXIT
sleep 2.5
check "เปิดบน Desktop 1 ที่กำลังเปิดอยู่" "-D1*  holder  $X,$Y"
# ไม่ได้อยู่ตรงที่ตั้งใจ (จอนั้นเปิดแอปเต็มจอหรือ Desktop อื่นอยู่ หน้าต่างจึงไปโผล่ที่อื่น) = ข้อถัดไปไม่มีความหมาย
# และจะไปสลับจอที่ผู้ใช้กำลังใช้ — เลิกตรงนี้ (เจอจริง 17 ธ.ค. 69)
[[ $fail == 0 ]] || { echo "เลิกทดสอบ: จอที่จะทดสอบต้องเปิด Desktop 1 อยู่"; exit 1; }

# ให้ Puri Tatami จำหน้าต่างนี้ตอนยังเห็นอยู่ก่อน: การพากลับอัตโนมัติพาเฉพาะบานที่ Accessibility เคยยืนยันว่าเป็นหน้าต่างปกติ
# (ของจริงถูกจำเองจากการจำทุก 30 วินาที / หลังปล่อยเมาส์ — หน้าต่างทดสอบเพิ่งเกิด จึงต้องสั่ง)
open -g "puritatami://snapshot"; sleep 1.5

open -g "puritatami://moveToDesktop?pid=$H&desktop=2"
check "สั่งพาไป Desktop 2: หน้าต่างไปถึง จอกลับมา Desktop 1 ตำแหน่งเท่าเดิม" "-D2  holder  $X,$Y" "D2*"
# ต้องนิ่งอยู่อย่างนั้น: ถ้าแอปที่เพิ่งถูกพายังเป็นแอปหน้าสุด macOS จะสลับ Desktop ตามไปเองในอีกราว 2 วินาที (เจอกับ Edge)
sleep 3; check "ผ่านไป 3 วินาที จอยังเปิด Desktop 1" "-D2  holder  $X,$Y" "D2*"

for round in 1 2; do
  open -g "puritatami://snapshot"; sleep 2.5
  kill -USR1 $H; sleep 1      # หน้าต่างย้ายตัวเองมา Desktop ที่เปิดอยู่ = เลียนแบบระบบย้ายมากองรวมตอนจอหาย
  check "รอบ $round: ถูกย้ายมากอง Desktop 1" "-D1*  holder"
  open -g "puritatami://restoreAll"
  check "รอบ $round: จัดคืนแล้วกลับ Desktop 2 เอง จอยังเปิด Desktop 1" "-D2  holder  $X,$Y" "D2*"
done

# รอบ 3 — กองอยู่บน Desktop ที่จอไม่ได้เปิด (ตื่นมาจอเปิด Desktop 2 แต่ระบบกองหน้าต่างไว้ที่ Desktop 1): ต้องเลื่อนไปหาเอง
open -g "puritatami://snapshot"; sleep 2.5
kill -USR1 $H; sleep 1
check "รอบ 3: ถูกย้ายมากอง Desktop 1" "-D1*  holder"
away=1; open -g "puritatami://showDesktop?desktop=2&display=$D"
check "รอบ 3: จอไปเปิด Desktop 2 หน้าต่างยังกองอยู่ Desktop 1" "-D1  holder" "D1*"
open -g "puritatami://restoreAll"
check "รอบ 3: จัดคืนแล้วเลื่อนไปหาเอง พากลับ Desktop 2 จอยังเปิด Desktop 2" "-D2*  holder  $X,$Y"
# ถือหน้าต่างไปทางซ้าย
open -g "puritatami://moveToDesktop?pid=$H&desktop=1"
check "ถือหน้าต่างไปทางซ้าย: ไปถึง Desktop 1 จอยังเปิด Desktop 2" "-D1  holder  $X,$Y" "D1*"
sleep 3; check "ผ่านไป 3 วินาที จอยังเปิด Desktop 2" "-D1  holder  $X,$Y" "D1*"
open -g "puritatami://showDesktop?desktop=1&display=$D"
check "เลื่อนจอกลับ Desktop 1" "-D1*  holder" && away=""

# พากลับ 3 รอบ ต้องเป็นรอบละ 1 บานพอดี — หน้าต่างทดสอบมีแผงลอยติดอยู่ ถ้าถูกนับด้วยจะเป็น "จาก 2"
sleep 1
brought=$(/usr/bin/log show --start "$T0" --predicate 'subsystem == "com.purivaro.puritidy" AND category == "keeper"' 2>/dev/null | grep -o "พากลับ Desktop เดิม [0-9]* จาก [0-9]* หน้าต่าง" | tr '\n' '|')
if [[ "$brought" == "พากลับ Desktop เดิม 1 จาก 1 หน้าต่าง|พากลับ Desktop เดิม 1 จาก 1 หน้าต่าง|พากลับ Desktop เดิม 1 จาก 1 หน้าต่าง|" ]]; then
  echo "ok    พากลับ 3 รอบ รอบละ 1 บานพอดี (ไม่นับแผงลอยของหน้าต่างทดสอบ)"
else echo "FAIL  จำนวนที่พากลับไม่ตรง · ได้ $brought"; fail=$((fail+1)); fi

flags=$(swift -e 'import CoreGraphics; print(CGEventSource.flagsState(.hidSystemState).rawValue & 0x1F0000)' 2>/dev/null)
if [[ "$flags" == 0 ]]; then echo "ok    ไม่มีธงปุ่มดัดแปลงค้างในระบบ"; else echo "FAIL  ธงปุ่มดัดแปลงค้าง ($flags) — สั่ง open -g puritatami://releaseKeys"; fail=$((fail+1)); fi
[[ $fail == 0 ]] && echo "ผ่านทั้งหมด" || echo "ไม่ผ่าน $fail ข้อ — ดูเหตุผลที่ log: category spaces"
exit $fail
