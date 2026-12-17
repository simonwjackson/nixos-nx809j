# Install the ABL boot's parts (docs/boot-chain.md, "The ABL boot"): the
# second half of the boot.loader installHook (../modules/abl-boot.nix),
# after nx809j-esp-install.
#
# Writes, each only when it differs from what the system wants:
#   recovery_a                Mu-Silicium without TzDxe (NX809J_MU_RECOVERY;
#                             unset with via = "mu": not touched). The first
#                             write keeps the partition's previous contents
#                             in /var/lib/nx809j-abl/recovery_a.before.img.
#                             Read back and compared after every write.
#   ESP /boot.efi{,.gm2p,.tzmap}  the ABL copy that loads recovery_a
#   ESP /canoe.cfg            the entries of NX809J_CANOE_ROOT/canoe.cfg. The
#                             `default` line on the ESP stays when the new
#                             file has that entry (nx809j-boot-default sets
#                             it); the old file becomes canoe.cfg.prev.
# Never: boot_a.efi, misc, efisp, abl, persist or any other partition.
#
# With bootChain.via = "perpetua-abl" (docs/perpetua.md), recovery_a gets
# the boot image of the system being installed ($1) instead of Mu:
# NX809J_PERPETUA_IMAGE names nx809j-perpetua-image, which writes it.
set -euo pipefail

esp=${NX809J_ESP:-/boot}
root=${NX809J_CANOE_ROOT:?}
image=${NX809J_MU_RECOVERY:-}
state=${NX809J_ABL_STATE:-/var/lib/nx809j-abl}
what="Mu-Silicium (without TzDxe)"

die() { echo "nx809j-abl-install: $*" >&2; exit 1; }
say() { echo "nx809j-abl-install: $*"; }

if [ -n "${NX809J_PERPETUA_IMAGE:-}" ]; then
	top=${1:?usage: nx809j-abl-install <toplevel>}
	mkdir -p "$state"
	chmod 0700 "$state"
	image=$state/recovery_a.perpetua.img
	"$NX809J_PERPETUA_IMAGE" "$top" "$image"
	what="Perpetua for $top"
fi

[ "${NX809J_ESP_TEST:-}" = 1 ] || mountpoint -q "$esp" || die "$esp is not mounted (the esp partition)"
[ -e "$esp/EFI/BOOT/BOOTAA64.EFI" ] && [ -e "$esp/canoe.cfg" ] ||
	die "$esp does not hold the NX809J boot chain; refusing to write it"

# --- recovery_a --------------------------------------------------------------
if [ -n "$image" ]; then
	# Exactly one partition named recovery_a, of exactly the image's size.
	mapfile -t parts < <(lsblk -rno NAME,PARTLABEL | awk '$2 == "recovery_a" { print $1 }')
	[ "${#parts[@]}" = 1 ] || die "expected one recovery_a partition, found ${#parts[@]}"
	dev=/dev/${parts[0]}
	size=$(blockdev --getsize64 "$dev")
	[ "$size" = "$(stat -c %s "$image")" ] || die "$dev is $size bytes, the image $(stat -c %s "$image")"
	want=$(sha256sum <"$image" | cut -c1-64)
	have=$(sha256sum <"$dev" | cut -c1-64)
	if [ "$want" != "$have" ]; then
		mkdir -p "$state"
		chmod 0700 "$state"
		if [ ! -e "$state/recovery_a.before.img" ]; then
			dd if="$dev" of="$state/recovery_a.before.new" bs=4M status=none
			[ "$(sha256sum <"$state/recovery_a.before.new" | cut -c1-64)" = "$have" ] ||
				die "could not save $dev before writing it"
			echo "$have  recovery_a.before.img" >"$state/recovery_a.before.sha256"
			mv "$state/recovery_a.before.new" "$state/recovery_a.before.img"
			sync -f "$state/recovery_a.before.img"
			say "saved recovery_a ($have) in $state/recovery_a.before.img"
		fi
		say "writing $what to $dev"
		dd if="$image" of="$dev" bs=4M conv=fsync status=none
		blockdev --flushbufs "$dev"
		echo 3 >/proc/sys/vm/drop_caches
		back=$(sha256sum <"$dev" | cut -c1-64)
		[ "$back" = "$want" ] || die "recovery_a reads back $back, not $want"
		say "recovery_a now holds $want"
	fi
fi

# --- ESP ---------------------------------------------------------------------
put() { # put <source> <name on the ESP>
	cmp -s "$1" "$esp/$2" && return 0
	cp "$1" "$esp/$2.new"
	sync "$esp/$2.new"
	mv "$esp/$2.new" "$esp/$2"
	say "wrote $2"
}

for f in boot.efi.gm2p boot.efi.tzmap boot.efi; do
	[ -e "$root/$f" ] && put "$root/$f" "$f"
done

# canoe.cfg: the system's entries, the ESP's default when it still exists.
current=$(sed -n 's/^default //p' "$esp/canoe.cfg")
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
if [ -n "$current" ] && grep -qx "entry $current" "$root/canoe.cfg"; then
	sed "s/^default .*/default $current/" "$root/canoe.cfg" >"$tmp"
else
	cp "$root/canoe.cfg" "$tmp"
fi
grep -q "^default " "$tmp" || die "the new canoe.cfg has no default"
if ! cmp -s "$tmp" "$esp/canoe.cfg"; then
	cp "$esp/canoe.cfg" "$esp/canoe.cfg.prev"
	sync -f "$esp/canoe.cfg.prev"
	put "$tmp" canoe.cfg
fi
sync
say "canoe.cfg default: $(sed -n 's/^default //p' "$esp/canoe.cfg")"
