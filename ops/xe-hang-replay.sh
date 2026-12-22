#!/usr/bin/env bash
# Replay a captured xe GPU hang with Mesa's intel_hang_replay and say whether the
# GPU hung again, and whether it stopped where the game stopped.
#
# This hangs the render engine on purpose. The kernel resets it within a second.
# Close the game first. Needs as much free memory as the hang dump is big (16 GB).
#
#   ops/xe-hang-replay.sh                 the 2026-12-22 lodge reproducer, three runs
#   ops/xe-hang-replay.sh DUMP.txt [N]    another devcoredump text file, N runs
#   XE_TOOLS=DIR ops/xe-hang-replay.sh    use the tools in DIR (say, built from Mesa main)
#
# It needs the tools from ops/mesa-intel-tools.sh. It converts DUMP.txt to
# DUMP.hang.dmp when that is missing. After the runs it saves the replay's own GPU
# dump beside the original (root: sudo in a terminal, the polkit prompt without
# one) and clears the slot, so the next game crash can record.
#
# Results go to ops/log/xe-hang-replay.log, one line per call.
set -euo pipefail

here="$(dirname "$(readlink -f "$0")")"
log="$here/log/xe-hang-replay.log"
tools="${XE_TOOLS:-$HOME/.local/share/eac-reports/mesa-intel-tools/bin}"
src="${1:-$HOME/.local/share/eac-reports/2026-12-22/xe-devcoredump-0914.txt}"
runs="${2:-3}"
slot=/sys/class/drm/card0/device/devcoredump/data
# Tools from another Mesa version get their own hang dump: the format may differ.
dmp="${src%.txt}${XE_TOOLS:+.alt}.hang.dmp"
out="${src%.txt}-replay-$(uname -r)-$(date +%m%d-%H%M).txt"

[ -x "$tools/intel_hang_replay" ] || { echo "no tools: run ops/mesa-intel-tools.sh" >&2; exit 1; }
[ -r "$src" ] || { echo "no dump: $src" >&2; exit 1; }
if [ -e "$slot" ]; then
  echo "A GPU dump is already held. Collect it first: ops/eac-crash-collect.sh" >&2
  exit 1
fi
[ -s "$dmp" ] || "$tools/intel_error2hangdump" -o "$dmp" "$src" >/dev/null 2>&1

reg() { grep -a -m1 "$1" "$2" | awk '{print $2}'; }

start="$(date '+%F %T')"
for i in $(seq 1 "$runs"); do
  timeout 240 "$tools/intel_hang_replay" -d "$dmp" >/dev/null 2>&1 || echo "run $i: tool exit $?"
  sleep 1
done
resets="$(journalctl -k -b --since "$start" --no-pager | grep -c 'Engine reset' || true)"
echo "kernel $(uname -r): $resets engine resets in $runs runs"

same=n/a
if [ -e "$slot" ]; then
  priv=sudo
  [ -t 0 ] || priv=pkexec
  # shellcheck disable=SC2016
  $priv sh -c 'cat "$1" >"$2" && [ -s "$2" ] && chown "$3" "$2" && echo 1 >"$1"' \
    sh "$slot" "$out" "$(id -u):$(id -g)"
  for r in ACTHD: IPEHR: RING_INSTDONE: 'SC_INSTDONE\[0\]:' 'ROW_INSTDONE\[0\]:'; do
    printf '  %-18s game %s  replay %s\n' "${r//\\/}" "$(reg "$r" "$src")" "$(reg "$r" "$out")"
  done
  if [ "$(reg ACTHD: "$src")" = "$(reg ACTHD: "$out")" ]; then same=yes; else same=no; fi
  echo "stopped at the same address as the game: $same"
fi

line="$(date -Is) $(uname -r) $(basename "$src")${XE_TOOLS:+ tools=$XE_TOOLS}: resets $resets/$runs, same-stop $same"
echo "$line" >>"$log"
