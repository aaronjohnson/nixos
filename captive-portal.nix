# captive-portal: sign in to a Wi-Fi login page (planes, hotels, cafes) even
# while another link carries the traffic.
#
# `captive-browser` opens a throwaway Chrome window whose only way out is a
# SOCKS5 proxy pinned to the Wi-Fi card (SO_BINDTODEVICE, unprivileged since
# Linux 5.7) and the Wi-Fi's own DHCP DNS server. The login page loads over
# that Wi-Fi even with the Bluetooth tether up as the default route, so the
# tether keeps us online while we sign in, and phone-fallback hands back on
# its own once the Wi-Fi reports full internet.
#
# Run it: `uplink portal`, the bar's Wi-Fi menu ("sign in"), or the
# "Captive Portal Browser" launcher entry. Close the window when done.
#
# Added 2026-12-20 on a flight: the plane's login page redirected, but the
# browser's traffic went out over the tether, so the page never loaded until
# the tether was dropped by hand.
{ ... }:

let
  wifi = "wlp0s20f3";
in
{
  programs.captive-browser = {
    enable = true;
    interface = wifi;
    # The Chrome already installed (google-chrome in configuration.nix), not the
    # module's default Chromium: no big download on a slow plane connection.
    # A separate profile in incognito, so it runs beside the normal Chrome and
    # keeps nothing. Plain-HTTP start page: a portal can only hijack HTTP.
    browser = builtins.concatStringsSep " " [
      ''env XDG_CONFIG_HOME="$PREV_CONFIG_HOME"''
      "google-chrome-stable"
      ''--user-data-dir="''${XDG_DATA_HOME:-$HOME/.local/share}/chrome-captive"''
      ''--proxy-server="socks5://$PROXY"''
      ''--proxy-bypass-list="<-loopback>"''
      "--no-first-run"
      "--no-default-browser-check"
      "--new-window"
      "--incognito"
      "--disable-extensions"
      "--disable-sync"
      "--disable-background-networking"
      "--disable-component-update"
      "http://neverssl.com/"
    ];
  };
}
