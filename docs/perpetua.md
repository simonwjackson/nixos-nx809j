# linux-perpetua on the NX809J

This flake runs NixOS on
[linux-perpetua](https://github.com/denialwm/linux-perpetua), Denial's phone
kernel. This page is the plan and the record of the move from Reixo0's
nx809j-mainline, which stays as the legacy path. Perpetua lists the phone
(`devices/nx809j/`), and Phonewave's `devices/nx809j/README.md` describes how
Denial runs it. Calls, the fingerprint and suspend work there (Phonewave
FEATURES.md, 2026-12-17).

Status: the flake's default since 2026-12-18; asama's since 2026-12-17
(Canoe default `linux-abl`). On asama, Mu and the mainline port stay in
Canoe's menu as the manual fallback: Volume Up at power-on, then **Linux
(Mu)**. `bootChain.armOnReboot` stays off: with `defaultEntry =
"linux-abl"` every boot is Perpetua anyway, and with the default on `linux`
a Perpetua boot is armed by hand, once, with `nx809j-canoe-once`.

## The options

```nix
hardware.nx809j.kernel.source = "perpetua";       # the default; or "nx809j-mainline" (legacy)
hardware.nx809j.bootChain.via = "perpetua-abl";   # follows kernel.source; legacy: "mu" / "abl"
hardware.nx809j.bootChain.defaultEntry = "linux-abl"; # follows via
```

`via = "perpetua-abl"` needs `kernel.source = "perpetua"`, and the other two
ways need `"nx809j-mainline"`. Setting only `kernel.source =
"nx809j-mainline"` gives the legacy boot (`via = "mu"`, default entry
`linux`). The legacy boot chain stays in the flake unchanged.

## How the phone boots Perpetua

Phonewave's phone runs Linux on slot A and Android on slot B. This phone
runs Android on slot A: in `super` only `qti_dynamic_partitions_a` has
extents (the 2026-11-30 backup), and `boot_a` and `init_boot_a` are
Android's. So NixOS does not take `boot_a`. It takes `recovery_a`, which the
fingerprint work already gave to Linux:

```
power on -> XBL -> ABL (abl_a) -> efisp: Canoe
  menu `linux`:         Mu-Silicium -> systemd-boot -> the old kernel (fallback)
  default `linux-abl`:  boot.efi, the phone's ABL that loads
                        recovery_a as its boot image (Canoe mode 2)
                        -> recovery_a: Perpetua's Image, cmdline
                           init=/nix/store/<system>/init
                        -> the kernel swaps ABL's device tree for its own
                           (FDT handoff), mounts PARTLABEL=linux itself
                        -> NixOS stage 2 (no initrd)
```

Perpetua's FDT handoff keeps the built-in tree's `/chosen/bootargs` and
drops ABL's, except the words that `keep-bootargs` names. Its nx809j tree
also boots ABL's ramdisk (`keep-initrd`): `vendor_boot_a` plus
`init_boot_a`, which is Android's here. One kernel patch of this flake
(`pkgs/kernel/perpetua/`) changes the phone's `/chosen`:

- no `keep-initrd`: the kernel ignores ABL's ramdisk;
- `root=PARTLABEL=linux rootfstype=ext4 rootwait` in the built-in bootargs;
- `keep-bootargs = "init=/nix/store/", ...`: the boot image's command line
  names the NixOS system to start.

UFS, SCSI disk, ext4 and GPT partitions are built into Perpetua's
nx809j config, so the kernel mounts the root without modules. NixOS's
stage 2 handles a boot without stage 1: it remounts `/` read-write and
mounts `/proc`, `/sys`, `/dev` and `/run` itself. The system sets
`boot.initrd.enable = false`. The root is not checked with fsck at boot.

The kernel's modules and firmware come from the NixOS system, as before
(`/run/booted-system/kernel-modules`, `/run/current-system/firmware`).
Phonewave's boot tail is not used.

What stays: Canoe in `efisp`, its `linux` entry (Mu-Silicium and systemd-boot
on the ESP) in the menu, and Android on slot A. Nothing on the
phone writes `boot_a`, `init_boot_a`, `vendor_boot`, `super`, `efisp` or
`misc` (apart from Canoe's boot-once record) for this.

## What a switch writes

`switch-to-configuration boot|switch` with `via = "perpetua-abl"` runs
`nx809j-abl-install` with the Perpetua boot image in place of Mu:

| Where | What |
| --- | --- |
| `recovery_a` (100 MiB) | an Android boot image, header version 4: Perpetua's `Image` and the command line `init=<toplevel>/init`, with an unsigned AVB hash footer for `recovery` (`system.build.nx809j.perpetuaBoot`). Written only when it differs, read back and compared. |
| ESP `boot.efi{,.gm2p,.tzmap}`, `canoe.cfg` | as with `via = "abl"` |

The ESP's systemd-boot entry is left alone: it keeps the last system the old
kernel booted, which is the fallback. `nx809j-esp-install` does not run.

## Generations and rollback

`recovery_a` holds one system. Each switch writes the boot image of the
system it switches to. There is no boot menu of generations.

- Roll back from a running phone: `nixos-rebuild switch --rollback` (or
  `/nix/var/nix/profiles/system-N-link/bin/switch-to-configuration boot`),
  then reboot. That rewrites `recovery_a` from generation N.
- The phone does not come up on Perpetua: hold power to restart. A power on
  takes Canoe's default, `linux`, which is the old kernel through Mu. From
  there, switch to an older generation, or write the old image:
  `/nix/var/nix/profiles/system-N-link/` names it.
- The ABL boot itself is broken: Volume Up at power on, **Linux (Mu)**.
- Back to stock `recovery_a`: `dd` the stock copy back from Linux
  (`/var/lib/nx809j-abl/recovery_a.before.img`), or over EDL from
  zao `~/nx809j-edl/before-fingerprint/recovery_a.img`
  (sha256 `68f99be0…`).

Keep the generation the ESP entry boots (the last old-kernel system): a
garbage collection that removes it breaks the fallback.

## Kernel

Perpetua `perpetua/v7.3` (Linux 7.3.7), configured as
`devices/config nx809j` does: arm64 defconfig, `mobile.config`,
`qcom.config`, `kaanapali.config`, `devices/nx809j/kernel.config`, built with
`LLVM=1`. The device tree is built in (`CONFIG_BUILTIN_DTB_NAME`).

This flake's 29 kernel patches against Perpetua:

| Patches | What | On Perpetua |
| --- | --- | --- |
| 0001-0011 | PMIC5 Gen4 ADC, thermistors | not carried: Perpetua's own Gen3/Gen4 ADC driver and thermal zones |
| 0012 | heat policy | not carried: Perpetua's tree has its own skin-temperature policy |
| 0013 | EDID: 60 Hz for the YMK EM160TP-A | carried (applies as is) |
| 0014 | rm692h5 idle exit | not carried: Perpetua's panel driver handles the ambient idle mode itself |
| 0015-0016 | Iris encoder fixes | not carried yet: 0016 does not apply; check encoding |
| 0017 | camera sensors' bus lock | not carried: Perpetua's sensor drivers differ |
| 0018-0020 | msm DP teardown, sink requests, LTTPR | not carried: Perpetua's DP works on Denial's phone; carry if the dock resets |
| 0021 | CDSP | not needed: enabled in Perpetua's tree |
| 0022-0025 | Wi-Fi CESTA after sleep | not carried: Perpetua has no `crm.c`; its own suspend path |
| 0026-0029 | fingerprint (touch FOD, s2idle, qcomtee) | not carried: Perpetua's `tee-fp` and its own touch driver |

## Firmware

The phone's firmware tarball stays the one input. A Perpetua layout adds the
names Perpetua's tree asks for, from the same files:

| Perpetua asks for | From |
| --- | --- |
| `qcom/kaanapali/nubia/nx809j/{adsp,cdsp,modem,ipa_fws}{,_dtb}.mdt` | the squashed `.mbn` (the MDT loader takes the segments from the same file) |
| `qcom/kaanapali/nubia/nx809j/soccp{,_dtb}.mbn` | unchanged |
| `qcom/kaanapali/nubia/nx809j-vendor/*` | `vendor/firmware` (GPU zap, Iris, speaker tuning, shoulder triggers) |
| `qcom/kaanapali/Nubia-NX809J-tplg.bin` | Phonewave's topology m4, built here |
| `qcom/kaanapali/Nubia-NX809J-voice.bin` | Phonewave's voicegen from the stock ACDB (a new phone file) |

## Calls

Phonewave's call path: dmail (already the modem stack here), callaudio in
the user session, the voice profile above, the `Voice Call` UCM verb of
Phonewave's `kaanapali/Nubia-NX809J` profile, and the fastrpc audio-domain
listener that serves Fluence from the DSP partition.

## Test boots

| Date | Result |
| --- | --- |
| 2026-12-17 20:41 | Wi-Fi, Bluetooth, GMU 5.3.39, mobile data, VoLTE registration, GPS fix, Denial without the logind abort. The power key reaches the kernel and Denial on every press, but the panel stayed dark after a "retained" wake (also at boot, where the driver adopts ABL's lit panel). With `retain` off the panel restarts on each wake and lights (0.35 s to the first frame); 0001 and 0003 make that the default. grim works while the screen is on and waits while it is off. An incoming call reached dmail (rings, ends); no Calls app yet. |
| 2026-12-17 17:05 | Boots in about 1 s of kernel time: display, touch, modem and mobile data, ADSP, CDSP, sound card, sensors. Not working: Wi-Fi (ath12k stops without `qdss.cfg`), Bluetooth (asks for the WCN7860 `gngbtfw20.mbn`), the power key (3 presses of many reached the kernel), screencopy (grim hangs). The GMU failed its first start on linux-firmware's 5.3.23. Fixed since: `qdss.cfg`, the gng Bluetooth files and the stock GMU 5.3.39 (firmware tarball of 2026-12-17). Open: the power key, screencopy. |

A reload of `ath12k` on that boot oopsed in mhi/qrtr. After that every
QRTR client (dmail, steinerd, rmtfs, tqftpserv) stayed in the kernel, and
the next shutdown took 7 minutes. Do not unload ath12k on this kernel.

Every reboot of the 17:05 test came back to Perpetua, because
`nx809j-canoe-once` armed `linux-abl` on each reboot. It no longer does
(`armOnReboot`).

## Sleep (open)

On 2026-12-17 a 20 s s2idle (`rtcwake -m mem -s 20`) reset asama four
times out of four: with the fingerprint stack on and off, and with the CPUs'
deep idle state on and off. Sleeps that something woke after 2 to 8 s came
back. The journal ends before the suspend line, so the reset comes before
the journal is flushed. Until the cause is found, `hardware.nx809j.sleep.suspend`
is off on Perpetua: logind refuses suspend and nx809j-sleep does not run.
The screen still turns off. Leads: the USB cable to the PC (the port's
USB-C sleep lock does not fire on Perpetua), the port's sleep script and
hooks (Phonewave suspends through logind only), and Droidloom.

## Before Canoe's default moves to Perpetua

The power key wakes the phone with the screen off, Denial starts, grim
captures, Wi-Fi and Bluetooth work, an incoming and an outgoing call carry
speech both ways, and the phone sleeps and wakes for an hour.

## Order of work

1. This plan. 2. Perpetua kernel package. 3. Boot image and install hook.
4. Back up `recovery_a`, first boot, rollback test. 5. Userspace parity.
6. Calls. 7. Fingerprint. 8. Checks, then Canoe's default to `linux-abl`.
