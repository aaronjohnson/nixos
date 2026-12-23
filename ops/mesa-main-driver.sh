#!/usr/bin/env bash
# Build the Intel drivers from Mesa main, to try in the game without installing them.
#
#   ops/mesa-main-driver.sh              builds /usr/src/mesa's local `main` branch
#   ops/mesa-main-driver.sh mesa-26.3.3  builds that tag (or any commit) instead,
#                                        to find which release first has a fix
#
# The question it answers: does the Fortnite GPU hang (docs/fortnite-eac.md) still
# happen with today's Mesa? The replay cannot tell: it replays the old driver's
# commands. Only the game, through a new driver, makes new ones.
#
# It reuses this repo's pinned Mesa recipe with the source swapped for main and the
# driver list cut down to Intel (iris, ANV) plus the software renderer. The other
# drivers want newer dependencies than the pin has. The result is linked at
# ~/.local/share/eac-reports/mesa-main-driver, or mesa-26.3.3-driver and the like
# for another ref. Nothing is installed or switched.
#
# Use it in the game boot with:   fn --mesa ~/.local/share/eac-reports/mesa-main-driver nrb
# Update the source first with:   git -C /usr/src/mesa fetch origin && git -C /usr/src/mesa branch -f main origin/main
set -euo pipefail

here="$(dirname "$(readlink -f "$0")")"
ref="${1:-main}"
name="${ref#mesa-}"
link="$HOME/.local/share/eac-reports/mesa-$name-driver"
rev="$(git -C /usr/src/mesa rev-parse "$ref^{commit}")"
version="$name"
[ "$ref" = main ] && version="27.0.0-devel"
echo "building Mesa $ref at $rev"

nix build --impure --out-link "$link" --print-build-logs --expr "
  let
    flake = builtins.getFlake \"git+file://$here/..\";
    pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
    lib = pkgs.lib;
    drop = [ \"-Damdgpu-virtio\" \"-Dfreedreno-kmds\" \"-Dgallium-drivers\" \"-Dvulkan-drivers\" \"-Dtools\" \"-Dvideo-codecs\" ];
  in
  pkgs.mesa.overrideAttrs (old: {
    version = \"$version\";
    src = builtins.fetchGit { url = \"file:///usr/src/mesa\"; rev = \"$rev\"; allRefs = true; };
    mesonFlags = (builtins.filter (f: !(lib.any (p: lib.hasPrefix p f) drop)) old.mesonFlags) ++ [
      \"-Dgallium-drivers=iris,llvmpipe\"
      \"-Dvulkan-drivers=intel\"
      \"-Dtools=\"
      \"-Dgallium-va=disabled\"
    ];
  })
"

echo "driver: $link"
ls "$link/share/vulkan/icd.d/"
