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
{ pkgs, ... }:

{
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
