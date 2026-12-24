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
- **Limine fails (step 5).** Hold F12 at power-on for the firmware's boot menu. Pick
  "Linux Boot Manager". That is Lanzaboote's loader, with the generations it signed up to
  2026-12-22. Boot one, set `boot.lanzaboote.enable = true` and
  `boot.loader.limine.enable = false` in `eac.nix`, and rebuild.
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

### First matches

Game boot of 2026-12-21 22:15. Fortnite Release-44.10 through GE-Proton11-14.

- The game starts. Easy Anti-Cheat lets it into matches. One full match completed.
- Rendering: D3D12 through vkd3d-proton, feature level SM6. Mesa 26.3.1, `xe` driver.
  GuC firmware 70.72.1. Windowed fullscreen at 1440x960, 60 fps cap, Nanite off.
- The Winterfest lodge crashes the GPU, two times out of two. The kernel logs
  `Engine reset: engine_class=rcs` and timed-out jobs from `GameThread`. The game
  reports `GPU Crashed or D3D Device Removed` (0x887A0005). Video memory in use was 1.4 GB.
- The lobby and both matches drew without a crash. So this is a graphics bug on one
  screen, not an anti-cheat result. It belongs with Mesa or `xe`, not with nixos-eac.
- The `xe` dump of the first lodge crash is saved (101 MB). The driver holds one dump
  at a time, so the second crash left none.
- One segfault on the first start, before the lobby. Detail is in the Log. Not repeated
  in three later starts.
- `eac-status` in this boot, run at 22:59 after the matches: 21 of 21 OK. The output
  is byte for byte the one from the first game boot, already in the report folder.
- `journalctl -b -p warning`, read at 23:05: 304 lines. 157 are D-Bus duplicate-name
  notices and 11 are CUPS policy notices, the usual boot noise.
- Nothing at warning level from anti-cheat, the IOMMU or `xe`. No taint. The `xe` engine
  resets are logged below warning level, so this view does not show them.
- `nscd.service` failed again with start-limit-hit, at 22:15:40. It is still failed after
  the matches. So it repeats in the game boot, and the game does not need it.
- `systemd-hibernate-resume.service` failed again, as expected.
- The rest matches the first game boot: `ucsi_acpi`, the three Bluetooth controller
  warnings, `igen6_edac`. Still not compared with the normal kernel.

## Removing it all

From the nixos-eac README. Turn `eac.enable` off and rebuild first.

```bash
sudo rm /var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der
sudo sbctl enroll-keys --partial db --microsoft --ignore-immutable
efibootmgr | sed -nE 's/^Boot([0-9A-F]{4})[* ] NixOS EAC\t.*/\1/p' | xargs -r -n1 sudo efibootmgr --quiet --delete-bootnum --bootnum
sudo rm -rf /boot/EFI/cachyos-eac /boot/EFI/nixos-eac /boot/loader/entries/eac-nixos.conf
```

## Step 5. Limine: a boot menu that can be read

Was "Later round: the boot menu font". Written 2026-12-22. Not run yet.

- Lanzaboote's menu is systemd-boot's text menu. It has no font setting.
- Limine has a font scale option and its own Secure Boot signing with sbctl keys.
- nixos-eac only needs the sbctl keys, but it asserts Lanzaboote.
- The Intel report is filed (issue #3). So this round carries a local patch and proves it here.

### What changes

- `eac.nix`: Lanzaboote off, Limine on with Secure Boot, font scale 4x4.
- `patches/nixos-eac-limine.patch`: nixos-eac accepts Limine. `flake.nix` applies it.
- The keys do not change. Limine signs itself with the keys already in the firmware.
  No firmware visit.
- Limine installs to `/boot/efi/limine/` and `/boot/limine/`. It adds a firmware entry
  "Limine" and puts it first. Lanzaboote's files and its "Linux Boot Manager" entry stay.

### What the patch does

Read from the module's source on 2026-12-22. `eac-boot` does not care which loader runs
the normal boot. It uses its own firmware entry and CachyOS's signed systemd-boot.

- The build check accepts Limine with Secure Boot, key generation and enrolment on.
- Lanzaboote wrote `/boot/loader/loader.conf`, and CachyOS's systemd-boot reads it. Limine
  writes none. Without it the game entry's command line could be edited at boot. So
  `eac-boot` now writes one: `timeout 0`, `editor no`.
- `eac.default = true` is refused with Limine. It swaps the loader on the boot partition.
- `bootctl set-oneshot` only writes a firmware variable. systemd's source does not ask
  which loader is running. Read, not yet tested.
- upstream's policy check passes with the patch, with three new Limine cases.
  Its VM tests were not run. They only cover Lanzaboote.

### The steps

1. Land the draft in suchi and take the switch. That installs Limine.
2. `ops/limine-check.sh`. It asks for root, reads, and changes nothing. Go on only at PASS.
3. Reboot. The menu should be Limine's, in a large font. Boot the newest generation.
4. `sudo eac-boot`. In the game boot: `sudo eac-status`. Then start Fortnite to the lobby.
5. Reboot back. Record each result in the Log.

### Afterwards, once proven

- Remove Lanzaboote's files from `/boot` and its firmware entry. Drop the flake input.
- Offer the patch upstream, with this machine's result.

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
- 2026-12-21 21:29: `epic-games` started the real launcher (0.139.0). Sign-in worked.
  Fortnite installed (Release-44.10, GE-Proton11-14).
- 2026-12-21 22:15: game boot for the first matches. Kernel 7.3.9-1-cachyos-eac.
- 2026-12-21 22:18:36: Fortnite died with SIGSEGV on its first start, 22 seconds after
  its log opened and before the lobby had loaded. The game log stops with no error and
  there is no Unreal crash folder. The Epic launcher recorded exit code 0.
  The core (PID 5228, 1.1 GB packed, in `coredumpctl`) shows thread 5232, named
  `wine64`, on a native stack. It died inside Wine's own `segv_handler`, in
  `save_context`, reading offset 0x2f0 from a null pointer. So a first fault reached
  Wine's handler on a thread with no Wine thread block, and the handler itself crashed.
  What raised the first fault is not known: its address is in anonymous memory.
  Runtime GE-Proton11-14. Not repeated in three later starts.
- 2026-12-21 22:24: GPU crash on entering the Winterfest lodge. See "First matches".
- 2026-12-21 22:30 to 22:38: first match. Eliminated at 22:35, then spectating. At
  22:38:52 the game shut down cleanly and FortniteLauncher started again six seconds
  later, by itself as far as the logs show. Why is not logged. No anti-cheat violation.
- 2026-12-21 22:40 to 22:52: a full match, back to the lobby. Anti-cheat raised nothing.
- 2026-12-21 22:53: the lodge again. The same GPU crash, four seconds after entering.
- 2026-12-21: `ops/eac-crash-collect.sh` written. Evidence is in
  `~/.local/share/eac-reports/2026-12-21/`, outside this repo. The game's logs hold
  account tokens. Report text drafted in `docs/fortnite-eac-report/report-draft.md`.
- 2026-12-21 23:20: the Intel result filed upstream as jaxxen-dev/nixos-eac issue #3.
  The text is in `docs/fortnite-eac-report/report-draft.md`.

- 2026-12-22: step 5 written. nixos-eac patched locally to accept Limine. `eac.nix` moved
  from Lanzaboote to Limine with font scale 4x4. The system and the game system both build.
  `eac-boot` in the built system writes `loader.conf` with `editor no`. Nothing installed
  yet: the running loader is still Lanzaboote's. `ops/limine-check.sh` written, not yet run
  against a real install.
- 2026-12-22 01:25: step 5 landed (17b677d, generation 105). Limine installed. Firmware
  entry Boot0006 "Limine", first in the boot order. Boot0004 "Linux Boot Manager" second.
- 2026-12-22 01:26: `ops/limine-check.sh` PASS. Loader signed with our db key, all files
  named in the config present, font scale 4x4, Secure Boot on, 881 MB free on /boot.
  Not rebooted yet.
- 2026-12-22 01:30: rebooted into generation 105, then `sudo eac-boot`. Game boot at
  01:31:50 through firmware entry Boot0005. Which loader ran the 01:30 boot was not
  read from the logs. `ops/limine-check.sh` and `eac-status` in this boot still to record.
- 2026-12-22 01:34:58: GPU crash in a solo match, in the warm-up phase on the staging
  island, while sliding, before the battle bus. 40 seconds after warm-up began and
  under two minutes after the game log opened. The same signature as the lodge:
  `Engine reset: engine_class=rcs`, 33 timed-out jobs from `GameThread`, then
  `DXGI_ERROR_DEVICE_REMOVED` and `GPU Crashed or D3D Device Removed`. Video memory in
  use was 1.3 GB. So the crash is not only the lodge. It is the first one inside a match.
  Collected with `ops/eac-crash-collect.sh` at 01:36 into
  `~/.local/share/eac-reports/2026-12-22/`: the `xe` dump (105 MB), the kernel lines,
  the Unreal crash folder with its minidump, and the game log. The dump slot is clear
  for the next crash.
- 2026-12-22: Epic gets these crashes by itself. Unreal's crash reporter sent all three
  GPU crashes (both lodge ones and this one) with no prompt. Each upload was answered
  204 and logged "All uploads done". It sends the game log, the crash context and the
  minidump. It does not send the `xe` dump or the kernel lines, so the driver side
  still needs its own report. Its logs are in the prefix under
  `AppData/Local/CrashReportClient/Saved/Logs`. A copy is with the evidence.
- 2026-12-22: Mesa report drafted in `docs/fortnite-eac-report/mesa-xe-draft.md`. Not
  filed. Finding: all three hangs were in Unreal's `ShadowDepths` atlas pass. Both
  `xe` dumps hold the hung batch's memory, so they can be decoded and maybe replayed
  with Mesa's Intel tools (`-Dtools=intel`, not in the installed Mesa). Packed copies
  of the dumps (`.zst`, 16 and 17 MB) are beside the originals.
- 2026-12-22 01:52: `ops/mesa-intel-tools.sh` built Mesa 26.3.1 with `-Dtools=intel`.
  Linked at `~/.local/share/eac-reports/mesa-intel-tools`, not installed. Both dumps
  decode. In both the GPU stopped at a stall that waits for the draw before it, in
  the shadow depth pass. The match dump stops just before the marker for Unreal's
  `CustomDepth` pass, which matches the game's own breadcrumbs. Decoded text
  (`.decoded.txt`) and replayable hang dumps (`.hang.dmp`) are beside the originals.
  Not replayed. The draft has the detail.
- 2026-12-22: shadows set to off for the next test. `sg.ShadowQuality` 1 to 0 in the
  game's `GameUserSettings.ini`, with the game closed. Backup beside it as
  `GameUserSettings.ini.shadow1.bak`. Lodge not yet entered with it.
- 2026-12-22 08:31: replayed both hang dumps with `intel_hang_replay`, three times
  each, in the game boot. Each run finished in 0.2 seconds. No engine reset. So no
  reproducer yet. The dumps hold about 125 MB of a 1.3 GB VM, and the rest reads as
  a scratch page. Next try: start the game with `INTEL_DEBUG=capture-all`, crash it
  in the lodge, collect, convert, replay.
- 2026-12-22 08:35: lodge entered with Shadows off, confirmed in the game's Video
  settings. No hang. No engine reset in the kernel log up to 08:39. One try out of
  one, against two hangs out of two with shadows at 1. Shadows off is the workaround
  for now.
- 2026-12-22 08:43:16: the capture-all run. Launcher started with
  `INTEL_DEBUG=capture-all`, shadows back at 1, lodge entered, hung. Collected at 08:44:
  707 MB dump, 159 buffers, 19.5 GB of address space. Hang dump 16 GB, in
  `~/.local/share/eac-reports/2026-12-22/`.
- 2026-12-22 08:56: the replay resets the engine, four runs out of four, 0.66 seconds
  after submit. It needed `patches/mesa-hang-replay-userptr.patch`: Mesa's replay tool
  could not bind `userptr` buffers on `xe`. The replay stops about 500 commands
  earlier than the game did, at a `RESOURCE_BARRIER` before a `COMPUTE_WALKER`. So a
  reproducible hang, not yet proven to be the same one. Compressed buffers are not
  restored by the tool and may be why. Detail in the Mesa draft.
- 2026-12-22 09:09:13: lodge with `INTEL_DEBUG=noccs,nohiz`, shadows at 1. It hung
  all the same, 48 seconds after the game log opened. Same breadcrumbs:
  `ShadowDepths`, atlas of `Spotlight_PresentsRight_Kick`. So colour compression and
  the hierarchical depth buffer are not needed for the hang. No dump of this one:
  the slot still held a dump from the 08:58 replay. A held dump is not dropped after
  five minutes, as was assumed. It stays until cleared. The collect script now prints
  whose dump it saved. The two replay dumps stop at the same address, `0x63faa09ac`.
- 2026-12-22 09:14:29: lodge with `INTEL_DEBUG=capture-all,noccs,nohiz`. Hung again.
  Dump collected: 800 MB, 156 buffers, none compressed. So the switches do reach
  the game.
- 2026-12-22 09:15: **reproducer.** The replay of that dump resets the engine three
  runs out of three and stops at the same address as the game, `0x63e2b5f88`, with the
  same engine registers. No game, Proton or anti-cheat needed. Stop point: a
  `RESOURCE_BARRIER` after a draw into a depth buffer. Files in
  `~/.local/share/eac-reports/2026-12-22/`: `xe-devcoredump-0914.txt` (and `.zst`),
  `.hang.dmp` (16 GB), `.decoded.txt`, and the replay's own dump.
- 2026-12-22 09:20: `ops/xe-hang-replay.sh` written and run in the game boot: 3 resets
  in 3 runs, same stop address as the game. It logs to `ops/log/xe-hang-replay.log`.
  Next: the same script in the normal boot, kernel 7.3.5.
- 2026-12-22 09:24: step 5 read back from the logs, in the normal boot.
  The 01:30 boot ran generation 105 (`init=` names its store path). Only Limine has an
  entry for 105, so Limine started it, with Secure Boot on. The 09:22 boot says so
  outright: `BootCurrent` 0006, loader "Limine 12.9.4".
  `sudo eac-boot` from that Limine boot worked. The game boot's own check, "CachyOS's
  signed systemd-boot started this boot", finished with no warning. `/boot/loader/loader.conf`
  now reads `timeout 0` and `editor no`, the file the patch writes. So `bootctl set-oneshot`
  does work with Limine as the loader. Anti-cheat let the game into a match at 01:34.
  A plain reboot came back through Limine.
  Still owed: `sudo eac-status` in a game boot started this way, and the user's word on
  the menu font.
- 2026-12-22 09:25: normal boot, kernel 7.3.5 (NixOS stock). `ops/xe-hang-replay.sh`:
  3 resets in 3 runs, same stop address as the game, same registers. So the hang is
  not the CachyOS kernel's. The report stays with Mesa first. Replay dump saved as
  `xe-devcoredump-0914-replay-7.3.5-1222-0924.txt`.
- 2026-12-22 09:40: the report files are public as a GitHub release on this repo, tag
  `xe-hang-2026-12-22` (user chose this over a bucket: free, no billing). The Mesa
  issue text was rewritten to lead with the reproducer. Not filed yet: the user wants
  it filed through Chrome, with a look before submit, and Chrome was not connected.
- 2026-12-22 11:03: **one draw.** `ops/xe-hang-bisect.py` cuts the reproducer's batch
  short and replays. A binary search ends on command 1459, a `3DPRIMITIVE_EXTENDED`
  of 783 indexed vertices at `0x63e2b5600`. Cut before it: clean. Cut after it: reset.
  The whole frame without that one draw: clean, twice. Without another draw: reset.
  Its shaders have no loop. Disassembly saved beside the dump. Normal boot, 7.3.5.
  Log in `ops/log/xe-hang-bisect.log`.
- 2026-12-22: **filed** with Mesa as https://gitlab.freedesktop.org/mesa/mesa/-/work_items/17369
  The user posted it by hand: Mesa's GitLab shows a bot check that Claude does not pass.
- 2026-12-22: tool fix prepared for a Mesa merge request. Branch
  `intel-hang-replay-xe-userptr` in `/usr/src/mesa` (main, 27.0.0-devel), change
  uncommitted, also as `patches/mesa-hang-replay-userptr-main.patch`. The bug is still
  on main; it came in with d1cad0da827. Mesa's rules (`docs/submittingpatches.rst`):
  the commit message, comments and all GitLab text must be the submitter's own words,
  no autonomous tools on its GitLab, and an LLM-written change carries
  `Generated-by: LLM`. So the user writes the message and opens the request.
  Issue 17369 was posted with text Claude drafted. That needs the user's attention.
- 2026-12-22 12:05: the tool fix was reworked with the user, line by line: the cleanup
  loop and its type check stay, the host pointer is kept in a new `userptr_map` field,
  `align64` and `to_user_pointer` replace the raw arithmetic and cast. Built against
  26.3.1 and tested: 3 resets in 3 runs, same stop address. `patches/` holds that
  diff (plus one renamed comment). The branch in `/usr/src/mesa` is uncommitted; the
  user writes the commit message.
- 2026-12-22: tool fix committed in `/usr/src/mesa` as 168f765f7f6 on branch
  `intel-hang-replay-xe-userptr`, with the user's own commit message and
  `Generated-by: LLM`. Not pushed. The fork, the push and the merge request are the
  user's to do.
- 2026-12-22: the tool fix against Mesa main (27.0.0-devel). The patched file compiles
  on main, and `intel_error2hangdump` builds and links. A runnable `intel_hang_replay`
  from main was not obtained. A driver-less configuration builds a stub NIR and the
  Intel tools do not link (`nir_print_instr`), with or without the patch. The Nix
  recipe for 26.3.1 does not configure main: `-Damdgpu-virtio` was renamed, then
  DirectX-Headers is too old. Stopped there. So: compile-tested on main, run-tested
  on 26.3.1. /usr/src/mesa is now a full checkout.
- 2026-12-22 12:53: **confirmed on Mesa main** (27.0.0-devel, b374f8b63e0 plus the
  commit 168f765f7f6). Tools built in `/usr/src/mesa/build-tools` with
  `-Dgallium-drivers=softpipe -Dvulkan-drivers= -Dtools=intel -Dllvm=disabled`. The
  software renderer is only there so main builds its full NIR library. With no
  graphics API at all, main builds a NIR stub and the Intel tools do not link
  (rule from 931dba218ea). Results on kernel 7.3.5:
  - unpatched main: `Failed to bind BO ... Error: -22`, no replay;
  - main with the commit: 3 resets in 3 runs, same stop address as the game.
  `ops/xe-hang-replay.sh` takes `XE_TOOLS=DIR` to use another build of the tools.
- 2026-12-22: the Mesa commit now carries the author address the user chose for
  upstream work. Its id changed from 168f765f7f6, and again when the sign-off line was added. Run `git -C /usr/src/mesa log -1` for the current one. Same content and
  message. Still not pushed.
- 2026-12-22: forking `mesa/mesa` was refused: "Limit reached. You cannot create
  projects in your personal namespace." New freedesktop accounts have a project limit
  of zero. The user asked for it to be lifted: https://gitlab.freedesktop.org/freedesktop/freedesktop/-/work_items/4930
  The commit waits in `/usr/src/mesa` until then.
- 2026-12-22: the release's `mesa-hang-replay-userptr.patch` replaced with the committed
  version (204ab229f07, as `git format-patch` output). The user's freedesktop GitLab
  username is now `andormaybe`, so the fork will be `andormaybe/mesa`.
- 2026-12-22: `fn` (in `~/dotfiles/bin`) starts the launcher with Mesa test switches:
  `fn nrb` for `no-resource-barrier`, `fn cap` for the full replayable capture,
  `fn FLAGS` for any other list, `fn --mesa DIR` for another driver build. Each start
  is noted in `ops/log/fn.log`. Next test: `fn nrb` in the game boot, shadows on, lodge.
- 2026-12-22: Mesa main's Intel drivers built with `ops/mesa-main-driver.sh` (main at
  b374f8b63e0, iris and ANV and llvmpipe only, video frontend off). Linked at
  `~/.local/share/eac-reports/mesa-main-driver`, not installed. In the normal boot
  `vulkaninfo` reports "Mesa 27.0.0-devel" on the B390 with `VK_DRIVER_FILES` pointing
  at it, and "Mesa 26.3.1" without. Not yet tried in the game:
  `fn main` (short for `fn --mesa ~/.local/share/eac-reports/mesa-main-driver`),
  shadows on, lodge.

- 2026-12-22 15:28: game boot through `fn boot` (pkexec). Two tests, shadows at 1.
  - **15:30 `fn main`, Mesa main's driver (27.0.0-devel, b374f8b63e0): the lodge did
    not hang.** Game log open 15:31:17 to 15:34:36, the lodge level loaded, no GPU
    crash line, no engine reset in the kernel log. The game and the anti-cheat
    accepted the swapped driver. One run. That the game really loaded the main
    driver was not checked from inside the session: next time, while it runs, look
    for `libvulkan_intel.so` in the game process's maps.
  - **15:34 `fn nrb`, the system driver (26.3.1) with `no-resource-barrier`: hung**
    at 15:35:57, 27 seconds after the game log opened. Dump collected (91 MB,
    `xe-devcoredump-1536.txt`). It stops at a `PIPE_CONTROL` (IPEHR `0x7a000004`,
    ACTHD `0x63ebadd6c`), not at a barrier. So the barrier command is not the cause.
  - Reading: 26.3.1 hangs six lodge entries out of six with shadows on. Main does
    not, once. The fix is probably already in Mesa main. Next: confirm with a second
    `fn main` run and the maps check, then find which change between 26.3.1 and main
    does it.

- 2026-12-22 15:41: second `fn main` run. In the game's Wine session, `explorer.exe` and
  `xalia.exe` have `/nix/store/...-mesa-27.0.0-devel/lib/libvulkan_intel.so` mapped, and
  the game process has `VK_DRIVER_FILES` set to the main build. The game process's own
  map shows no Vulkan library at all, so that last step is inferred. No engine reset
  from 15:41 to 15:44 with the game up.

- 2026-12-22 15:44: the user entered the lodge in that second `fn main` run. No hang,
  no engine reset. So Mesa main is two clean lodge entries out of two, against six
  hangs out of six on 26.3.1. Next: tell Mesa issue 17369, then find the fixing change.

- 2026-12-22 15:48 onward: the user changed game settings in the running `fn main`
  session, after the clean lodge entry (game log: first apply at 15:48:24). So both
  clean lodge entries on Mesa main were made with the settings 26.3.1 hung on. Changed
  since: fullscreen mode 1 to 0, anti-aliasing TSR Low to XeSS, 3D resolution 100 to 50,
  frame limit 60 to 120, motion blur on, FPS counter on. Shadows still 1. Any later
  lodge test is under these new settings: note that when comparing.

- 2026-12-22 16:03 and 16:10: Wayland mode (`fn main way`, Proton's Wayland driver) on
  Mesa main. It starts, and the anti-cheat accepts it. Problems seen: at 16:03 a
  720 x 480 window and "a weird amalgamation of the lodge and the lobby" (not seen by
  Claude, no GPU reset, clean exit); at 16:10 the window flipping between full screen
  and windowed. Likely causes: the game was in exclusive Fullscreen at 720 x 480, and
  a Hyprland rule forced full screen from the other side. Both changed at 16:12: the
  game set to Windowed Fullscreen (snapshot `windowed-fullscreen`, the earlier state
  kept as `before-windowed-fullscreen`), and the rule now only places the window on
  workspace 10. Not retested yet. The clean lodge results on main are from XWayland
  mode.

- 2026-12-22 21:11: Wayland mode retest (`fn main way go`), Mesa main. The `go` link
  works: the launcher logs `launch source=deep_link` and the game starts with no
  click. The game window is a native Wayland window on workspace 10, full screen,
  1440 x 960 (the panel's logical size at scale 2), and stays there. User: "fps is
  mid-50s nice and crisp". Settings: XeSS, 3D resolution 100, limit 120, shadows 1.
  No engine reset and no GPU dump. No flipping. Lodge entry in this mode: clean ("lodge
  works, fine"). That is the third clean lodge entry on Mesa main, and the first in
  Wayland mode.

- What the hang looks like, in the user's words (2026-12-22): "When it does not work
  the lobby renders, the color looks off, and it freezes without audio. When it works
  there is no lobby and the lodge comes closer." So the failing frame is drawn during
  the lobby-to-lodge change, while the lobby is still on screen. That fits the
  reproducer: the hang is in the shadow atlas pass of a frame.

- Correction to the 21:11 entry: "3D resolution 100" was read from
  `sg.ResolutionQuality`, but with XeSS on, the XeSS preset sets the draw size
  (`XeSSQuality=2`, shown to the user as Balanced). Dynamic resolution was also on
  (`bUseDynamicResolution=True`) with the limit at 120, so the draw size moved by
  itself. Treat fps figures from that day as rough.

- 2026-12-22 21:33: the user changed to a playing setup, snapshot `performance-2880`:
  rendering mode Performance (`PreferredFeatureLevel=es31`), 2880 x 1920 (the game
  offers the panel's real size in Wayland mode), exclusive Fullscreen, limit 60,
  shadows off, lower dials, GPU crash debugging on. Not run yet. This setup avoids the
  shadow pass, so it says nothing about the hang. For hang tests use a DirectX 12
  snapshot with shadows on (`windowed-fullscreen` or `hang-baseline`).

- 2026-12-22 night: the driver that works is our own build of Mesa main (`fn main`),
  not a release. Which release first has the fix is not known. Built the 26.3.3
  Intel driver to find out (`ops/mesa-main-driver.sh mesa-26.3.3`, which now takes a
  tag; link `~/.local/share/eac-reports/mesa-26.3.3-driver`; vulkaninfo: "Mesa
  26.3.3"). There are 73 changes under `src/intel` between 26.3.1 and 26.3.3. The
  first build failed before compiling: `/usr/src/mesa` is a blobless partial clone,
  and Nix's git reader cannot fetch missing files. `git archive TAG >/dev/null`
  fetches a tag's files; done for 26.3.3 and 26.3.2. **Not tested in the game yet.**

  The test, with the settings that hang on 26.3.1 (game closed first):

      fn use hang-baseline          DirectX 12, shadows on, as on the first hang
      fn mesa 26.3.3 go bye         XWayland mode, as on the first hangs
      (enter the lodge)
      fn use performance-2880       back to the playing setup afterwards

  Clean lodge: a NixOS update to 26.3.3 or later fixes it without our build, and
  26.3.2 is the next to try (`ops/mesa-main-driver.sh mesa-26.3.2`). A hang: the fix
  is only on main so far; collect with `ops/eac-crash-collect.sh`, then bisect main.
  One clean entry is weak evidence: 26.3.1 hung 6 of 6, so two clean entries are
  worth having before believing it.
- **2026-12-23 06:39, 26.3.3 hangs.** `fn use hang-baseline`, then `fn mesa 26.3.3
  go bye`. Game up at 06:38:49; the kernel logged "Timedout job ... in GameThread"
  at 06:39:18, about 30 s in. Collected at 06:42 into
  `~/.local/share/eac-reports/2026-12-23/` (GPU dump 48 MB). So the fix is not in
  26.3.3; it is on main only, somewhere up to `b374f8b63e0`. Next is a bisect of
  main for the change that fixes it. One gap: the driver the game loaded was not
  read from the process (its library list needs root, and the game had exited
  before that was run). `fn` printed the 26.3.3 path, and the same switch gave the
  clean runs on main. The game's own log is no help: it shows a made-up driver
  number, "35.0.999.9999".
- **2026-12-23, the replay cannot bisect the driver.** It plays back the GPU commands
  26.3.1 wrote; no driver is in that loop (it reset the GPU with tools built from
  main too, 12-22 12:53). A search through main needs the game: a start and a
  minute's wait per step, since the hang comes about 30 s in and shows in the kernel
  log. From deeb191f15b (where 26.3 branched, 2026-10-15) to b374f8b63e0 there are
  5253 changes, 780 under `src/intel`.
- **2026-12-23, a lead: the new shader compiler.** Main has a second Intel shader
  compiler, Jay (`src/intel/compiler/jay`), on by default for Xe2 and Xe3
  (`intel_use_jay_for_stage` in `src/intel/dev/intel_debug.c`). 26.3 has only the
  old one, brw. `INTEL_DEBUG=no-jay` turns Jay off on main.
- **2026-12-23 06:47, `fn main no-jay go bye`: not the same failure.** The user saw
  a hang. The kernel logged no "Timedout job" and held no GPU dump. The game
  process died with SIGSEGV at 06:48:17, about 35 s after the game's log began; its
  log stops mid-line-stream with no error. The backtrace is Wine's fault handler
  faulting again, no driver frame readable. So: main with the old compiler does
  not run clean, but this run did not show the GPU hang either. One run. Not yet
  known: whether it repeats, and whether the old compiler on main is simply broken
  on Xe3. Collected at 06:48 beside the 06:42 set.
  What the user saw, in their words: "when it works the lobby/lodge image of a
  player character after selecting lodge icon is a very quick blip/flash image and
  then the lodge displays subsequently the lodge animates towards the player and
  the music continues. when it crashed this time, for the first time, it did not
  freeze after selecting lodge icon on the player character with odd colors,
  instead it advanced slowly to the lodge and then froze without audio. So in some
  sense the system got a little bit farther but not much. And not entirely the
  same exact spot." So the eye and the kernel log agree: later than the hang, past
  the odd-colour frame, and a different end.
- **2026-12-23 06:55, `fn main no-jay go bye` again: clean lodge.** No GPU timeout,
  no crash; the user: "lodge responded fine. a few pauses i notice now that i have
  stared at this for a while, but no crash." So main with the old compiler does
  not hang at the lodge (one clean entry), and the 06:47 crash did not repeat. The
  compiler change is then not what fixes the hang; something else on main is. Not
  checked: that `INTEL_DEBUG=no-jay` reached the game process (it had exited before
  its environment was read); `fn` printed it.
- **Corrections from that run.** (1) The hang comes when the user selects the lodge
  (the snowflake icon at the top of the lobby), not at a fixed time after start:
  the "30 s" and "35 s" above are how long the user took to get there. A bisect
  step therefore needs the user to select the lodge. (2) The driver was read from
  the live game at last: `/nix/store/5zawkksd75rxxsaqs3pcn4lpwjm90nyb-mesa-27.0.0-devel/lib/libvulkan_intel.so`.
  The process named `FortniteClient-` is the anti-cheat wrapper; the game is its
  child, named `GameThread`, and its `/proc/PID/maps` is "Permission denied" to the
  user, so the read needs root:
  `pkexec sh -c "grep -o '/nix/store/[^ ]*libvulkan_intel[^ ]*' /proc/PID/maps | sort -u"`.
  The 26.3.3 run at 06:39 was not read this way.
- **2026-12-23 07:30, CORRECTION: 26.3 has Jay too.** The entry above ("26.3 has
  only the old one, brw") is wrong and was never checked. `mesa-26.3.1`,
  `mesa-26.3.3` and the branch point all have `src/intel/compiler/jay`, the
  `no-jay` switch, and Jay on by default for Xe2 and Xe3. So every hang so far
  was with Jay, and what the `no-jay` runs on main showed is only that brw on
  main also gets through the lodge. It does not clear Jay: the fix may well be
  one of the many "jay:" changes on main. The commit-message search below left
  Jay changes out on the strength of the wrong belief; that part needs redoing.
  The test this opens: the hanging release with Jay off (`fn mesa 26.3.3 no-jay`,
  or the system driver with `fn no-jay`). Clean there would put the bug in Jay
  and give a workaround needing no build of our own.
- **2026-12-23 07:16 on, the search through main, with the game.** Candidates: 1357
  changes in `deeb191f15b..b374f8b63e0` under `src/intel src/vulkan src/compiler
  src/util` (list order newest first). `ops/mesa-main-driver.sh COMMIT` builds one
  in about 2.5 min as `mesa-bisect-ID-driver`; `fn mesa bisect-ID go bye` runs it.
  `fn` now reads the loaded driver and INTEL_DEBUG from the game (root, once per
  start) into `ops/log/fn.log`; every run below was confirmed that way.
  | time | driver | result |
  |---|---|---|
  | 07:16 | df7e5437830 (11-21, no. 679) | clean lodge |
  | 07:22 | 1ee0d193c81 (11-06, no. 1018) | clean lodge |
  | 07:26 | 00a0489fdb8 (10-27, no. 1188) | froze at "loading plugins", SIGSEGV 07:28:04, no GPU timeout: no answer |
  | 07:30 | 26.3.3 with `no-jay` | froze before the lodge (game log stops 07:31:21), SIGSEGV 07:31:46, no GPU timeout: no answer |
  So the fix is in nos. 1018 to 1357, on or before 2026-11-06, if the two clean
  runs hold. **A second fault is in the way:** the game process freezes and dies
  with SIGSEGV, with no "Timedout job", no GPU dump and no Unreal crash folder (the
  real hang leaves all three; its Unreal record says CrashType GPUCrash). Seen
  three times: main `no-jay` 06:47, 00a0489fdb8, 26.3.3 `no-jay`. The backtrace is
  only Wine's fault handler. One guess, unproven: it comes on a configuration's
  first run, while every shader is compiled afresh (main `no-jay` crashed first,
  then ran clean). Rerun before believing any such result.
- **2026-12-23 07:39, 00a0489fdb8 second run: SIGSEGV again** at 07:40:00, 34 s
  after the driver loaded, game log stops at frame 42, no GPU timeout. Two of two:
  this build cannot be tested (and the first-run guess does not hold for it). It
  is skipped. The search now picks points that split the 76 Jay changes left in
  nos. 1018 to 1357. Next: e98491a7ede (11-03, no. 1103).
- **2026-12-23 07:41, e98491a7ede (11-03, no. 1103): clean lodge**, confirmed from
  the game. The fix is on or before 2026-11-03: nos. 1103 to 1357, 49 Jay changes.
  Next: acb4c6e4903 (11-02, no. 1130).
- **2026-12-23 07:33, 26.3.3 with `no-jay`, second run: the lodge is entered.**
  Confirmed from the game: `mesa-26.3.3/lib/libvulkan_intel.so`, `INTEL_DEBUG=no-jay`.
  No GPU timeout, no crash, game alive throughout. The user: "Going from the
  lobby/lodge no sound back to play and back to lodge then enters lodge." So the
  first selection sat on the lobby frame with no sound (picture
  `screen-073412-26.3.3-no-jay.png` in the reports folder: a whole, normal lobby
  frame, game still writing its log), and after Play and back, the lodge came
  up. With Jay on, the same release hangs the GPU there every time (7 of 7).
  **So the hang needs Jay.** One clean entry; the first-run guess fits again
  (07:30 froze and died, 07:33 fine). A workaround to try on the stock system
  driver: `fn no-jay go bye`.
- **2026-12-23, reading the commit messages instead of bisecting.** The user's idea.
  We do not know which file the fix is in, only the symptom (one draw in the shadow
  pass). Of the changes on main under `src/intel`, `src/vulkan`, `src/compiler`,
  914 were not copied back into 26.3 (995 were: "cherry picked from" lines in
  `deeb191f15b..mesa-26.3.3`). Their messages were searched for hang, PTL, Xe3,
  vkd3d, UE5, shadow. No message describes this hang. Looked at and set aside:
  - 604f5fd4f23, a revert of a change that "generate[s] hangs on some games" via
    extra 3DSTATE_VERTEX_BUFFERS: neither it nor the change it reverts is in 26.3.
  - 8a65fc24ade "Use correct URB size for XE3" (VS entries 4800 to 5888): the
    26.3.1 hang dump already programs 5888 VS entries, so the hardware values
    were coming from elsewhere; this table change is unlikely to matter.
  - 21d4a606203, 5783d308013: hangs, but in compute shaders or with Jay.
  Not ruled out, only unexplained: a94d9f9ca9f and d6e4e27a16a (barriers before
  a render pass), 44d76121fbb / 0f18379060a (depth fast clear viewport, written
  for GFX35+), 1df6048d954 (compression on vkd3d buffers), the brw spill changes
  of 2026-11-04. So the messages do not replace the search with the game; they
  give a short list to show a maintainer.

## Open items

### Pick up here: the search for the fix (2026-12-23)

Next round: `fn mesa bisect-acb4c6e4903 go bye` (2026-11-02), with the game's
settings on `hang-baseline` (`fn use performance-2880` puts the playing set back).
The table of rounds is in the log above, under 07:16. A shutdown returns to the
normal boot; `sudo eac-boot` from there comes back to the game boot.

### Next idea: a Vulkan trace, so the search needs no game

The user is curious (2026-12-23). The hang replay plays back finished GPU commands
and skips the driver. A Vulkan trace (gfxreconstruct) records the game's requests
to the driver, shaders included; replaying it runs the driver and its compiler
again, so it could reproduce the hang on any Mesa build, in the normal boot, with
no game and no anti-cheat. It would also be a reproducer the Mesa developers can
run. Done so far: the tool is in the pinned nixpkgs, 1.0.4-unstable-2026-04-29,
with `gfxrecon-replay` and the capture layer
(`share/vulkan/explicit_layer.d/VkLayer_gfxreconstruct.json`). Not done: a test
capture and replay of a small program; a `fn` word to start the game with the
layer; a capture of "select the lodge". Not known: whether the anti-cheat
tolerates the layer, how big the trace is, whether its replay hangs.

### Parked: the game boot as a Limine entry

Asked 2026-12-23. Today the Limine menu lists only NixOS; the game boot is reached
by `eac-boot`, for one boot, through its own firmware entry and CachyOS's signed
systemd-boot. A shutdown therefore costs one extra reboot. Also: the game boot has
no hibernate (`/sys/power/state` is `freeze mem`), only s2idle sleep.

Reasons it is not a Limine entry, none of them a proven no:
- The module takes care to start the game kernel through CachyOS's signed loader.
  Which parts of the chain the anti-cheat checks is not known. Through Limine the
  loader is signed with our own keys.
- `eac-boot` copies the kernel and initrd to the boot partition on demand. A
  standing entry needs them kept there and in step with the system.
- With Secure Boot, Limine checks files against a list, so the entry must be
  declared in the NixOS config: a rebuild and a switch, from the normal boot.
- `eac.default = true` is refused with Limine (it swaps the loader).

The test, if wanted: add the entry, boot it, `sudo eac-status` (21 checks), then
see whether Fortnite allows a match. The last step is the unknown: the checks
could pass and the anti-cheat still object, in a way not known in advance. The
user decides whether to try that on their account.

### Pick up here: the Mesa tool patch

Waiting on freedesktop to lift the new-account project limit:
https://gitlab.freedesktop.org/freedesktop/freedesktop/-/work_items/4930

When it is lifted:

1. On gitlab.freedesktop.org, fork `mesa/mesa` into `andormaybe`. Public. Default
   branch only.
2. Push the commit that is waiting (204ab229f07, branch `intel-hang-replay-xe-userptr`):

   ```bash
   cd /usr/src/mesa
   git remote add fork git@gitlab.freedesktop.org:andormaybe/mesa.git
   git push fork intel-hang-replay-xe-userptr
   ```

   The push needs an SSH key on the GitLab account. If main has moved a lot, rebase
   first: `git fetch origin && git rebase origin/main`.
3. Open the merge request from the link the push prints. The description is the
   user's own words. Facts for it: tested on main at b374f8b63e0 and on 26.3.1, kernel
   7.3.5. Before: `Failed to bind BO ... Error: -22`. After: 3 resets in 3 runs, same
   stop address as the game. Built with
   `-Dgallium-drivers=softpipe -Dvulkan-drivers= -Dtools=intel -Dllvm=disabled`.
4. Link the merge request from Mesa issue 17369, and note it in the Log here.

Mesa's rules: every word posted there is the user's own, and no tool acts on their
GitLab by itself. The patch is public meanwhile, in the GitHub release
`xe-hang-2026-12-22`.

### The rest


- Where the Epic launcher comes from on NixOS. Answered on 2026-12-21: step 4.
- Run `epic-games` against the real launcher. Done on 2026-12-21.
- Watch nixos-eac issue #3 for replies.
- Watch freedesktop issue 4930 (fork permission). When granted: fork, push the
  branch, open the merge request.
- Watch Mesa issue 17369 for replies. Offer `patches/mesa-hang-replay-userptr.patch`
  as a merge request. Try `INTEL_DEBUG=no-resource-barrier` in the game.
- Report the Winterfest lodge GPU crash to Mesa or `xe`. Find out which first.
  It also happened in a match's warm-up on 2026-12-22, so the report is about the
  engine reset, not the lodge. Two `xe` dumps are held now, one from each place.
  Draft is written. Decoded. The replay did not hang. Shadows off avoids it (one try). A full-capture replay reproduces it.
  It reproduces on 7.3.5 too. Next: file, with the user's go.
  Offer the replay tool patch to Mesa too.
- The game's settings file is back at `sg.ShadowQuality=1`. Set Shadows off again to play.
- Does the lodge crash on the normal kernel too, in a mode without anti-cheat?
- Move the nixos-eac pin back to main when upstream PR #2 merges.
- Does the launcher update itself in place, or only by a new download?
- `nscd` start-limit-hit in the first game boot. It repeated on 2026-12-21 22:15.
  Find out whether it is the game boot or the two uplinks arriving together.
- `resume=` in the game boot. Ask upstream whether the module should drop it.
- Parked wish (2026-12-21): hibernation in the game boot, someday. Two blocks today.
  The CachyOS kernel has `CONFIG_HIBERNATION` off. And `lockdown=integrity`, which
  anti-cheat requires, refuses hibernation by itself. It needs resume images the
  kernel can authenticate. Watch upstream for that. Nothing to build now.
  Encrypted hibernation, with the key sealed in the TPM, gets the user's vote.
  Find the current patch series and its state before saying so anywhere public.
- In the game boot logind says CanSuspend yes (s2idle), CanHibernate and
  CanSuspendThenHibernate "na". `power.nix` closes the lid on battery with
  suspend-then-hibernate and hibernates at 5%. Test what both do in the game boot
  before trusting a closed lid or a low battery there.
- Offer upstream the pre-switch check. The README only warns about `switch`.
- suchi could offer `nixos-rebuild boot` in the game boot. That is in `~/dotfiles`.
- `tiny_power_button` is missing from the CachyOS kernel. Check the power menu in the game boot.
- `khiladi` gets a bare Hyprland session. Decide whether it needs the dotfiles.
