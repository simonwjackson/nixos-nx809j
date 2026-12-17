# Every reboot comes back to Linux through Canoe's "linux-abl" entry (the
# ABL boot, docs/boot-chain.md), the path on which ABL sets KeyMint up for
# the fingerprint. nx809j-canoe-once.service runs this when reboot.target
# starts. From the port (Reixo0/nx809j-mainline
# device/rootfs/usr/libexec/nx809j-canoe-once).
#
# It writes Canoe's boot-once record "canoe-once:linux-abl" into the first
# 32 bytes of misc (the Android BCB command field; Canoe clears it before it
# boots the entry) only when that field is empty or holds a stale
# "bootonce-bootloader", and never after nx809j-reboot-android asked for
# Android (/run/nx809j/reboot-android). A record already set is left alone.
# Power off is untouched: power on starts canoe.cfg's default. A failed ABL
# boot therefore falls back to the default at the next power on.
set -eu
if [ -e /run/nx809j/reboot-android ]; then
	echo "Android was asked for: misc left alone"
	exit 0
fi
f=$(grep -l '^PARTNAME=misc$' /sys/class/block/*/uevent 2>/dev/null | head -n 1)
[ -n "$f" ] || { echo "no misc partition" >&2; exit 0; }
dev=/dev/$(sed -n 's/^DEVNAME=//p' "$f")
cmd=$(head -c 32 "$dev" | tr -d '\000')
case $cmd in
'' | bootonce-bootloader) ;;
*) echo "misc already holds \"$cmd\": left alone"; exit 0 ;;
esac
printf 'canoe-once:linux-abl' | dd of="$dev" bs=32 count=1 conv=sync,notrunc,fsync status=none
if [ "$(head -c 32 "$dev" | tr -d '\000')" = canoe-once:linux-abl ]; then
	echo "armed canoe-once:linux-abl in $dev"
else
	echo "writing canoe-once:linux-abl to $dev failed" >&2
	exit 1
fi
