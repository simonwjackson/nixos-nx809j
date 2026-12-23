# Test for nx809j-wifi-mac-reapply.sh on a fake sysfs.
# Usage: bash nx809j-wifi-mac-reapply-test.sh <path to the script>
set -euo pipefail
script=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

export NX809J_SYSFS_NET=$tmp/net
export NX809J_WLAN_LINK=$tmp/10-nx809j-wlan-mac.link
export UDEVADM=$tmp/udevadm
calls=$tmp/calls
printf '#!/bin/sh\necho "$@" >> %s\n' "$calls" > "$UDEVADM"
chmod +x "$UDEVADM"

# dev <name> <driver> <address> <flags>
dev() {
  mkdir -p "$tmp/drivers/$2" "$NX809J_SYSFS_NET/$1/device"
  ln -sfn "$tmp/drivers/$2" "$NX809J_SYSFS_NET/$1/device/driver"
  echo "$3" > "$NX809J_SYSFS_NET/$1/address"
  echo "$4" > "$NX809J_SYSFS_NET/$1/flags"
}
run() { : > "$calls"; bash "$script"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

real=dc:f0:90:f7:0d:70

# No .link file (no usable MAC in persist): nothing to do.
dev wlan0 ath12k_wifi7_pci 00:03:7f:12:99:5c 0x1002
run
[ ! -s "$calls" ] || fail "triggered without a .link file"

printf '[Match]\nDriver=ath12k_wifi7_pci\n\n[Link]\nMACAddress=%s\n' "$real" > "$NX809J_WLAN_LINK"

# The device came first and is down: add it again.
run
grep -qx -- "trigger --action=add --settle $NX809J_SYSFS_NET/wlan0" "$calls" ||
  fail "did not re-add a down device with the placeholder address"

# The device already has the address: nothing to do.
echo "$real" > "$NX809J_SYSFS_NET/wlan0/address"
run
[ ! -s "$calls" ] || fail "re-added a device that already has the address"

# The device is up (a switch while connected): leave it alone.
echo 00:03:7f:12:99:5c > "$NX809J_SYSFS_NET/wlan0/address"
echo 0x1003 > "$NX809J_SYSFS_NET/wlan0/flags"
run
[ ! -s "$calls" ] || fail "re-added an up device"

# Another driver's device: leave it alone.
rm -rf "$NX809J_SYSFS_NET/wlan0"
dev usb0 rndis_host 02:7a:b6:00:00:11 0x1002
run
[ ! -s "$calls" ] || fail "re-added a device of another driver"

echo "nx809j-wifi-mac-reapply: all cases pass"
