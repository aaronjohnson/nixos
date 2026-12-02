# wifi-direct: let wpa_supplicant's Wi-Fi Direct (P2P) signals reach NetworkManager,
# so Miracast senders such as GNOME Network Displays can find TVs.
#
# Since NixOS 26.05 wpa_supplicant runs as the unprivileged user `wpa_supplicant`
# (networking.wireless.enableHardening, default on). NetworkManager's D-Bus policy
# denies everything sent to org.freedesktop.NetworkManager by non-root senders except
# a short list of interfaces. org.freedesktop.DBus.Properties is on that list, so
# property updates (the Wi-Fi state) still arrive. fi.w1.wpa_supplicant1.Interface.P2PDevice
# is not, so the bus silently drops DeviceFound and friends: wpa_supplicant finds the
# TV, NetworkManager never hears of it, and its P2P peer list stays empty.
#
# This allows signals only (no method calls) from the wpa_supplicant user to
# NetworkManager. Found 2026-12-01 with the Samsung Q60; evidence and the scripts
# that traced it: ~/tizen/ops/miracast-findings.md.
# Check: nmcli shows peers after a search, e.g. ~/tizen/ops/nm-p2p-radio-test.sh.
#
# Second gap, found the same night once peers showed up: connecting to the TV makes
# wpa_supplicant create a P2P group interface (p2p-wlp0s20f3-0, DEVTYPE wlan). The
# wpa_supplicant module's udev rule (99-local.rules) runs
# `systemctl try-restart wpa_supplicant.service` whenever a wlan device is added or
# removed, so the restart killed the connection in progress and dropped the Wi-Fi
# with it (phone-fallback then tethered to the Pixel). With NetworkManager the
# restart is never needed: NM hands wpa_supplicant its interfaces over D-Bus.
# 99-wifi-direct.rules sorts after 99-local.rules and replaces RUN with a no-op for p2p-*
# interfaces only, so the main Wi-Fi card still gets the module's behaviour.
#
# Third gap: with the group up (laptop as group owner, 10.42.0.1 on p2p-wlp0s20-0),
# the firewall dropped the TV's DHCP broadcasts (refused broadcasts aren't logged), so
# NetworkManager's dnsmasq never answered, the TV had no address, and it never reached
# GNOME Network Displays' RTSP listener on TCP 7236. Opened on Wi-Fi Direct group
# interfaces only ("p2p-+" is iptables' wildcard): DHCP 67, DNS 53, Miracast RTSP 7236.
{ pkgs, ... }:

{
  # The Miracast sender itself: pick the TV, then the screen in Hyprland's share picker.
  environment.systemPackages = [ pkgs.gnome-network-displays ];

  networking.firewall.interfaces."p2p-+" = {
    allowedUDPPorts = [ 67 53 ];
    allowedTCPPorts = [ 53 7236 ];
  };

  # RUN= (assign, not +=) replaces the queued restart; udev rejects an empty value, so a no-op.
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/99-wifi-direct.rules" ''
      # Don't restart wpa_supplicant for its own Wi-Fi Direct group interfaces (see wifi-direct.nix).
      ACTION=="add|remove", SUBSYSTEM=="net", ENV{DEVTYPE}=="wlan", KERNEL=="p2p-*", RUN="${pkgs.coreutils}/bin/true"
    '')
  ];

  services.dbus.packages = [
    (pkgs.writeTextDir "share/dbus-1/system.d/wpa_supplicant-signals-to-networkmanager.conf" ''
      <!DOCTYPE busconfig PUBLIC
       "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
       "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
      <busconfig>
        <policy user="wpa_supplicant">
          <allow send_destination="org.freedesktop.NetworkManager" send_type="signal"/>
        </policy>
      </busconfig>
    '')
  ];
}
