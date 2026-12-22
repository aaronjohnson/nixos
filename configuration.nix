# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{ config, lib, pkgs, claude-code-flake, ... }: {

  # Solarized Dark on the text consoles (Ctrl+Alt+F2…)
  console.colors = [
    "002b36" "dc322f" "859900" "b58900" "268bd2" "d33682" "2aa198" "eee8d5"
    "073642" "cb4b16" "586e75" "657b83" "839496" "6c71c4" "93a1a1" "fdf6e3"
  ];

  # Intel NPU driver; nixpkgs' driver loads the model compiler
  # (openvino-intel-npu-compiler) from its store path since NixOS/nixpkgs#570230.
  hardware.cpu.intel.npu.enable = true;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Binary cache for nixos-intel-npu (filled by its CI, incl. this laptop's runner).
  nix.settings.extra-substituters = [ "https://nixos-intel-npu.cachix.org" ];
  nix.settings.extra-trusted-public-keys = [
    "nixos-intel-npu.cachix.org-1:ikhkuI/crInBQxA1PBUQAupWk13HfJCDAIYHHn7/g3A="
  ];

  imports =
    [ # Include the results of the hardware scan.
      ./hardware-configuration.nix
      ./github-runner.nix   # self-hosted CI runner for nixos-intel-npu
      ./power.nix
      ./phone-fallback.nix  # Bluetooth tethering when Wi-Fi has no internet
      ./captive-portal.nix  # captive-browser: Wi-Fi login pages while the tether is up
      ./jantar.nix          # dashboard on VT12 (Ctrl+Alt+F12)
      ./misra.nix           # cross-checks power and network sensors
      ./privacy.nix         # mic/camera switch state for the bar
      ./games.nix           # Steam, gamemode, gamescope, Godot, Aseprite
      ./eac.nix             # Fortnite's anti-cheat boot, step by step (docs/fortnite-eac.md)
      ./wifi-direct.nix     # wpa_supplicant P2P signals reach NM (Miracast to the TV)
      # ./consoles.nix      # btop on VT11, nvtop on VT10: off for now (Hyprland lost the
      #                     # display on returning from them, 2026-10-10)
    ];

  environment.sessionVariables = {
    WLR_NO_HARDWARE_CURSORS = "1";
    NIXOS_OZONE_WL = "1";
  };

  programs.uwsm.enable = true;

  # npm never runs package install scripts (preinstall/postinstall), the usual
  # way a bad package gets code onto the machine. Written to /etc/npmrc.
  programs.npm = {
    enable = true;
    package = pkgs.nodejs;
    npmrc = "ignore-scripts=true";
  };

  # direnv + nix-direnv: a project's `.envrc` containing `use flake` enters its
  # devShell on cd, so tools come from the project's flake, not global installs.
  programs.direnv.enable = true;

  # Other people's code lives in /usr/src, outside ~: Claude Code trusts ~ (and so
  # everything under it), while a checkout in /usr/src still gets the trust prompt.
  systemd.tmpfiles.rules = [ "d /usr/src 0755 amj users -" ];

  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
  };

  # Polkit agent: quickshell (~/dotfiles/quickshell/PolkitPrompt.qml) asks for the
  # password for pkexec and friends, framed like the other popups. If quickshell is
  # not running, pkexec in a terminal (e.g. land) falls back to a text prompt.

  environment.variables.EDITOR = "emacs -nw";

  environment.systemPackages = with pkgs; [
    libnotify       # notify-send, for script notifications (mako shows them)
    (callPackage ./pkgs/anthropic-cli.nix { })   # ant: the Claude API from the shell, `ant auth login`
    btop
    nvtopPackages.intel
    fbcat grim      # fbcat provides fbgrab (console screenshots)
    file            # identify file types
    bc              # command-line calculator
    tofi
    yazi
    wl-clipboard
    cliphist        # clipboard history: the kill ring behind Super+Y (~/dotfiles/bin/kill-ring)
    git
    gh
    rclone            # Google Drive (gdrive: remote)
    google-chrome     # for Claude in Chrome: Claude Code drives the browser (Gemini covers; I press Generate)
    vim
    iw
    framework-tool  # framework_tool: EC queries, e.g. --privacy for mic/camera switch state
    # ectool: raw Framework EC commands (gpioget mic_sw, cam_en). nixpkgs pins
    # an April 2024 snapshot; track upstream for newer boards.
    (fw-ectool.overrideAttrs (old: {
      version = "0.0.2-unstable-2026-06-05";
      src = fetchFromGitLab {
        domain = "gitlab.howett.net";
        owner = "DHowett";
        repo = "ectool";
        rev = "38f92b1f2773c30c0d911453051619c0a07773d3";
        hash = "sha256-FTW770CEos8PvTrhmYZrX8cCg9vNCLL0DP/k24LR1QA=";
      };
      postPatch = "";  # upstream already raised cmake_minimum_required
    }))
    mako hyprlock hypridle hyprshot hyprpaper wpaperd pavucontrol
    hyprsunset hyprpicker blueman
    ((emacsPackagesFor emacs-pgtk).emacsWithPackages (p: [
      p.solarized-theme   # GUI Emacs follows the light/dark switch (see ~/.emacs.d/init.el)
      p.nix-mode          # colours and indents .nix files
    ]))
    quickshell
    kitty
    pkgs.claude-code
    rofi
    brightnessctl
    waybar
    tuigreet
    # node and npm come from programs.npm. firebase and gcloud are clients of one shared
    # backend (kosha's Firestore, the Hosting sites), so one version for the machine,
    # not a pin per project; project devShells carry only what shapes their output.
    firebase-tools
    google-cloud-sdk
  ];

  # Icons only: fontconfig falls back to it for Nerd Font glyphs, so the bar,
  # kitty and the power menu can use icons without changing typeface.
  fonts.packages = with pkgs; [ nerd-fonts.symbols-only ];

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # Boot menu: keep only the 10 newest generations, and use the firmware's lowest-resolution
  # text mode (80x25) so the menu text is as large as it gets.
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.systemd-boot.consoleMode = "0";

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;
  boot.initrd.kernelModules = [ "xe" "i915" ];

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    # Intel's compute runtime (OpenCL and Level Zero for the GPU): lets
    # OpenVINO run on the Arc B390, for comparing GPU with NPU and CPU.
    # intel-media-driver: the VA-API driver (iHD). Hardware H.264 encode for
    # Miracast (GNOME Network Displays picks vah264enc over CPU x264enc) and
    # hardware video decode for browsers and players. vainfo showed no driver
    # before (2026-12-01); with it, H.264 High encode on the B390.
    extraPackages = [ pkgs.intel-compute-runtime pkgs.intel-media-driver ];
  };

  hardware.enableRedistributableFirmware = true;

  # networking.hostName = "nixos"; # Define your hostname.
  networking.hostName = "hadron";

  # Configure network connections interactively with nmcli or nmtui.
  networking.networkmanager.enable = true;
  # Log why a connection fails, not just that it did: INFO overall, and the
  # DHCP and IPv4 address steps in detail (they only log on lease events, so
  # this stays small). Added after a Wi-Fi roam lost its address on
  # 2026-10-10 and the WARN-level log couldn't say why.
  networking.networkmanager.logLevel = "INFO";
  networking.networkmanager.settings.logging.domains = "DEFAULT,DHCP4:DEBUG,DHCP6:DEBUG,IP4:DEBUG";
  #networking.wireless.enable = false;

  # Set your time zone.
  # time.timeZone = "Europe/Amsterdam";

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Select internationalisation properties.
  # i18n.defaultLocale = "en_US.UTF-8";
  # console = {
  #   font = "Lat2-Terminus16";
  #   keyMap = "us";
  #   useXkbConfig = true; # use xkb.options in tty.
  # };

  # Enable the X11 windowing system.
  services.xserver.enable = true;

  services.displayManager.gdm.enable = false;

  services.greetd = {
    enable = true;
    settings = {
      default_session = {
        command = "${pkgs.tuigreet}/bin/tuigreet --time --remember --asterisks --cmd '${pkgs.uwsm}/bin/uwsm start hyprland.desktop'";
        user = "greeter";
      };
    };
  };

  security.pam.services.greetd.enableGnomeKeyring = true;

  systemd.services.greetd.serviceConfig = {
    Type = "idle";
    StandardInput = "tty";
    StandardOutput = "tty";
    StandardError = "tty";
    TTYReset = true;
    TTYVHangup = true;
    TTYVDisallocate = true;
  };

  services.desktopManager.gnome.enable = true;

  # Chrome policy (applies to google-chrome too): force-install the Claude extension from the
  # Web Store. `claude --chrome` (or /chrome) then writes its native-messaging host into
  # ~/.config/google-chrome/NativeMessagingHosts/; rerun /chrome if it breaks after an update.
  programs.chromium = {
    enable = true;
    extensions = [ "fcoeoabgfenejglbffodgkkbkcdhcgfn" ];  # Claude (Anthropic)
  };

  nixpkgs.config.allowUnfree = true;
  services.fwupd.enable = true;

  time.timeZone = "America/Los_Angeles";

  # Text consoles (and the boot unlock prompt) use the same Japanese layout as the desktop.
  console.useXkbConfig = true;

  services.xserver.xkb = {
    layout = "jp";
    model = "jp106";
    options = "ctrl:nocaps"; # Caps Lock (英数) as an extra Ctrl, as in Hyprland
    variant = "";
  };

  # Keychron K2 Pro over USB-C or Bluetooth (3434:0223 on both). Its side switch stays
  # on Mac for the Mac, ChromeOS and Android, so its top row sends Mac media keys; here they become
  # F1-F12 (Fn+F still gives F-keys) and the Super+F binds work without Fn. Done in
  # the kernel keymap because the brightness/volume keys come from an interface
  # Hyprland treats as a mouse. F5/F6 are keyboard-backlight keys that never leave
  # the keyboard. US layout for it: ~/dotfiles/hypr/keychron-k2-pro.xkb.
  # After a switch, unplug and replug the keyboard, or reconnect it.
  services.udev.extraHwdb = ''
    evdev:input:b0003v3434p0223*
    evdev:input:b0005v3434p0223*
     KEYBOARD_KEY_c0070=f1
     KEYBOARD_KEY_c006f=f2
     KEYBOARD_KEY_c029f=f3
     KEYBOARD_KEY_c02a2=f4
     KEYBOARD_KEY_c00b6=f7
     KEYBOARD_KEY_c00cd=f8
     KEYBOARD_KEY_c00b5=f9
     KEYBOARD_KEY_c00e2=f10
     KEYBOARD_KEY_c00ea=f11
     KEYBOARD_KEY_c00e9=f12

    # Keychron Q11 Ultra 8K (3434:12b0), also in Mac mode: the same top row, but only
    # F1-F9. Its knobs send the F10-F12 codes (mute, volume down/up), so those stay
    # volume and Super+Fn+F11/F12 opens suchi. Assumed to send the K2's Mac codes.
    # The Q11 by cable or Bluetooth, and through its white Ultra-Link 8K receiver (d028).
    evdev:input:b0003v3434p12B0*
    evdev:input:b0005v3434p12B0*
    evdev:input:b0003v3434pD028*
     KEYBOARD_KEY_c0070=f1
     KEYBOARD_KEY_c006f=f2
     KEYBOARD_KEY_c029f=f3
     KEYBOARD_KEY_c02a2=f4
     KEYBOARD_KEY_c00b6=f7
     KEYBOARD_KEY_c00cd=f8
     KEYBOARD_KEY_c00b5=f9
  '';

  i18n.inputMethod = {
     enable = true;
     type = "fcitx5";
     fcitx5.waylandFrontend = true;
     fcitx5.addons = with pkgs; [
       fcitx5-anthy
       #fcitx5-configtool
       fcitx5-gtk
     ];
  };

  # Configure keymap in X11
  # services.xserver.xkb.layout = "us";
  # services.xserver.xkb.options = "eurosign:e,caps:escape";

  # Enable CUPS to print documents.
  # Let the video group (amj is in it) set screen and keyboard brightness directly, so
  # hypridle's dimming and the keyboard-light fade work from a background service.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="leds", KERNEL=="chromeos::kbd_backlight", RUN+="${pkgs.coreutils}/bin/chgrp video /sys/class/leds/%k/brightness", RUN+="${pkgs.coreutils}/bin/chmod g+w /sys/class/leds/%k/brightness"
  '';

  # Keychron Launcher (launcher.keychron.com, Chrome WebHID) reads and remaps Keychron
  # keyboards and mice through hidraw. uaccess gives the logged-in user access, for
  # vendor 3434 only: the Q11 and K2 by cable, the Nape Pro through its Link dongle.
  # Its own file, numbered before 73-seat-late.rules: that is where uaccess becomes
  # an ACL, so the tag set in extraRules (99-local.rules) arrives too late.
  services.udev.packages = [
    pkgs.brightnessctl   # backlight -> video group (see above)
    (pkgs.writeTextDir "lib/udev/rules.d/70-keychron-launcher.rules" ''
      KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="3434", MODE="0660", TAG+="uaccess"
    '')
  ];

  # GNOME's gcr-ssh-agent already runs (and holds the git signing key once unlocked at
  # login); point every session at it so signed commits work without a prompt.
  environment.extraInit = ''
    if [ -z "$SSH_AUTH_SOCK" ] && [ -n "$XDG_RUNTIME_DIR" ]; then
      export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/gcr/ssh"
    fi
  '';

  services.printing.enable = true;
  # mDNS so CUPS can resolve the printer's .local name if DHCP moves it.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    # Answer to hadron.local on the home network (the Deck finds khel's server by name).
    publish = {
      enable = true;
      addresses = true;
    };
  };
  # HP LaserJet Pro M118dw on the LAN, driverless (IPP Everywhere). By its advertised service name
  # (DNS-SD), which CUPS resolves through avahi itself, so the printer's address may move freely.
  # 2026-11-23 it was by address (.21), because mDNS didn't cross from the wired printer to Wi-Fi.
  # 2026-11-29 the address moved (.21 -> .15, while it was unplugged) and .21 went to another device,
  # and mDNS did cross, once a mesh unit causing a loop was unplugged. The Deco can't take a DHCP
  # reservation (no admin login). If printing stops: `avahi-browse -rt _ipp._tcp` shows whether the
  # name is seen; if not, give the printer a fixed address on its own web page and use ipp://ADDR/ipp/print.
  hardware.printers = {
    ensurePrinters = [{
      name = "HP_M118dw";
      location = "Home";
      deviceUri = "dnssd://HP%20LaserJet%20Pro%20M118dw%20(52C2C4)._ipp._tcp.local/";
      model = "everywhere";
      ppdOptions = {
        PageSize = "A4";
        Duplex = "None";
      };
    }];
    ensureDefaultPrinter = "HP_M118dw";
  };
  # Away from home, or with the printer off, the name above does not resolve. NixOS adds
  # the printer in CUPS's post-start step, under `set -e`, so that one failed `lpadmin`
  # failed CUPS itself, and systemd restarted it 100 ms later, for as long as the printer
  # stayed out of sight. On 2026-12-21 that was 130 restarts in 20 minutes. This turns
  # `set -e` off for the step. A missing printer is logged once per start and CUPS stays up.
  # The printer is added the next time CUPS starts with it in sight.
  systemd.services.cups.postStart = lib.mkBefore ''
    set +e
  '';

  # Enable sound.
  # services.pulseaudio.enable = true;
  # OR
  # services.pipewire = {
  #   enable = true;
  #   pulse.enable = true;
  # };

  # Enable touchpad support (enabled default in most desktopManager).
  # services.libinput.enable = true;

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.amj = {
    isNormalUser = true;
    uid = 1000;
    description = "Aaron";
    extraGroups = [ "wheel" "networkmanager" "video" ]; # video: /dev/fb0 for hud --fb
  };

  # users.users.alice = {
  #   isNormalUser = true;
  #   extraGroups = [ "wheel" ]; # Enable ‘sudo’ for the user.
  #   packages = with pkgs; [
  #     tree
  #   ];
  # };

  # programs.firefox.enable = true;

  # List packages installed in system profile.
  # You can use https://search.nixos.org/ to find more packages (and options).
  # environment.systemPackages = with pkgs; [
  #   vim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
  #   wget
  # ];

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  # services.openssh.enable = true;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # Copy the NixOS configuration file and link it from the resulting system
  # (/run/current-system/configuration.nix). This is useful in case you
  # accidentally delete configuration.nix.
  # system.copySystemConfiguration = true;

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  #
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  #
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "26.05"; # Did you read the comment?

}
