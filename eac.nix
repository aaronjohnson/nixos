# Fortnite's anti-cheat boot (Easy Anti-Cheat Linux v2). Runbook: docs/fortnite-eac.md.
#
# The game only starts on a boot Epic can verify: Secure Boot, a signed kernel, the IOMMU
# translating every device. This file grows one step at a time, as the runbook's steps pass.
{ lib, pkgs, ... }:

{
  # Step 1: IOMMU translation, tried on the normal kernel first.
  # The anti-cheat boot forces both of these. Today every device is identity-mapped, which
  # means the IOMMU lets it reach all of memory. With these, each device only reaches the
  # memory the kernel maps for it. Untested on Panther Lake, so it is proven here, where
  # the previous generation is one menu pick away.
  boot.kernelParams = [ "intel_iommu=on" "iommu.passthrough=0" ];

  # A separate login for games. The launcher and the game run as this user, and
  # /home/amj is mode 700, so they cannot read the main home. This does not stop Epic's
  # root service in the game boot: nothing short of a separate install does.
  # No password here: set one once with `sudo passwd khiladi`.
  users.users.khiladi = {
    isNormalUser = true;
    description = "Games";
    extraGroups = [ "video" "networkmanager" ];
  };

  # Step 2: Secure Boot with Lanzaboote. Passed step 1 on 2026-12-20 (all groups DMA-FQ).
  # Lanzaboote replaces systemd-boot's installer but keeps its menu, and reads
  # configurationLimit and consoleMode from the systemd-boot settings in configuration.nix.
  # Safe to land before the firmware visit: with Secure Boot off the signed files boot
  # like any others, and keys are only enrolled while the firmware is in Setup Mode.
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";        # the keys, on the encrypted disk
    autoGenerateKeys.enable = true;      # made on the first boot (or switch) with this
    autoEnrollKeys = {
      enable = true;                     # systemd-boot enrols them, once in Setup Mode
      includeMicrosoftKeys = true;       # option ROMs and other distros' shims (the default)
      # Framework: keep the keys the firmware came with, or its own updates won't install.
      includeFirmwareBuiltinKeys = true;
    };
  };
  environment.systemPackages = [ pkgs.sbctl pkgs.efibootmgr ];

  # Step 3: the anti-cheat boot. Step 2 passed on 2026-12-20 (Secure Boot enabled, user mode).
  # Builds a second system from this config with CachyOS's signed kernel and the settings
  # the anti-cheat wants (lockdown, signed modules only, no kexec). It is not a menu entry:
  # `sudo eac-boot` boots it once, and a plain reboot comes back here.
  # Setup is run by hand (`sudo eac-setup`), so autoEnrollKeys stays off.
  eac.enable = true;
}
