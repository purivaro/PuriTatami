#!/bin/zsh
# ทดสอบการจัดหน้าต่างกับ PuriTidy ที่เปิดอยู่จริง (จะมีหน้าต่าง "PuriTidy Test" ขึ้นมาราว 20–30 วินาที)
set -euo pipefail
cd "$(dirname "$0")/.."
pgrep -x PuriTidy >/dev/null || { echo "PuriTidy ยังไม่ได้เปิด"; exit 2; }
mkdir -p .build/e2e
swiftc -O scripts/e2e/main.swift -o .build/e2e/PuriTidyE2E
exec .build/e2e/PuriTidyE2E
