# Fortnite on hadron: the anti-cheat boot

Runbook. Started 2026-12-20. Nothing in here has been run yet unless marked DONE.

Goal: run Fortnite on NixOS and report the first Intel result to
[nixos-eac](https://github.com/jaxxen-dev/nixos-eac).

The source of truth for the module is its README. A copy is at
`/usr/src/eac/nixos-eac/README.md`.

## If something will not boot

Read this part first. Keep a copy on the phone.

- **Normal boot hangs after step 1.** Pick the previous generation in the boot menu.
- **Nothing boots after turning Secure Boot on.** Hold F2 at power-on. Open
  "Administer Secure Boot". Turn "Enforce Secure Boot" off. Everything boots again.
- **Keys are in a mess.** Same screen: "Restore Secure Boot to Factory Settings".
  Then leave Secure Boot off. Never pick "Erase all Secure Boot Settings".
- **Lanzaboote itself fails.** Secure Boot off, then pick an older generation in the menu.
  Lanzaboote re-installs the last 10 generations as its own signed files, so 100 and
  older are still there. The old-style entries are not: Lanzaboote deletes their files.
- **The menu itself does not appear.** Boot the NixOS installer USB, mount the disk,
  and put systemd-boot back. Keep that USB at hand for step 2.
- **Stuck in the game boot.** A plain reboot returns to normal NixOS. The game boot is one-shot.
- The disk passphrase is not touched by any step.
- Firmware menu wording is from other Framework models. Not yet checked on the 13 Pro.

## How it fits together

- **Lanzaboote** gives NixOS Secure Boot. It signs each generation with keys you own.
  The keys live in `/var/lib/sbctl`. The menu is still systemd-boot.
- **nixos-eac** builds a second boot of the same NixOS config. It swaps in CachyOS's
  signed kernel (7.3.9) and the settings the anti-cheat wants. Same root, same home.
- `eac-boot` reboots into that system once. It goes through CachyOS's signed
  systemd-boot. The firmware trusts it because the CachyOS certificate is added to `db`.
- **Limine** is not used yet. It is the route to a big boot menu font. nixos-eac
  insists on Lanzaboote today. Parked until step 3 works.

## State on 2026-12-20

- Boot loader: plain systemd-boot. Secure Boot off. TPM 2.0 present.
- IOMMU: on in firmware (DMAR table). All 21 groups are identity-mapped.
- Config: no kernel patches, no out-of-tree modules, no conflicting parameters.
- Boot partition: 953 MB free. The module needs about 115 MB.
- CachyOS kernel fetched and signature-checked. 246 of 251 loaded modules are in it.
  Missing: `i3c`, `regmap_i3c`, `cmdlinepart`, `ofpart`, `tiny_power_button`.
  Present: `xe`, `i915`, `intel_vpu`, `iwlwifi`, `iwlmld`, `btintel_pcie`,
  `snd_sof_pci_intel_ptl`, `cros_ec`, `btrfs`, `dm_crypt`, `nvme`.

## Step 0. Land the pending draft

The captive-portal draft goes first. Each step below is its own change.

## Step 1. IOMMU translation on the normal kernel

No Secure Boot involved. This answers the biggest Intel unknown early.

The change is in `eac.nix`, with the games login `khiladi`. It is staged with a commit draft.

1. Land it from suchi (Super+F12).
2. Reboot. Kernel parameters only apply on the next boot.
3. `sudo passwd khiladi`

Check after the reboot:

```bash
ops/iommu-check.sh      # want PASS. Lists any device still identity-mapped. Logs to ops/log/
```

Then use the machine for a day. Record each of these as pass or fail:

- [ ] Hyprland starts, external display works
- [ ] NPU: a jantar dial moves, a partch run completes
- [ ] Wifi and Bluetooth (K2, Q11)
- [ ] Suspend and resume, lid close
- [ ] Hibernate and resume
- [ ] Battery drain looks normal
- [ ] Any group still `identity`? Note which device.

Undo: remove the line and rebuild, or pick the previous generation.

## Step 2. Lanzaboote and Secure Boot

Step 1 passed on 2026-12-20. The change is in `eac.nix` and `flake.nix`, staged with
a commit draft. It builds.

What it sets:

- Lanzaboote in place of systemd-boot's installer. Same menu, same 10 generations,
  same large text mode.
- Keys made on this machine, in `/var/lib/sbctl` on the encrypted disk.
- When enrolled, the firmware also keeps Microsoft's keys and its own built-in ones.
  Framework firmware updates need the built-in ones.

### 2a. Land and reboot. No firmware visit yet

1. Land from suchi. The switch runs Lanzaboote for the first time.
   It makes the keys and signs every generation on the boot partition.
2. Check:

   ```bash
   sudo sbctl status       # Installed: yes. Setup Mode: Disabled. Secure Boot: Disabled
   sudo sbctl verify       # every file on the boot partition signed
   ls /boot/loader/keys/auto   # PK.auth KEK.auth db.auth, ready for enrolment
   ```

3. Reboot once as normal. Secure Boot is still off, so this only proves the new
   loader starts. The menu should look the same.

### 2b. The firmware visit

Before going in:

```bash
cd ~/src/misra && ops/hw-snapshot     # as before any firmware change
sudo cryptsetup luksDump /dev/nvme0n1p2 | grep -i -A3 tokens   # want: no systemd-tpm2 token
```

Then reboot and hold F2. In "Administer Secure Boot":

1. **Do not** pick "Erase all Secure Boot Settings". Lanzaboote's guide says it is
   buggy on Framework firmware.
2. Open "PK Options", then "Delete PK". Delete each entry inside and confirm.
3. Do the same under "KEK Options", then "DB Options".
4. Leave DBX alone.
5. The firmware is now in Setup Mode. F10 to save and exit.

### 2c. Enrolment

1. The next boot goes through systemd-boot. It sees Setup Mode and the `.auth`
   files, and enrols the keys on its own. The screen may show a short countdown.
2. Back in NixOS, check:

   ```bash
   sudo sbctl status       # Setup Mode: Disabled. Vendor keys: microsoft builtin-...
   ```

3. Reboot, F2 again. "Administer Secure Boot". Turn "Enforce Secure Boot" on. F10.
4. Back in NixOS:

   ```bash
   bootctl status | grep -i "secure boot"    # Secure Boot: enabled (user)
   sudo sbctl verify
   ls -l /sys/firmware/efi/efivars/dbx-*     # not tiny: about 20 KB today
   ```

If anything fails here, see "If something will not boot" at the top.

## Step 3. nixos-eac

Flake input:

```nix
nixos-eac.url = "github:jaxxen-dev/nixos-eac";
```

Module (add `nixos-eac.nixosModules.default`):

```nix
eac.enable = true;
```

Leave `eac.autoEnrollKeys` and `eac.default` off. Run the setup by hand so the output is seen.

```bash
sudo eac-setup      # asks, then adds the CachyOS certificate to db. Backs up keys to /var/lib/nixos-eac
sudo eac-status     # from the normal boot: firmware checks only
```

Install the Epic launcher and Fortnite from the normal boot. Step 4 has the launcher. Then:

```bash
sudo eac-boot       # copies kernel and initrd to the boot partition, reboots once
sudo eac-status     # in the game boot: full check
```

Start the game. The first launch asks for a password to install Epic's service.

In the game boot:

- Rebuild with `nixos-rebuild boot`, never `switch`. suchi's land ends with a switch.
  Committing there is fine. The switch is not.
- Since 2026-12-21 the config refuses it. `eac.nix` has a pre-switch check that fails
  `switch` and `test` on the game kernel and says why. `boot` still works.
- If a switch got through anyway, reboot and run `sudo eac-boot` again. The switch
  puts the regular system on the game kernel. It swaps nix-ld for the stub loader.
  The anti-cheat installer is a plain Linux binary and needs nix-ld.
- Hibernate does not work. The CachyOS kernel is built without it. Lid-close
  behaviour is untested.
- Treat it as gaming only. Epic's service runs as root. See the next section.

## Step 4. The launcher and the game

Epic ships its Linux launcher as a download, not as a Nix package. It is a preview.
Reports say Epic supports it on Ubuntu, Debian and Fedora only. The AppImage is the
one to take.

`epic-games` runs it. The package is `pkgs/epic-games.nix`. Steam is already in both
boots (`games.nix`), and the wrapper borrows Steam's runtime environment.

1. Log in as the games login, `khiladi`.
2. Download the AppImage from Epic's launcher page into `~/Downloads`.
   The page was reported as launcher.epicgames.com. Not yet checked from here.
3. Run `epic-games`. The first run unpacks the AppImage into `~/.cache/epic-games`.
4. Sign in and install Fortnite. This part works in either boot.
5. In the game boot, start the game. The first launch asks for the password.

What the wrapper adds, both found by `/usr/src/eac/fortnite-nixos-claudified`:

- Four libraries Steam's environment lacks: libgpg-error, libgcrypt, e2fsprogs, gmp.
  Without them the launcher stops on `libgpg-error.so.0`.
- The host `/tmp`. The stock `steam-run` has a private one. The anti-cheat installer
  unpacks in `/tmp` and starts through `systemd-run`, outside the sandbox. With a
  private `/tmp` it fails with "service installation failed with 203".

Checked on 2026-12-21: it builds, it picks the newest download, it refuses a broken
one, its `steam-run` sees the host `/tmp`, and the four libraries resolve.
Not yet run against the real launcher.

### Who updates what

- **This repo** updates the signed kernel and loader, through the nixos-eac pin.
  `nix flake update nixos-eac`, then rebuild. Upstream's bot proposes a new pin each
  day CachyOS publishes one. CachyOS removes old packages from its mirror, so an old
  pin stops building. That happened on 2026-12-21.
- **Epic's launcher** updates the game, Proton and the anti-cheat service. The game
  and Proton live in `~/.local/share/com.epicgames.eglv2`. The service lives in
  `/usr/local/bin` and `/usr/lib/systemd/system`. NixOS manages none of them.
- **The launcher itself** is whatever AppImage is newest in `~/Downloads`. A new
  download is unpacked on the next start. Whether it also updates itself in place is
  not known yet.

## Privacy in the game boot

- Epic's service is closed source and runs as root while a protected game runs.
- Root can read every file and the disk key. A separate home partition does not change that.
- A separate login user for games keeps the launcher and the game itself out of the main home.
- Only a separate install that never unlocks this disk gives real isolation.
- Do not unlock the keyring, password manager or SSH agent there.

## What to record for the Intel report

- Machine: Framework Laptop 13 Pro, Core Ultra X7 358H, Arc B390, BIOS 03.02.
- nixpkgs revision, nixos-eac revision, CachyOS kernel version.
- Full `eac-status` output, normal boot and game boot.
- IOMMU group types in the game boot.
- `journalctl -b -p warning` from the game boot.
- Does the game start? Does a full match complete? Which rendering mode?
- Step 1 checklist results.
- Module differences listed under "State".

### Recorded so far

First game boot, 2026-12-21 21:03. No game yet, so nothing here is about a match.

- nixpkgs 2786a2a (26.11.20261121). nixos-eac 2a4679a. Kernel 7.3.9-1-cachyos-eac.
  Loader systemd-boot 262.3-1-arch. Firmware INSYDE 0.770, BIOS 03.02 (2026-05-26).
- `eac-status`: 7 of 7 in the normal boot, 21 of 21 in the game boot.
- IOMMU: all 21 groups DMA-FQ. No DMAR faults in the kernel log.
- Lockdown is integrity. The kernel is not tainted.
- Up: `xe` graphics on the panel at 2880x1920, 120 Hz. Hyprland. The NPU
  (`/dev/accel/accel0`). Wifi. Bluetooth powered. SOF audio with a sink.
- Not loaded, as predicted: `i3c`, `regmap_i3c`, `cmdlinepart`, `ofpart`,
  `tiny_power_button`. `btrfs` is built in.
- The one-shot entry was removed after boot. BootOrder still starts with Lanzaboote's
  loader, so a plain reboot is the normal boot.
- `systemd-hibernate-resume.service` fails. The kernel has `CONFIG_HIBERNATION` off,
  so `/sys/power/resume_offset` does not exist, and the config still passes `resume=`.
  Expected, harmless.
- `nscd.service` failed with start-limit-hit. Wifi and the phone tether came up in
  the same second and it was started five times. Not seen in the three boots before.
  `sudo systemctl reset-failed nscd && sudo systemctl start nscd` clears it. That
  evening the stray switch restarted it.
- `intel_iommu=on iommu.passthrough=0` is on the command line twice. Step 1 sets it
  and so does the module. Harmless.
- Kernel warnings worth a line: `ucsi_acpi USBC000:00: GET_CABLE_PROPERTY failed (-5)`,
  three `Bluetooth: hci0: Controller device warning` lines, `igen6_edac` mapping
  multiple BARs. Not compared with the normal kernel yet.
- Not from the game boot: `cups.service` fails in a restart loop in the normal boot
  too. 644 failed starts in the boot before. Parked.

## Removing it all

From the nixos-eac README. Turn `eac.enable` off and rebuild first.

```bash
sudo rm /var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der
sudo sbctl enroll-keys --partial db --microsoft --ignore-immutable
efibootmgr | sed -nE 's/^Boot([0-9A-F]{4})[* ] NixOS EAC\t.*/\1/p' | xargs -r -n1 sudo efibootmgr --quiet --delete-bootnum --bootnum
sudo rm -rf /boot/EFI/cachyos-eac /boot/EFI/nixos-eac /boot/loader/entries/eac-nixos.conf
```

## Later round: the boot menu font

- Lanzaboote's menu is systemd-boot's text menu. It has no font setting.
- Limine has a font scale option and its own Secure Boot signing with sbctl keys.
- nixos-eac only needs the sbctl keys, but it asserts Lanzaboote.
- Plan: finish the Intel report, then try a patch that accepts Limine.

## Log

- 2026-12-20: plan written. CachyOS kernel 7.3.9-1 fetched and module coverage checked.
- 2026-12-20: `eac.nix` written (step 1 and the games login). Not imported, not staged.
  Copy of this runbook put in Google Drive for the phone.
- 2026-12-20 12:50: step 1 landed (9a4dc2c, generation 100). Waiting on a reboot,
  then `ops/iommu-check.sh` and the checklist.
- 2026-12-20 12:57: rebooted into generation 100. `ops/iommu-check.sh` PASS: all 21
  groups DMA-FQ. No DMAR faults in the kernel log. NPU (`/dev/accel/accel0`), wifi and
  the panel up. Rest of the checklist still to do.

- 2026-12-20 13:10: step 2 written and built (Lanzaboote v1.2.0). Firmware shows
  SetupMode 0, SecureBoot 0, factory PK, KEK, db and dbx, and the *Default copies.
  Correction: Framework firmware must not use "Erase all Secure Boot Settings".
- 2026-12-20 13:16: 2a passed. Booted generation 101 through Lanzaboote's stub.
  Boot loader and all 10 generations carry one signature, our "Database Key".
  `sbctl status`: Setup Mode disabled, Secure Boot disabled. Enrolment files ready.
  Ten orphaned old-style entries removed with ops/clean-stale-boot-entries.sh.
  `sbctl status` and `bootctl status` need no root. `sbctl verify` does.
- 2026-12-20 13:24: 2b passed. PK, KEK, db deleted one by one in the firmware (F2 alone
  works, no Fn). The next boot enrolled our keys on its own. PK is ours. KEK holds ours and
  Microsoft's 2011 and 2023. db holds ours, Microsoft's 2011 and 2023 CAs and Framework's
  LaptopDB. dbx unchanged (20768 bytes). Secure Boot still off.
- 2026-12-21: 2c passed. `bootctl status` says Secure Boot enabled (user). `sbctl status`
  says Setup Mode disabled, vendor keys microsoft, builtin-db and builtin-KEK.
- 2026-12-21: step 3 written. It did not build at nixos-eac main (e7d94c1). CachyOS had
  replaced systemd-boot-cachyos-signed 262.2_1-1 with 262.3_1-1. The mirror answers the
  old address with a web page, so Nix reports a hash mismatch. Pinned to upstream PR #2
  (2a4679a), which only changes that version and hash. Builds. Move the pin back to main
  when the PR merges.
- 2026-12-21 20:59: step 3 landed (b266c10, generation 102). `sudo eac-setup` run. The
  CachyOS EAC CA is in db. Keys saved in `/var/lib/nixos-eac/keys-20261221T205941`.
  Firmware entry Boot0005 "NixOS EAC" added, last in the boot order.
- 2026-12-21 21:01: `eac-status` in the normal boot: 7 of 7 OK.
- 2026-12-21 21:03: first game boot, through `sudo eac-boot`. `eac-status`: 21 of 21 OK.
  "This boot meets the requirements of Easy Anti-Cheat Linux v2." Both outputs are in
  `docs/fortnite-eac-report/`. What else was seen is under "Recorded so far".
- 2026-12-21 21:10: a `nixos-rebuild switch` ran in the game boot, through pkexec, the
  way suchi's land runs it. It put
  the regular system (generation 102) on the game kernel. `/lib64/ld-linux-x86-64.so.2`
  went from nix-ld to the stub loader. `eac-boot-check.service` was stopped. Nothing on
  disk was harmed. That boot is not a clean one to test the game in. Fix: reboot, then
  `sudo eac-boot` again.
- 2026-12-21: step 4 written. `epic-games` builds and passes its local checks. Not yet
  run against the real launcher. No game installed yet.
- 2026-12-21: pre-switch check `gameBoot` added to `eac.nix`. Tested with the built
  script: on the game kernel `switch` and `test` fail, `boot` and `dry-activate` pass.
  With the kernel name faked to 7.3.5 all of them pass.

## Open items

- Where the Epic launcher comes from on NixOS. Answered on 2026-12-21: step 4.
- Run `epic-games` against the real launcher. Check the sign-in link comes back to it.
- Move the nixos-eac pin back to main when upstream PR #2 merges.
- Does the launcher update itself in place, or only by a new download?
- `nscd` start-limit-hit in the first game boot. Watch whether it repeats.
- `resume=` in the game boot. Ask upstream whether the module should drop it.
- Offer upstream the pre-switch check. The README only warns about `switch`.
- suchi could offer `nixos-rebuild boot` in the game boot. That is in `~/dotfiles`.
- `tiny_power_button` is missing from the CachyOS kernel. Check the power menu in the game boot.
- `khiladi` gets a bare Hyprland session. Decide whether it needs the dotfiles.
