# Firmware

The phone needs its own firmware for the DSPs, the modem, Wi-Fi, Bluetooth,
the GPU's zap shader, the speaker tuning and the sensors. These files are
signed for this phone and proprietary. **This flake never ships them.** You
take them from your own phone, pack them into one tarball, and add that
tarball to your Nix store by its hash. The system then builds the firmware
tree from it.

The redistributable parts come from elsewhere: the Adreno 840 microcode from
nixpkgs' `linux-firmware` (mainline does not work with the phone's newer GMU
firmware) and the AudioReach topology, built from source.

## 1. Get the firmware files off the phone

`nx809j-firmware-tarball` reads a directory laid out as the partitions are
when you unpack them. Dump the partitions with EDL or, on a rooted Android,
with `dd` from `/dev/block/by-name/` (the port's `scripts/dump-phone.sh`
does it over adb), then unpack each one:

| Directory | From | What |
| --- | --- | --- |
| `modem/` | `modem_a` (FAT) | `image/*.mdt` and `.bNN`, `modemr.jsn`, `modem_pr/`, `modem_oem/`, `image/peach/` (Wi-Fi) |
| `bluetooth/` | `bluetooth_a` (FAT) | `image/brhbtfw20.mbn`, `image/brhbtnv20.*` |
| `soccp/` | `soccp_a` (FAT) | `image/soccp.mbn`, `image/soccp_dtb.mbn` |
| `dsp/` | `dsp_a` (ext4) | `adsp/` (the audio PD's voice modules), `cdsp/` (the CDSP's FastRPC shells) |
| `vendor/` | `vendor_a` in `super` (erofs) | `firmware/` (`gen80200_zap.mbn`, `vpu40_2v.mbn`, `aw882xx_acf.bin`, `aw9620x_reg_{0,1}.bin`), `etc/sensors/` |

and keep the raw `persist` partition image: the sensors' registry is in it
(`/sensors/registry/registry`). The tool reads it with `debugfs`, read only.

The firmware must match the firmware base the phone runs (REDMAGICOS
11.0.18). Take the files again after an Android firmware update.

## 2. Make the tarball

```sh
nix run github:simonwjackson/nixos-nx809j#firmware-tarball -- \
  <firmware dir> <output dir> <persist.img>
```

It only reads. The archive is reproducible (sorted names, zero times,
`gzip -n`), so the same files always give the same hash. It prints the
sha256.

## 3. Add it to the store and name its hash

```sh
nix run github:simonwjackson/nixos-nx809j#stage-phone-files -- \
  firmware=<output dir>/nx809j-firmware.tar.gz
```

This adds the tarball to the store (`nix-store --add-fixed`), keeps it with
a GC root under `~/.local/state/nx809j/gcroots`, and prints the line for
your configuration:

```nix
hardware.nx809j.firmware.tarballHash = "<sha256>";
```

Stage it on the machine that builds the system. A remote builder gets it
from there.

## Never publish it

The tarball, the `nx809j-device-firmware` package and **every system
closure that holds it** contain proprietary files. Do not push any of them
to a binary cache, and do not `nix copy` them anywhere but your own phone
and builders. The package is `preferLocalBuild` and `allowSubstitutes =
false`, but those flags do not stop a push.

## What it holds

`pkgs/firmware/default.nix` lays the files out as the port's
`scripts/firmware-files.sh` maps them, and squashes the split `.mdt`/`.bNN`
images into single `.mbn` files as the port's `scripts/pack-firmware.py`
does:

| Output | Source |
| --- | --- |
| `lib/firmware/qcom/kaanapali/nubia/nx809j/{gen80200_zap,vpu40_2v}.mbn`, `aw9620x_reg_{0,1}.bin`, `aw88461_acf.bin` | `vendor/firmware` |
| `lib/firmware/qcom/kaanapali/nubia/nx809j/{adsp,adsp_dtb,cdsp,cdsp_dtb,modem,modem_dtb,ipa_fws}.mbn` | `modem/image`, squashed |
| `lib/firmware/qcom/kaanapali/nubia/nx809j/modemr.jsn`, `modem_pr/`, `modem_oem/` | `modem/image` (served to the modem by tqftpserv) |
| `lib/firmware/qcom/kaanapali/nubia/nx809j/{soccp,soccp_dtb}.mbn` | `soccp/image` |
| `lib/firmware/ath12k/PEACH/hw2.0/*` | `modem/image/peach` |
| `lib/firmware/qca/brhbtfw20.mbn`, `brhbtnv20.*` | `bluetooth/image` |
| `share/qcom/kaanapali/Nubia/NX809J-audio/dsp/adsp/*` | `dsp/adsp` |
| `share/qcom/kaanapali/Nubia/NX809J-npu/dsp/cdsp/*` | `dsp/cdsp` |
| `share/qcom/kaanapali/Nubia/NX809J/sensors/` | `vendor/etc/sensors` and `persist` |

Not included: the voice call profile (`voice.bin`). The port builds it from
the phone's ACDB on a PC; calls are not supported here yet.
