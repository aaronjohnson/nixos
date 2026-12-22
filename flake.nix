{
  description = "System Flake for Framework Laptop";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    claude-code-flake.url = "github:sadjow/claude-code-nix";
    claude-code-flake.inputs.nixpkgs.follows = "nixpkgs";
    jantar.url = "github:aaronjohnson/jantar/dhruva";
    jantar.inputs.nixpkgs.follows = "nixpkgs";
    misra.url = "github:aaronjohnson/misra/v0.8.0";
    misra.inputs.nixpkgs.follows = "nixpkgs";
    # Secure Boot for NixOS: signs each generation with keys made on this machine.
    # Step 2 of the anti-cheat boot (docs/fortnite-eac.md).
    lanzaboote.url = "github:nix-community/lanzaboote/v1.2.0";
    lanzaboote.inputs.nixpkgs.follows = "nixpkgs";
    # Fortnite's anti-cheat boot: this config on CachyOS's signed kernel, booted once
    # through CachyOS's signed loader. Step 3 (docs/fortnite-eac.md). Pinned; no inputs.
    # The pin is upstream PR #2 (cachyos-update/auto), not main yet: CachyOS replaced
    # systemd-boot-cachyos-signed 262.2_1-1 with 262.3_1-1 and main no longer builds.
    # Move it back to a main commit when that PR merges.
    nixos-eac.url = "github:jaxxen-dev/nixos-eac/2a4679a1588f6ec28f54ad37c6b2ca40bfce7d0e";
  };

  outputs = { self, nixpkgs, claude-code-flake, jantar, misra, lanzaboote, nixos-eac, ... }@inputs:
  let
    # nixos-eac with a local patch that accepts Limine in place of Lanzaboote
    # (docs/fortnite-eac.md, "The boot menu font"). Drop it when upstream takes the change.
    nixos-eac-limine = nixpkgs.legacyPackages.x86_64-linux.applyPatches {
      name = "nixos-eac-limine";
      src = nixos-eac;
      patches = [ ./patches/nixos-eac-limine.patch ];
    };
  in {

    nixosConfigurations = {

      hadron = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = { inherit claude-code-flake; };
	modules = [
          ./configuration.nix
          jantar.nixosModules.default            # dashboard on VT12
          misra.nixosModules.default             # sensor cross-checks
          lanzaboote.nixosModules.lanzaboote     # the fallback loader, off (settings in eac.nix)
          "${nixos-eac-limine}/module.nix"       # anti-cheat boot, patched (settings in eac.nix)
	];
      };
    };
  };
}
