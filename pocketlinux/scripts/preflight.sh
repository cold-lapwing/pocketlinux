#!/usr/bin/env bash
# Hard gate in front of every device operation.
#
# Two independent checks:
#   1. Artifact guard: refuse *any* path that refers to the F300B reference
#      package. The F300B bundle is a factory/test-signed package; its images
#      and programmers do not match this F20A unit's fuses. Using any of it on
#      the phone can brick the unit.
#   2. Target guard (with --device): read the attached unit's Sahara identity
#      and refuse unless MSM_ID and PK_HASH match the allowlist below.
#
# Both checks are read-only. This script never writes to the device.
#
# Usage:
#   preflight.sh <path> [<path> ...]   # artifact guard only
#   preflight.sh --device              # target guard (device must be in EDL)
#   preflight.sh --device <path> ...   # both
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Identity of the unit under work. Observed 2026-12-13 in EDL/Sahara.
EXPECTED_MSM_ID="${EXPECTED_MSM_ID:-0x000940e1}"
EXPECTED_PKHASH="${EXPECTED_PKHASH:-585a4f04deef19030f8198f3d46f432493ae3bb60f18b095e3780f5e82d7223a}"

PY="${PY:-/tmp/opencode/edl-venv/bin/python}"

die() { echo "preflight: REFUSING: $*" >&2; exit 1; }

check_paths() {
  local p lc
  for p in "$@"; do
    [ -n "$p" ] || continue
    lc="$(printf '%s' "$p" | tr '[:upper:]' '[:lower:]')"
    case "$lc" in
      *f300b*|*lyf-f300b*|*lyf_f300b*|*repairmymobile*)
        die "path refers to the prohibited F300B package: $p" ;;
    esac
  done
}

check_device() {
  local out msm pkhash
  command -v lsusb >/dev/null || die "lsusb not found"
  lsusb | grep -q '05c6:9008' || die "no EDL device (05c6:9008) attached"
  [ -x "$PY" ] || die "python runtime missing: $PY"
  [ -f "$HERE/sahara_identify.py" ] || die "sahara_identify.py missing next to preflight.sh"

  out="$("$PY" "$HERE/sahara_identify.py" 2>&1)"
  printf '%s\n' "$out" >&2
  msm="$(printf '%s' "$out" | sed -n 's/.*MSM_ID *= *\(0x[0-9a-fA-F]*\).*/\1/p' | head -1)"
  pkhash="$(printf '%s' "$out" | sed -n 's/.*PK_HASH *= *\([0-9a-fA-F]*\).*/\1/p' | head -1)"

  [ -n "$msm" ] || die "could not read MSM_ID from Sahara (device wedged? replug in EDL)"
  [ -n "$pkhash" ] || die "could not read PK_HASH from Sahara"
  [ "$msm" = "$EXPECTED_MSM_ID" ] || die "MSM_ID $msm != expected $EXPECTED_MSM_ID"
  [ "$pkhash" = "$EXPECTED_PKHASH" ] || die "PK_HASH $pkhash != expected $EXPECTED_PKHASH"
  echo "preflight: target OK (MSM_ID=$msm PK_HASH=$pkhash)" >&2
}

want_device=0
args=()
identity_from=""
while [ $# -gt 0 ]; do
  case "$1" in
    --device) want_device=1 ;;
    --identity-from) shift; identity_from="${1:-}" ;;
    *) args+=("$1") ;;
  esac
  shift
done

assert_identity() {
  # Accepts pre-parsed MSM_ID / PK_HASH values and refuses a mismatch.
  local msm="$1" pkhash="$2" where="$3"
  [ -n "$msm" ] || die "no MSM_ID found in $where"
  [ -n "$pkhash" ] || die "no PK_HASH found in $where"
  [ "$msm" = "$EXPECTED_MSM_ID" ] || die "MSM_ID $msm != expected $EXPECTED_MSM_ID ($where)"
  [ "$pkhash" = "$EXPECTED_PKHASH" ] || die "PK_HASH $pkhash != expected $EXPECTED_PKHASH ($where)"
  echo "preflight: target OK (MSM_ID=$msm PK_HASH=$pkhash)" >&2
}

if [ -n "$identity_from" ]; then
  [ -f "$identity_from" ] || die "identity log not found: $identity_from"
  msm="$(sed -n 's/.*MSM_ID[:=] *\(0x[0-9a-fA-F]*\).*/\1/p' "$identity_from" | head -1)"
  pkhash="$(sed -n 's/.*PK_HASH[:=] *\(0x\)\?\([0-9a-fA-F]\{16,\}\).*/\2/p' "$identity_from" | head -1)"
  assert_identity "$msm" "$pkhash" "$identity_from"
fi

[ ${#args[@]} -gt 0 ] && check_paths "${args[@]}"
[ "$want_device" -eq 1 ] && check_device
exit 0

