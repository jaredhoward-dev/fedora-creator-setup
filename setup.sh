#!/usr/bin/env bash
# setup.sh — run every step in order, then print any manual steps left.
#
#   ./setup.sh              # everything
#   ./setup.sh --only 20    # just the apps
#   ./setup.sh --list       # show the steps
#
# Every step is safe to re-run. Skip parts of step 20 with SKIP_FLATPAKS=1,
# SKIP_BLENDER=1, SKIP_WHISPER=1 or SKIP_KOKORO=1 (see README.md).

set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$ROOT/lib/common.sh"

STEPS=(
  "10:System base (RPM Fusion, full ffmpeg, GPU drivers, build tools)"
  "20:Creator apps (OBS, Kdenlive, GIMP, Audacity, Blender, whisper.cpp, Kokoro TTS)"
)

only=""
case "${1:-}" in
  "") ;;
  --only) only="${2:?--only needs a step number, e.g. --only 20}" ;;
  --list) for s in "${STEPS[@]}"; do printf '  %s  %s\n' "${s%%:*}" "${s#*:}"; done; exit 0 ;;
  -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) err "Unknown argument: $1 (try --help)"; exit 2 ;;
esac

require_fedora
reset_manual_steps

for s in "${STEPS[@]}"; do
  n="${s%%:*}"
  [ -z "$only" ] || [ "$only" = "$n" ] || continue
  script=$(ls "$ROOT/scripts/${n}-"*.sh)
  section "Step $n: ${s#*:}"
  bash "$script"
done

section "Done"
if [ -s "$MANUAL_STEPS_FILE" ]; then
  warn "Left for you to do by hand:"
  cat "$MANUAL_STEPS_FILE"
else
  ok "Nothing left to do by hand."
fi
