# Write the recovery_a boot image of one NixOS system on linux-perpetua
# (docs/perpetua.md): an Android boot image, header version 4, with the
# system's kernel and the command line that names the system, and the
# unsigned AVB hash footer ABL wants on the 100 MiB recovery_a.
#
# Usage: nx809j-perpetua-image <toplevel> <output>
#
# Perpetua's FDT handoff drops ABL's command line apart from the words its
# tree keeps (init=/nix/store/, systemd., nixos.): only those of the
# system's kernel-params go in. The image is the same for the same system
# (fixed salt), so the installer writes recovery_a only when it changes.
set -euo pipefail

top=${1:?usage: nx809j-perpetua-image <toplevel> <output>}
out=${2:?usage: nx809j-perpetua-image <toplevel> <output>}
partition_size=104857600

die() { echo "nx809j-perpetua-image: $*" >&2; exit 1; }
[ -e "$top/init" ] || die "$top is not a NixOS system"
kernel=$(readlink -f "$top/kernel")
[ "$(dd if="$kernel" bs=1 skip=56 count=4 status=none)" = "$(printf 'ARM\x64')" ] ||
	die "$kernel is not an arm64 Image"
grep -q perpetua <<<"$kernel" || die "$kernel is not a Perpetua kernel"

cmdline="init=$top/init"
if [ -e "$top/kernel-params" ]; then
	for word in $(<"$top/kernel-params"); do
		case $word in systemd.* | nixos.*) cmdline="$cmdline $word" ;; esac
	done
fi
[ "${#cmdline}" -lt 1536 ] || die "command line is ${#cmdline} bytes, the header holds 1536"

tmp=$(mktemp "$out.XXXXXX")
trap 'rm -f "$tmp"' EXIT
mkbootimg --header_version 4 --kernel "$kernel" --cmdline "$cmdline" \
	--os_version 16.0.0 --os_patch_level 2026-08 -o "$tmp"
avbtool add_hash_footer --image "$tmp" --partition_name recovery \
	--partition_size "$partition_size" --algorithm NONE \
	--salt 6e783830396a2d70657270657475612d7265636f766572792d61 \
	--prop com.android.build.boot.os_version:16 \
	--prop com.android.build.boot.security_patch:2026-08-01
[ "$(stat -c %s "$tmp")" = "$partition_size" ] || die "image is not $partition_size bytes"
[ "$(head -c 8 "$tmp")" = "ANDROID!" ] || die "no boot image header"
mv "$tmp" "$out"
trap - EXIT
