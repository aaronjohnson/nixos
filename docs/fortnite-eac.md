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
  Then leave Secure Boot off.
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

The riskiest step. Do it with time to spare and the phone at hand.

Before starting:

```bash
ops/hw-snapshot            # from misra, as before any firmware change
sudo cryptsetup luksDump /dev/nvme0n1p2 | grep -A3 -i tokens   # want: no systemd-tpm2 token
```

Flake inputs:

```nix
lanzaboote = {
  url = "github:nix-community/lanzaboote/v1.2.0";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

Module (add `lanzaboote.nixosModules.lanzaboote` to the modules list):

```nix
boot.loader.systemd-boot.enable = lib.mkForce false;
boot.lanzaboote = {
  enable = true;
  pkiBundle = "/var/lib/sbctl";
  autoGenerateKeys.enable = true;
  autoEnrollKeys.enable = true;
};
environment.systemPackages = [ pkgs.sbctl pkgs.efibootmgr ];
```

Order:

1. Rebuild with `boot`. Do not reboot yet.
2. Reboot into firmware (F2). "Administer Secure Boot". "Erase all Secure Boot
   Settings". This is Setup Mode. Save and boot.
3. First boot: Lanzaboote generates keys.
4. Second boot: it enrols them, with Microsoft's keys kept.
5. In firmware, confirm "Enforce Secure Boot" is on.

Check:

```bash
bootctl status | grep -i "secure boot"     # want: enabled (user)
sudo sbctl status
sudo sbctl verify
```

To carry over: the `consoleMode = "0"` setting moves under `boot.lanzaboote.settings`.
Check the option name when building.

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

Install the Epic launcher and Fortnite from the normal boot. Then:

```bash
sudo eac-boot       # copies kernel and initrd to the boot partition, reboots once
sudo eac-status     # in the game boot: full check
```

Start the game. The first launch asks for a password to install Epic's service.

In the game boot:

- Rebuild with `nixos-rebuild boot`, never `switch`.
- Hibernate does not work. Lockdown blocks it. Lid-close behaviour is untested.
- Treat it as gaming only. Epic's service runs as root. See the next section.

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

## Open items

- Where the Epic launcher comes from on NixOS. Not yet looked up.
- `tiny_power_button` is missing from the CachyOS kernel. Check the power menu in the game boot.
- `khiladi` gets a bare Hyprland session. Decide whether it needs the dotfiles.
