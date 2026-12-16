# Put the phone's own files into the local Nix store by hash, keep each with
# an indirect GC root, and print the settings that name them. Reads the
# files only; never touches a phone.
#
# Usage: nx809j-stage-phone-files KEY=FILE...
#   KEY is uefi_a, abl, vbmeta_a, gpt_txt or firmware (the firmware tarball).
# Example:
#   nx809j-stage-phone-files uefi_a=dump/uefi_a.img abl=abl_a.img \
#     vbmeta_a=dump/vbmeta_a.img gpt_txt=gpt.txt
set -euo pipefail

[ $# -gt 0 ] || { echo "usage: nx809j-stage-phone-files KEY=FILE... (KEY: uefi_a abl vbmeta_a gpt_txt firmware)" >&2; exit 2; }
roots=${XDG_STATE_HOME:-$HOME/.local/state}/nx809j/gcroots
mkdir -p "$roots"

for arg in "$@"; do
	key=${arg%%=*}
	file=${arg#*=}
	case $key in
	uefi_a | abl | vbmeta_a | gpt_txt | firmware) ;;
	*) echo "unknown key: $key" >&2; exit 2 ;;
	esac
	[ -f "$file" ] || { echo "missing: $file" >&2; exit 1; }
	name=$(basename "$file")
	sha=$(sha256sum "$file" | cut -d' ' -f1)
	store=$(nix-store --add-fixed sha256 "$file")
	nix-store --realise "$store" --add-root "$roots/$name" --indirect >/dev/null
	echo "# $file -> $store" >&2
	if [ "$key" = firmware ]; then
		[ "$name" = nx809j-firmware.tar.gz ] || { echo "the firmware tarball must be named nx809j-firmware.tar.gz" >&2; exit 1; }
		echo "hardware.nx809j.firmware.tarballHash = \"$sha\";"
	else
		echo "hardware.nx809j.bootChain.phoneFiles.$key = { name = \"$name\"; sha256 = \"$sha\"; };"
	fi
done
