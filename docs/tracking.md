# How this flake tracks its upstreams

This flake builds on [linux-perpetua](https://github.com/denialwm/linux-perpetua),
Denial's phone kernel, and on [Phonewave](https://github.com/denialwm/phonewave),
Denial's phone userland. It also takes device files and scripts from
[Reixo0/nx809j-mainline](https://github.com/Reixo0/nx809j-mainline) ("the
port"), and keeps the port's kernel as the legacy path
(`kernel.source = "nx809j-mainline"`).

| Input | Follows | Moved by |
| --- | --- | --- |
| `nx809j-perpetua` | recompithecus/perpetuum, the newest `integration/*` tag: denialwm/linux-perpetua `perpetua/v7.3` plus the fixes that wait upstream | the weekly bump |
| `nx809j-port` | Reixo0/nx809j-mainline, default branch | by hand, with `nx809j-linux` |
| `nx809j-linux` | Reixo0/linux, branch `nx809j` (linux-next + the port's patches); legacy path only | by hand, with `nx809j-port` |
| `nixpkgs` | `nixos-unstable` | by hand |
| Canoe, Mu-Silicium, Phonewave, hexagonrpc, tqftpserv, iris-vaapi, the topology library | fixed revisions | by hand |

## The weekly bump

The kernel comes from recompithecus/perpetuum, an integration fork of
linux-perpetua. Its hub rebuilds the `integration` branch from Perpetua's
release branch (`meta/upstream-base`) and the fork's `local/*` and `pr/*`
branches, and tags each build `integration/<date>-<sha>`. A fix that waits
upstream lives there as a branch, not as a patch file here. Today that is
`local/dpu-gamma-lut` (mainline 3389406e6a03, the sm8750 DSPPs' GC block,
so the CRTCs offer `GAMMA_LUT`).

`.github/workflows/bump-perpetua.yml` runs every Monday (and by hand). It
looks for the fork's newest `integration/*` tag and points `nx809j-perpetua`
at it when it differs from the one in `flake.nix`. Then it evaluates the
flake, the example system and its legacy variant, and opens a pull request.
When Perpetua starts a new release branch, move the fork's
`meta/upstream-base` first; the patches below can need work then.

**It only evaluates.** GitHub's runners cannot build an aarch64 kernel
cheaply (about an hour on a fast x86_64 machine), and the system needs the
phone's own firmware, which is never public. Evaluation does build one small
thing, each kernel's resolved `.config`, so an upstream config change that
contradicts this flake's fragments fails in CI. Before merging, someone
builds the kernel and boots it:

```sh
nix build .#kernel
```

## The port, by hand

The default system still reads files from the port: udev rules and device
scripts (`device/rootfs`), the sleep policy, the GNSS bridge, the
iris-vaapi and hexagonrpc patches, and Canoe's large-font patch and
orange-screen skip. Those files were written for the port's kernel. So
the weekly job does not move the port; a person moves `nx809j-port` and
`nx809j-linux` together, checks the diff of `device/rootfs`, and tries the
result on Perpetua:

```sh
nix flake update nx809j-port nx809j-linux
nix flake check
nix build .#kernel-mainline   # the legacy kernel, if anyone still uses it
```

The system reads every port file through `portFile` (`pkgs/default.nix`):
a file the port moves or drops fails evaluation.

## This flake's patches on Perpetua

`pkgs/kernel/perpetua/` holds 3 patches on Perpetua's tree, and
`nixos.config` and `../extra.config` add to its `devices/config nx809j`
configuration.

| Patch | What |
| --- | --- |
| 0001 | `/chosen` for NixOS: no `keep-initrd`, `root=PARTLABEL=linux`, `keep-bootargs` for `init=/nix/store/...` (this flake only) |
| 0002 | `drm/edid`: 2880x1800 at 60 Hz for the YMK EM160TP-A monitor |
| 0003 | rm692h5: with `retain` off, the bootloader's lit panel is restarted too (the panel stayed dark after a retained wake) |

`nixos.config` names the release (`-perpetua-nx809j`), adds the boot
console font, and builds in what mounting the root needs without an
initrd. `extra.config` adds UHID and hidraw (Bluetooth LE input), the Wi-Fi
country hint options, the nftables FIB modules (NixOS's firewall) and
joydev. `hardware.nx809j.kernel.patches` and `.configFragments` add your
own.

docs/perpetua.md lists which of the legacy patches Perpetua does not need,
and why.

## Legacy: the port's kernel

`pkgs/kernel/patches/` holds 25 patches on top of the port's tree, for
`kernel.source = "nx809j-mainline"` only.

| Patches | What |
| --- | --- |
| 0001-0011 | PMIC5 Gen4 ADC (v2 series), the case, crystal and camera-flash thermistors as thermal zones |
| 0012 | Heat policy: stock's CPU and GPU steps on the case temperature, the fan by case temperature, a 90 °C backstop |
| 0013 | `drm/edid`: 2880x1800 at 60 Hz for the YMK EM160TP-A monitor |
| 0014 | Panel: a wake from the always-on picture leaves idle mode fully |
| 0015-0016 | Neil Armstrong's Iris gen2 encoder fixes (linux-media, v2) |
| 0017 | Camera sensors on one CCI bus hold it while they power up or down |
| 0018-0019 | drm/msm DP fixes from msm-next (190629f1cdcd, 316f1496d730) |
| 0020 | drm/msm DP: set the LTTPR up again before link training, with a transparent-mode fallback |
| 0021 | The CDSP boots: the port's own `patches/0326`, newer than the pinned port |
| 0022-0025 | Wi-Fi dead after sleep: the port's kernel commits after the pinned one (29c3dcfb1, 5cfebec48, 095b54e10, c96958edb) |

0018 and 0019 are in linux-next from next-20261215. When the port rebases
past that, they no longer apply and must go. 0021-0025 are already the port's:
they go at the next bump of `nx809j-port` and `nx809j-linux`.
`pkgs/kernel/extra.config` applies to both kernels.
