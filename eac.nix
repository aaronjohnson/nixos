# Fortnite's anti-cheat boot (Easy Anti-Cheat Linux v2). Runbook: docs/fortnite-eac.md.
#
# The game only starts on a boot Epic can verify: Secure Boot, a signed kernel, the IOMMU
# translating every device. This file grows one step at a time, as the runbook's steps pass.
{ ... }:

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
}
