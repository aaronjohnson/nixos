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

  # Step 2: Secure Boot. Passed step 1 on 2026-12-20 (all groups DMA-FQ).
  # First with Lanzaboote (2026-12-20), which made and enrolled the keys in /var/lib/sbctl.
  # Lanzaboote keeps systemd-boot's menu, and that menu has no font setting.
  #
  # Now Limine, for a boot menu that can be read on this panel. Limine signs itself with the
  # same sbctl keys, so nothing is enrolled again and there is no firmware visit. It checks
  # each kernel and initrd against a hash stored inside its signed binary.
  # autoGenerateKeys and autoEnrollKeys only act when /var/lib/sbctl/keys is missing. It is
  # not. They are on because nixos-eac requires them.
  #
  # To go back: set boot.lanzaboote.enable = true and boot.loader.limine.enable = false.
  # Until Lanzaboote's files are cleaned off /boot, its "Linux Boot Manager" firmware entry
  # still boots the generations it signed (firmware boot menu, F12).
  boot.loader.systemd-boot.enable = lib.mkForce false;
  boot.lanzaboote = {
    enable = false;
    pkiBundle = "/var/lib/sbctl";        # the keys, on the encrypted disk
    autoGenerateKeys.enable = true;
    autoEnrollKeys = {
      enable = true;
      includeMicrosoftKeys = true;       # option ROMs and other distros' shims (the default)
      # Framework: keep the keys the firmware came with, or its own updates won't install.
      includeFirmwareBuiltinKeys = true;
    };
  };
  boot.loader.limine = {
    enable = true;
    maxGenerations = 10;
    secureBoot = {
      enable = true;
      autoGenerateKeys = true;
      autoEnrollKeys.enable = true;
    };
    # The menu font, four times its 8x16 size: 90 columns by 30 rows on the 2880x1920 panel.
    style.graphicalTerminal.font.scale = "4x4";
  };
  environment.systemPackages = [
    pkgs.sbctl
    pkgs.efibootmgr
    # Step 4: `epic-games`, Epic's Linux launcher. Epic ships it as an AppImage to
    # download. This runs the newest one in ~/Downloads through Steam's runtime
    # environment, with the host /tmp the anti-cheat installer needs.
    (pkgs.callPackage ./pkgs/epic-games.nix { })
  ];

  # Step 3: the anti-cheat boot. Step 2 passed on 2026-12-20 (Secure Boot enabled, user mode).
  # Builds a second system from this config with CachyOS's signed kernel and the settings
  # the anti-cheat wants (lockdown, signed modules only, no kexec). It is not a menu entry:
  # `sudo eac-boot` boots it once, and a plain reboot comes back here.
  # Setup is run by hand (`sudo eac-setup`), so autoEnrollKeys stays off.
  eac.enable = true;

  # No `switch` in the game boot. The game boot is this config on CachyOS's kernel, and a
  # switch there puts the regular system on that kernel. On 2026-12-21 that swapped
  # nix-ld for the stub loader, and the anti-cheat installer needs nix-ld.
  # So `switch` and `test` refuse there. `nixos-rebuild boot` still works, and so does
  # everything in the normal boot. NIXOS_NO_CHECK=1 overrides, as for any such check.
  system.preSwitchChecks.gameBoot = ''
    case "''${2-}" in
      boot|dry-activate) exit ;;
    esac
    release=$(< /proc/sys/kernel/osrelease)
    case "$release" in
      *-cachyos-eac)
        echo "This is the game boot ($release)."
        echo "A switch here would put the regular system on the game kernel."
        echo "Use 'nixos-rebuild boot', or reboot and switch from the normal boot."
        exit 1
        ;;
    esac
  '';
}
