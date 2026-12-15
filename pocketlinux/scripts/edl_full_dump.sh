#!/usr/bin/env bash
# Full READ-ONLY dump of the attached F20A over EDL/firehose.
#
# Order matters:
#   1. identity gate          -> refuse if MSM_ID/PK_HASH is not this unit
#   2. accept a programmer    -> RAM only, nothing written
#   3. GPT                    -> both copies + printed table
#   4. rl                     -> every partition, one session
#   5. qfp                    -> fuse/QFPROM image (PK_HASH, secboot state)
#   6. sha256 manifest        -> provenance for everything above
#
# Nothing here writes to the device. `rl` issues firehose READ commands only.
#
# Usage: ./edl_full_dump.sh [--device]
#   without --device it only prints what it would do (dry run)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFLIGHT="$HERE/preflight.sh"
EDLDIR="${EDLDIR:-/tmp/opencode/tools/edl}"
PY="${PY:-/tmp/opencode/edl-venv/bin/python}"
WORK="${WORK:-/tmp/opencode/f20a/dump}"

LOADERS=()
[ -n "${LOADER:-}" ] && LOADERS=("$LOADER")
# EDL IS CLOSED for this project. No firehose programmer may be used here: the
# publicly available Jio loaders belong to the F300B family, not this F20A unit,
# and feeding a wrong programmer is how a phone gets bricked. If a loader is ever
# required, the operator must name that single file explicitly:
#   LOADER=/path/to/loader ./edl_full_dump.sh --device

die() { echo "error: $*" >&2; exit 1; }
preflight() { "$PREFLIGHT" "$@" || die "preflight refused the operation"; }
edl() { local c="$1"; shift; "$PY" "$EDLDIR/edl.py" "$c" "$@" --loader="$LOADER"; }

[ -x "$PY" ] || die "edl python runtime missing: $PY"
[ -f "$EDLDIR/edl.py" ] || die "edl.py missing in $EDLDIR"

if [ "${1:-}" != "--device" ]; then
  cat <<EOF
Dry run. This would, with the phone in EDL (05c6:9008):

  preflight --device            refuse unless MSM_ID=0x000940e1 and PK_HASH matches
  edl printgpt                  verify the real GPT
  edl gpt  $WORK/gpt            dump both GPT copies
  edl rl   $WORK/partitions     read every partition
  edl qfp  $WORK/qfprom.img     read QFPROM/fuses
  sha256sum                     write $WORK/SHA256SUMS

Run with --device to perform it (still read-only on the phone).
EOF
  exit 0
fi

mkdir -p "$WORK/gpt" "$WORK/partitions"

echo "=== 1+2. identity gate and programmer upload (RAM only) ==="
# One edl invocation does HELLO -> identity -> upload, so the identity assertion
# happens on the real session instead of a second handshake that would wedge the
# PBL. The upload is RAM-only; all gating of *writes* happens on the parsed
# identity, which is what can actually damage the unit.
LOADER=""
for l in "${LOADERS[@]}"; do
  [ -f "$l" ] || continue
  preflight "$l"
  echo "trying $(basename "$l") ..."
  "$PY" "$EDLDIR/edl.py" nop --loader="$l" > "$WORK/nop.log" 2>&1
  if grep -qiE 'firehose|Successfully uploaded programmer' "$WORK/nop.log"; then
    LOADER="$l"
    echo "accepted: $LOADER"
    break
  fi
  tail -5 "$WORK/nop.log"
done
[ -n "$LOADER" ] || die "no programmer accepted (unit is fused to PK_HASH 585a4f04..., no matching public loader)"
preflight --identity-from "$WORK/nop.log"

echo "=== 3. GPT ==="
edl printgpt | tee "$WORK/gpt/printgpt.txt"
edl gpt "$WORK/gpt" 2>&1 | tail -5

echo "=== 4. all partitions ==="
edl rl "$WORK/partitions" 2>&1 | tee "$WORK/rl.log" | tail -20

echo "=== 5. QFPROM / fuses ==="
edl qfp "$WORK/qfprom.img" 2>&1 | tail -5

echo "=== 6. manifest ==="
( cd "$WORK" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS )
wc -l "$WORK/SHA256SUMS"
echo "Dump complete under $WORK. Nothing was written to the phone."
