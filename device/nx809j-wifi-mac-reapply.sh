# Run after nx809j-wifi-mac. ath12k's net device can appear before that
# service has written its .link file: both land about 18.5-19.5 s into
# boot, in either order. udev applies a .link file only when it adds a
# device, so a device that came first kept the chip's 00:03:7f placeholder
# address. Add such a device again while it is still down, so udev
# applies the file. An up device cannot change its address: leave it.
#
# The test (../flake.nix, checks.wifi-mac-reapply) sets these.
net=${NX809J_SYSFS_NET:-/sys/class/net}
link=${NX809J_WLAN_LINK:-/run/systemd/network/10-nx809j-wlan-mac.link}
driver=${NX809J_WLAN_DRIVER:-ath12k_wifi7_pci}
udevadm=${UDEVADM:-udevadm}

[ -e "$link" ] || exit 0
mac=$(sed -n 's/^MACAddress=//p' "$link")
[ -n "$mac" ] || exit 0

for dev in "$net"/*; do
  [ -e "$dev/device/driver" ] || continue
  [ "$(basename "$(readlink -f "$dev/device/driver")")" = "$driver" ] || continue
  [ "$(cat "$dev/address")" = "$mac" ] && continue
  # IFF_UP is bit 0 of the flags.
  [ $(($(cat "$dev/flags") & 1)) -eq 0 ] || continue
  echo "${dev##*/} came before the .link file; adding it again for $mac"
  "$udevadm" trigger --action=add --settle "$dev"
done
