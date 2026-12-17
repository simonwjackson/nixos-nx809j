# Restart into Android once (the ABL boot, docs/boot-chain.md). A plain
# reboot comes back to Linux (nx809j-canoe-once.service); this clears a
# pending Canoe boot-once record from misc, leaves /run/nx809j/reboot-android
# so that service stands down, and arms "canoe-once:android-a" instead.
# Any other pending command (boot-recovery, ...) is left alone and nothing
# reboots. From the port's nx809j-reboot-android.
set -eu
[ "$(id -u)" = 0 ] || exec sudo -n "$0" "$@"
f=$(grep -l '^PARTNAME=misc$' /sys/class/block/*/uevent | head -n 1)
[ -n "$f" ] || { echo "no misc partition" >&2; exit 1; }
dev=/dev/$(sed -n 's/^DEVNAME=//p' "$f")
cmd=$(head -c 32 "$dev" | tr -d '\000')
case $cmd in
'' | bootonce-bootloader | canoe-once:*) ;;
*) echo "misc already holds \"$cmd\", not touching it" >&2; exit 1 ;;
esac
mkdir -p /run/nx809j
: >/run/nx809j/reboot-android
printf 'canoe-once:android-a' | dd of="$dev" bs=32 count=1 conv=sync,notrunc,fsync status=none
[ "$(head -c 32 "$dev" | tr -d '\000')" = canoe-once:android-a ]
exec systemctl reboot
