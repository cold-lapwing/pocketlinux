#!/bin/bash
set -euo pipefail

echo "=== PocketLinux Environment Check ==="
echo "Date: $(date)"
echo "Host: $(uname -a)"
echo "PWD: $(pwd)"
echo ""

echo "=== Core Tools ==="
for t in git python3 python2 file strings xxd hexdump objdump readelf binwalk unpack_bootimg mkbootimg fdisk sgdisk parted; do
  if command -v "$t" >/dev/null 2>&1; then
    echo "✓ $t: $(command -v $t)"
  else
    echo "✗ $t: MISSING"
  fi
done
echo ""

echo "=== Tool Versions ==="
git --version 2>&1
python3 --version 2>&1
file --version 2>&1 | head -1
echo "---"
echo "Disk space:"
df -h . 2>&1 | tail -1
echo "Memory:"
free -h 2>&1 | tail -2
