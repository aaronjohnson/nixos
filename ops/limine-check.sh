#!/usr/bin/env bash
# Check the Limine boot loader before trusting a reboot to it (docs/fortnite-eac.md,
# "Step 5. Limine"). Run it after the rebuild that installs Limine and before rebooting.
#
# It reads and changes nothing. It needs root to check the signature against the keys.
#
#   ops/limine-check.sh      print the report, append it to ops/log/limine-check.log
#
# It asks for root by itself: sudo in a terminal, the polkit prompt without one (as under
# Claude Code's "!" prefix, which has no terminal for sudo to ask in).
#
# Exit 0: Limine is on the boot partition, signed with our key, first in the firmware's
#         order, and the old loader is still there to fall back on.
# Exit 1: something is missing. Do not reboot until it is understood.
set -u

if [ "$(id -u)" -ne 0 ]; then
  if [ -t 0 ]; then exec sudo "$0" "$@"; fi
  exec pkexec env PATH="$PATH" "$(readlink -f "$0")" "$@"
fi

log="$(dirname "$(readlink -f "$0")")/log/limine-check.log"
esp=/boot
bad=0
ok()   { echo "ok    $*"; }
fail() { echo "FAIL  $*"; bad=1; }
note() { echo "note  $*"; }

report() {
  echo "== Limine check, $(date '+%Y-%m-%d %H:%M'), kernel $(uname -r)"
  [ "$(id -u)" -eq 0 ] || { fail "run with sudo: the keys are readable by root only"; return; }

  # The loader and its config. FAT does not care about case.
  loader=$(find "$esp" -maxdepth 3 -ipath "$esp/efi/limine/bootx64.efi" | head -n1)
  conf=$(find "$esp" -maxdepth 2 -ipath "$esp/limine/limine.conf" | head -n1)
  if [ -n "$loader" ]; then ok "loader present: $loader"; else fail "no Limine loader under $esp/efi/limine"; fi
  if [ -n "$conf" ]; then ok "config present: $conf"; else fail "no $esp/limine/limine.conf"; fi

  # Signed with the key the firmware already trusts. sbctl checks against its own db key.
  if [ -n "$loader" ]; then
    verdict=$(sbctl verify "$loader" 2>&1 | tail -n1)
    case "$verdict" in
      *"is signed"*) ok "loader is signed with our db key" ;;
      *) fail "loader is NOT signed with our db key: the firmware will refuse it ($verdict)" ;;
    esac
  else
    fail "cannot check the signature: no loader"
  fi

  # Every kernel and initrd the config names is on the boot partition.
  if [ -n "$conf" ]; then
    missing=0 total=0
    while read -r path; do
      total=$((total + 1))
      [ -e "$esp$path" ] || { missing=$((missing + 1)); echo "      missing: $path"; }
    done < <(grep -oE 'boot\(\):[^ #]+' "$conf" | sed -E 's/^boot\(\)://' | sort -u)
    if [ "$missing" -eq 0 ]; then ok "all $total files named in the config exist"
    else fail "$missing of $total files named in the config are missing"; fi
    if grep -q 'term_font_scale' "$conf"; then ok "font scale: $(grep -m1 'term_font_scale' "$conf" | tr -s ' ')"
    else note "no font scale in the config"; fi
  fi

  # Firmware entries: Limine first, the old loader still listed, the game entry untouched.
  boot=$(efibootmgr)
  order=$(sed -n 's/^BootOrder: //p' <<<"$boot")
  lim=$(sed -nE 's/^Boot([0-9A-F]{4})\*? Limine.*/\1/p' <<<"$boot" | head -n1)
  old=$(sed -nE 's/^Boot([0-9A-F]{4})\*? Linux Boot Manager.*/\1/p' <<<"$boot" | head -n1)
  eac=$(sed -nE 's/^Boot([0-9A-F]{4})\*? NixOS EAC.*/\1/p' <<<"$boot" | head -n1)
  echo "      BootOrder: $order"
  if [ -n "$lim" ]; then ok "firmware entry Boot$lim Limine"; else fail "no Limine firmware entry"; fi
  if [ -n "$lim" ] && [ "${order%%,*}" = "$lim" ]; then ok "Limine is first in the boot order"
  else fail "Limine is not first in the boot order"; fi
  if [ -n "$old" ] && [ -e "$esp/EFI/systemd/systemd-bootx64.efi" ]; then
    ok "fallback: Boot$old Linux Boot Manager and its loader are still there (F12 at power-on)"
  else
    note "no Lanzaboote fallback: its firmware entry or loader is gone"
  fi
  if [ -n "$eac" ]; then ok "game entry Boot$eac NixOS EAC still listed"; else note "no NixOS EAC firmware entry"; fi

  secure=$(od -An -t u1 -j4 -N1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | tr -d ' ')
  if [ "$secure" = 1 ]; then ok "Secure Boot is on"; else note "Secure Boot is off"; fi
  echo "      free on $esp: $(df -h --output=avail "$esp" | tail -n1 | tr -d ' ')"

  if [ "$bad" -eq 0 ]; then echo "PASS: safe to reboot into Limine"; else echo "FAIL: do not reboot yet"; fi
}

mkdir -p "$(dirname "$log")" 2>/dev/null
report | tee -a "$log"
exit "$bad"
