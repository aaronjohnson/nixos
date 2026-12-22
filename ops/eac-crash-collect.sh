#!/usr/bin/env bash
# Collect the evidence of a game crash in the game boot, for the Intel report.
#
# Run it after a crash and before a reboot. The xe driver keeps one GPU dump at a
# time and drops it on reboot. While one is held, a second crash records nothing.
# A dump from a replay (intel_hang_replay) holds the slot too: collect after those.
# So this saves the dump, checks the copy, then clears it for the next crash.
#
#   ops/eac-crash-collect.sh      asks for root only for the GPU dump: sudo in a
#                                 terminal, the polkit prompt without one
#
# It copies into ~/.local/share/eac-reports/DATE/ and never into this repo:
#   versions.txt             kernel, NixOS, Mesa, command line, xe firmware lines
#   kernel-xe-HHMM.log       this boot's kernel lines from xe and the game
#   xe-devcoredump-HHMM.txt  the driver's GPU dump, when one is held
#   coredumps-HHMM.txt       this boot's process core dumps (the list, not the cores)
#   Crashes/, Logs/          Fortnite's own crash folders and logs from this boot
#   CrashReportClient/       Unreal's crash reporter logs: was it uploaded to Epic?
#
# Safe to run again: files already copied are left alone.
#
# PRIVATE: Fortnite's logs and the core dump list hold the Epic account id and
# sign-in tokens. Do not attach them to a public report unedited.
set -euo pipefail

here="$(dirname "$(readlink -f "$0")")"
log="$here/log/eac-crash-collect.log"
out="$HOME/.local/share/eac-reports/$(date +%F)"
now="$(date +%H%M)"
saved="$HOME/.local/share/com.epicgames.eglv2/compat/compatdata/Fortnite/pfx/drive_c/users/steamuser/AppData/Local/FortniteGame/Saved"
dump=/sys/class/drm/card0/device/devcoredump/data
boot="$(uptime -s)"

mkdir -p "$out"
got=()

{
  echo "collected: $(date -Is)"
  echo "booted:    $boot"
  echo "kernel:    $(uname -r)"
  echo "nixos:     $(nixos-version 2>/dev/null || echo unknown)"
  echo "mesa:      $(readlink -f /run/opengl-driver 2>/dev/null || echo unknown)"
  echo "cmdline:   $(cat /proc/cmdline)"
  echo
  journalctl -k -b --no-pager | grep -E 'xe 0000:00:02.0.*(GuC|HuC|DMC|firmware|Using)' || true
} >"$out/versions.txt"
got+=(versions)

# Kernel lines from the graphics driver and the game's threads, this boot.
if journalctl -k -b --no-pager | grep -E 'xe 0000:00:02.0|GameThread|segfault|Out of memory' >"$out/kernel-xe-$now.log"; then
  got+=("kernel:$(wc -l <"$out/kernel-xe-$now.log") lines")
else
  rm -f "$out/kernel-xe-$now.log"
fi

# The driver's GPU dump. Root only. Cleared after a good copy so the next crash records.
if [ -e "$dump" ]; then
  f="$out/xe-devcoredump-$now.txt"
  # One root step: copy, check the copy has content, hand it to the user, then clear.
  # sudo in a terminal. Without one (Claude Code's "!" prefix), the polkit prompt.
  priv=sudo
  [ -t 0 ] || priv=pkexec
  # shellcheck disable=SC2016
  if $priv sh -c 'cat "$1" >"$2" && [ -s "$2" ] && chown "$3" "$2" && echo 1 >"$1"' \
    sh "$dump" "$f" "$(id -u):$(id -g)" && [ -s "$f" ]; then
    # Say whose dump it is. The slot keeps the first dump until it is cleared, so
    # this can be an older one, not the crash just seen.
    who="$(grep -a -m1 '^Process:' "$f" | cut -d' ' -f2- | tr ' ' '_')"
    got+=("gpu-dump:$(du -h "$f" | cut -f1):${who:-unknown}")
  else
    $priv rm -f "$f" 2>/dev/null || rm -f "$f" 2>/dev/null || true
    echo "GPU dump present but not copied ($priv refused or empty). Left in place." >&2
  fi
fi

# Process core dumps: the list only. The cores stay in /var/lib/systemd/coredump.
if coredumpctl list --since "$boot" --no-pager >"$out/coredumps-$now.txt" 2>/dev/null; then
  got+=("coredumps:$(($(wc -l <"$out/coredumps-$now.txt") - 1))")
else
  rm -f "$out/coredumps-$now.txt"
fi

# Fortnite's crash folders and logs written since boot. -n keeps what is already there.
if [ -d "$saved" ]; then
  n=0
  while IFS= read -r -d '' p; do
    rel="${p#"$saved"/}"
    mkdir -p "$out/$(dirname "$rel")"
    cp -rn "$p" "$out/$(dirname "$rel")/"
    n=$((n + 1))
  done < <(find "$saved/Crashes" "$saved/Logs" -mindepth 1 -maxdepth 1 -newermt "$boot" -print0 2>/dev/null)
  got+=("fortnite:$n")
fi

# Unreal's crash reporter logs: they say whether the crash was uploaded to Epic.
crc="$(dirname "$(dirname "$saved")")/CrashReportClient/Saved/Logs"
if [ -d "$crc" ]; then
  mkdir -p "$out/CrashReportClient"
  find "$crc" -maxdepth 1 -name '*.log' -newermt "$boot" -exec cp -n {} "$out/CrashReportClient/" \;
  got+=("epic-upload:$(grep -l 'All uploads done' "$out"/CrashReportClient/*.log 2>/dev/null | wc -l)")
fi

line="$(date -Is) $(uname -r) -> $out: ${got[*]}"
echo "$line" >>"$log"
echo "$line"
echo "Private: the Fortnite logs hold account tokens. Edit before sharing."
