#!/usr/bin/env bash
# Remove boot menu entries whose kernel or initrd is gone from the boot partition.
#
# After the switch to Lanzaboote (2026-12-20), the old systemd-boot entries stayed in
# /boot/loader/entries, but Lanzaboote deleted the kernels they point to. They show as
# dead duplicates in the menu. Lanzaboote's own entries live in /boot/EFI/Linux and are
# never touched here. Only an entry with a missing file is removed.
#
#   ops/clean-stale-boot-entries.sh            list what would go, change nothing
#   sudo ops/clean-stale-boot-entries.sh --yes remove them, log to ops/log/
set -euo pipefail

esp=/boot
log="$(dirname "$(readlink -f "$0")")/log/clean-stale-boot-entries.log"
apply=0
[ "${1:-}" = "--yes" ] && apply=1

stale=()
for f in "$esp"/loader/entries/*.conf; do
  [ -e "$f" ] || continue
  missing=0
  while read -r key path; do
    case "$key" in
      linux | initrd) [ -e "$esp$path" ] || missing=1 ;;
    esac
  done <"$f"
  [ "$missing" -eq 1 ] && stale+=("$f")
done

if [ "${#stale[@]}" -eq 0 ]; then
  echo "No stale entries."
  exit 0
fi

for f in "${stale[@]}"; do
  echo "stale: $(basename "$f")  $(awk '$1=="version"{$1=""; print substr($0,2)}' "$f")"
done

if [ "$apply" -eq 0 ]; then
  echo "${#stale[@]} stale. Nothing changed. To remove: sudo $0 --yes"
  exit 0
fi

[ "$(id -u)" -eq 0 ] || { echo "run with sudo to remove" >&2; exit 1; }
mkdir -p "$(dirname "$log")"
{
  echo "== $(date '+%Y-%m-%d %H:%M') removed ${#stale[@]} stale entries"
  for f in "${stale[@]}"; do
    rm -f -- "$f"
    echo "removed $(basename "$f")"
  done
  echo
} | tee -a "$log"
bootctl list 2>/dev/null | grep -E "title:" || true
