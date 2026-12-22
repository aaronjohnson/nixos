# epic-games: Epic's official Linux launcher (an AppImage) on NixOS.
#
# Epic ships the launcher as a download, not a package. This runs the newest
# ~/Downloads/EpicGamesLauncher*.AppImage, unpacked once per version. The name
# has been seen with and without a version after x86_64.
#
# Two things it needs here, both found by /usr/src/eac/fortnite-nixos-claudified:
#
# - Four libraries Steam's runtime environment lacks. Without them the launcher
#   stops on libgpg-error.so.0.
# - The host /tmp. nixpkgs' steam-run has a private one. The anti-cheat installer
#   unpacks itself in /tmp and starts through systemd-run, outside the sandbox,
#   where a private /tmp does not exist. That fails with "service installation
#   failed with 203".
{ lib
, writeShellApplication
, makeDesktopItem
, symlinkJoin
, steam
, appimage-run
, coreutils
, libnotify
, libgpg-error
, libgcrypt
, e2fsprogs
, gmp
}:

let
  steamRunHostTmp = (steam.override { privateTmp = false; }).run;
  extraLibs = lib.makeLibraryPath [ libgpg-error libgcrypt e2fsprogs gmp ];

  script = writeShellApplication {
    name = "epic-games";
    runtimeInputs = [ coreutils appimage-run libnotify steamRunHostTmp ];
    text = ''
      dir=''${EPIC_APPIMAGE_DIR:-$HOME/Downloads}
      img=""
      for f in "$dir"/EpicGamesLauncher*.AppImage; do
        [ -e "$f" ] || continue
        if [ -z "$img" ] || [ "$f" -nt "$img" ]; then img=$f; fi
      done
      if [ -z "$img" ]; then
        msg="No EpicGamesLauncher*.AppImage in $dir. Download it from Epic first."
        echo "epic-games: $msg" >&2
        notify-send "Epic Games" "$msg" 2>/dev/null || true
        exit 1
      fi

      sum=$(sha256sum "$img" | cut -d' ' -f1)
      root="''${XDG_CACHE_HOME:-$HOME/.cache}/epic-games/$sum"
      if [ ! -x "$root/AppRun" ]; then
        echo "epic-games: unpacking $(basename "$img")" >&2
        mkdir -p "$(dirname "$root")"
        rm -rf "$root"
        appimage-run -x "$root" "$img" >/dev/null || true
        if [ ! -x "$root/AppRun" ]; then
          rm -rf "$root"
          echo "epic-games: could not unpack $img. Is the download complete?" >&2
          exit 1
        fi
      fi

      export LD_LIBRARY_PATH="${extraLibs}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      exec steam-run "$root/AppRun" "$@"
    '';
  };

  # The menu entry also takes com.epicgames.launcher:// links, which the
  # browser hands back after signing in.
  desktop = makeDesktopItem {
    name = "epic-games-launcher";
    desktopName = "Epic Games Launcher";
    comment = "Epic's Linux launcher, through steam-run";
    exec = "epic-games %u";
    categories = [ "Game" ];
    startupWMClass = "EpicGamesLauncher";
    mimeTypes = [ "x-scheme-handler/com.epicgames.launcher" ];
  };
in
symlinkJoin {
  name = "epic-games";
  paths = [ script desktop ];
  meta = {
    description = "Runs Epic's Linux launcher AppImage on NixOS";
    mainProgram = "epic-games";
  };
}
