# Intel result for nixos-eac

Filed on 2026-12-21 as https://github.com/jaxxen-dev/nixos-eac/issues/3, with both
`eac-status` outputs attached. The README there says Intel graphics "haven't been
tested". This file is the text as posted.

---

**Title:** Works on Intel: Framework 13 Pro (Panther Lake, Arc B390), full match completed

Fortnite runs under nixos-eac on an Intel laptop. Easy Anti-Cheat let the game into
matches, and one full match completed. Nothing Intel-specific was needed in the module.

This is a success report, not a bug. Please close it whenever you like; the notes
below are only suggestions.

**Machine**

- Framework Laptop 13 Pro, Core Ultra X7 358H, Arc B390 (PCI 8086:b082), BIOS 03.02.
- Secure Boot with Lanzaboote v1.2.0. Own keys plus Microsoft's.
- nixpkgs 2786a2a (26.11.20261121). nixos-eac 2a4679a (PR #2).
- Kernel 7.3.9-1-cachyos-eac. Mesa 26.3.1, `xe` driver, GuC 70.72.1.
- Fortnite Release-44.10 through the Epic launcher 0.139.0 and GE-Proton11-14.

**Results**

- `eac-status`: 7 of 7 in the normal boot, 21 of 21 in the EAC boot.
- IOMMU: all 21 groups DMA-FQ. No DMAR faults. Lockdown is integrity. Kernel not tainted.
- Graphics, wifi, Bluetooth audio, SOF audio and the NPU all work in the EAC boot.
- The game starts and signs in. Two matches played. The first ended in an
  elimination after five minutes. The second ran about twelve minutes and returned
  to the lobby. Anti-cheat raised nothing in either.
- Rendering is D3D12 through vkd3d-proton at feature level SM6.

**Problems seen**

- Entering the Winterfest lodge hangs the GPU, two times out of two. The kernel logs
  `xe ... Engine reset: engine_class=rcs` and the game reports
  `GPU Crashed or D3D Device Removed`. The lobby and the matches are fine. This looks
  like a Mesa or `xe` bug, not a nixos-eac one.
- One SIGSEGV on the first start, before the lobby loaded. The core shows Wine's own
  signal handler (GE-Proton11-14) reading through a null pointer on a native thread.
  What raised the first fault is unknown. Not seen in three later starts.
- This machine hibernates in its normal boot, on the regular kernel, so the config
  passes `resume=`. The EAC kernel has `CONFIG_HIBERNATION` off, so
  `systemd-hibernate-resume.service` fails in every EAC boot. Harmless. Could the
  module drop `resume=` for the EAC boot?
- `intel_iommu=on iommu.passthrough=0` ends up on the command line twice when the
  host config sets it too. Harmless.

**Notes for the README**

- `nixos-rebuild switch` in the EAC boot puts the regular system on the game kernel.
  A `system.preSwitchChecks` entry that refuses `switch` and `test` there stops it.
- A hash mismatch on a CachyOS package can mean the mirror dropped the old file. It
  answers the old address with a web page.

**Attachments**

- `eac-status` output, normal boot and EAC boot.
