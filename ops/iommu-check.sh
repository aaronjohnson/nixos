#!/usr/bin/env bash
# IOMMU check for the anti-cheat boot (docs/fortnite-eac.md, step 1).
#
# Easy Anti-Cheat wants every device translated by the IOMMU, so a device can only reach
# the memory the kernel maps for it. This reads the state and changes nothing. No root needed.
#
#   ops/iommu-check.sh          print the report, append it to ops/log/iommu-check.log
#   ops/iommu-check.sh -n       print only, no log
#
# Exit 0: every group is translated (DMA or DMA-FQ).
# Exit 1: something is identity-mapped, or the parameters are not on this boot.
set -u

log="$(dirname "$(readlink -f "$0")")/log/iommu-check.log"
[ "${1:-}" = "-n" ] && log=/dev/null
mkdir -p "$(dirname "$log")" 2>/dev/null

report() {
  local bad=0 cmdline groups
  cmdline=$(cat /proc/cmdline)

  echo "== IOMMU check, $(date '+%Y-%m-%d %H:%M'), kernel $(uname -r)"

  for want in intel_iommu=on iommu.passthrough=0; do
    case " $cmdline " in
      *" $want "*) echo "ok    boot parameter $want" ;;
      *) echo "FAIL  boot parameter $want is missing (rebooted since the rebuild?)"; bad=1 ;;
    esac
  done

  if ls /sys/firmware/acpi/tables/DMAR* >/dev/null 2>&1; then
    echo "ok    firmware has the IOMMU on (DMAR table)"
  else
    echo "FAIL  no DMAR table: the IOMMU is off in the firmware settings"; bad=1
  fi

  groups=$(ls /sys/kernel/iommu_groups 2>/dev/null | wc -l)
  if [ "$groups" -eq 0 ]; then
    echo "FAIL  no IOMMU groups at all"; bad=1
  else
    echo "      $groups groups, by type:"
    cat /sys/kernel/iommu_groups/*/type | sort | uniq -c | sed 's/^/        /'
    for g in /sys/kernel/iommu_groups/*; do
      type=$(cat "$g/type")
      case "$type" in
        DMA | DMA-FQ) ;;
        *)
          bad=1
          for d in "$g"/devices/*; do
            echo "FAIL  group $(basename "$g") is $type: $(lspci -s "$(basename "$d")" 2>/dev/null || basename "$d")"
          done
          ;;
      esac
    done
  fi

  if [ "$bad" -eq 0 ]; then
    echo "PASS  every device is translated"
  else
    echo "NOT PASSING"
  fi
  return "$bad"
}

out=$(report)
status=$?
echo "$out"
{ echo "$out"; echo; } >>"$log"
exit "$status"
