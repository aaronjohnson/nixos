#!/usr/bin/env bash
# Build Mesa's Intel debugging tools, for reading xe GPU dumps.
#
# The installed Mesa is built without them. This builds the same Mesa from this
# repo's nixpkgs pin with `-Dtools=intel` added and one small patch to the replay
# tool, and links the result outside the repo. Nothing is installed into the system.
#
#   ops/mesa-intel-tools.sh       builds, then prints where the tools are
#
# Tools of interest in the result's bin/:
#   aubinator_error_decode   decode an xe devcoredump: which instruction hung
#   intel_error2hangdump     turn a devcoredump into a replayable hang dump
#   intel_hang_replay        resubmit a hang dump to the GPU. Hangs it on purpose.
#
# Safe to run again: a finished build is reused from the Nix store.
set -euo pipefail

here="$(dirname "$(readlink -f "$0")")"
link="$HOME/.local/share/eac-reports/mesa-intel-tools"
mkdir -p "$(dirname "$link")"

nix build --impure --out-link "$link" --print-build-logs --expr "
  let
    flake = builtins.getFlake \"git+file://$here/..\";
    pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
  in
  pkgs.mesa.overrideAttrs (old: {
    mesonFlags = map (
      f: if pkgs.lib.hasPrefix \"-Dtools=\" f then f + \",intel\" else f
    ) old.mesonFlags;
    # intel_hang_replay: make userptr binds work on xe (page-aligned memory, host
    # address in the userptr field). Without it the bind fails with EINVAL.
    patches = (old.patches or [ ]) ++ [ $here/../patches/mesa-hang-replay-userptr.patch ];
  })
"

echo "tools: $link/bin"
ls "$link/bin"
