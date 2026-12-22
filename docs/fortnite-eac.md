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
2. `sudo ops/limine-check.sh`. It reads and changes nothing. Go on only at PASS.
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

## Open items

- Where the Epic launcher comes from on NixOS. Answered on 2026-12-21: step 4.
- Run `epic-games` against the real launcher. Done on 2026-12-21.
- Watch nixos-eac issue #3 for replies.
- Report the Winterfest lodge GPU crash to Mesa or `xe`. Find out which first.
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
