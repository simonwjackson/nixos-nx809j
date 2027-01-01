# The phone's USB gadget: RNDIS network + ACM serial (../modules/usb-gadget.nix).
# It writes no usb_role: on the NX809J pmic-glink/UCSI switches the
# controller between device and host mode on its own (port README.md,
# "USB-C data roles"), so forcing the device role would fight it.
G=/sys/kernel/config/usb_gadget/nx809j
modprobe libcomposite 2>/dev/null || true

# Serialize the missing-directory case too. Take locks in parent -> gadget
# order only. FD 9 stays open through bind or the already-bound return.
lock() {
  flock -x -w 30 "$1" || { echo "another USB gadget writer holds the $2 lock" >&2; exit 1; }
}
exec 8<"${G%/*}"
lock 8 parent
lock_gadget() {
  exec 9<"$G"
  lock 9 gadget
  [ "$G" -ef /proc/self/fd/9 ] || { echo "gadget replaced" >&2; exit 1; }
  exec 8<&-
}

create=false
if [ -d "$G" ]; then
  lock_gadget
  if [ -e "$G/UDC" ] && [ -n "$(cat "$G/UDC")" ]; then
    echo "gadget already bound to $(cat "$G/UDC")"
    exit 0
  fi
else
  create=true
fi

# The Kaanapali dwc3 controller. It can appear late: dwc3 waits for its PHYs.
UDC=""
for _ in $(seq 1 100); do
  for u in /sys/class/udc/*; do
    [ -e "$u" ] && UDC=${u##*/}
  done
  [ -n "$UDC" ] && break
  sleep 0.2
done
[ -n "$UDC" ] || { echo "no UDC appeared" >&2; exit 1; }

if [ "$create" = true ]; then
  mkdir "$G"
  lock_gadget
fi
cd "$G"
# Linux Foundation multifunction composite gadget IDs. Bump idProduct
# when the function set changes: Windows caches descriptors per VID:PID.
echo 0x1d6b > idVendor
echo 0x0104 > idProduct
echo 0x0100 > bcdDevice
echo 0x0200 > bcdUSB
# IAD, so Windows accepts the composite device.
echo 0xEF > bDeviceClass
echo 0x02 > bDeviceSubClass
echo 0x01 > bDeviceProtocol

mkdir -p strings/0x409
cat /proc/sys/kernel/hostname > strings/0x409/serialnumber
echo Nubia > strings/0x409/manufacturer
echo "RedMagic 11 Pro NixOS" > strings/0x409/product

# Microsoft OS descriptors: Windows binds its in-box RNDIS driver.
echo 1 > os_desc/use
echo 0xcd > os_desc/b_vendor_code
echo MSFT100 > os_desc/qw_sign

mkdir -p functions/rndis.usb0
# Locally administered, fixed, so the host keeps one interface name.
echo 02:7a:b6:00:00:11 > functions/rndis.usb0/dev_addr
echo 02:7a:b6:00:00:12 > functions/rndis.usb0/host_addr
echo RNDIS > functions/rndis.usb0/os_desc/interface.rndis/compatible_id
echo 5162001 > functions/rndis.usb0/os_desc/interface.rndis/sub_compatible_id

mkdir -p functions/acm.GS0

mkdir -p configs/c.1/strings/0x409
echo "RNDIS + ACM" > configs/c.1/strings/0x409/configuration
echo 250 > configs/c.1/MaxPower
# The MS OS descriptors name the configuration: the link lives in os_desc.
[ -e os_desc/c.1 ] || ln -s configs/c.1 os_desc
[ -e configs/c.1/rndis.usb0 ] || ln -s functions/rndis.usb0 configs/c.1/
[ -e configs/c.1/acm.GS0 ] || ln -s functions/acm.GS0 configs/c.1/

echo "$UDC" > UDC
echo "gadget bound to $UDC"
