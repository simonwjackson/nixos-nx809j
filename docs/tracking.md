# How this flake tracks the port

This flake packages [Reixo0/nx809j-mainline](https://github.com/Reixo0/nx809j-mainline)
("the port") for NixOS. It adds no hardware support of its own beyond the
kernel patches below; the port does the hard work.

| Input | Follows | Moved by |
| --- | --- | --- |
| `nx809j-port` | Reixo0/nx809j-mainline, default branch | the weekly bump |
| `nx809j-linux` | Reixo0/linux, branch `nx809j` (linux-next + the port's patches) | the weekly bump |
| `nixpkgs` | `nixos-unstable` | by hand |
| Canoe, Mu-Silicium, Phonewave, hexagonrpc, tqftpserv, iris-vaapi, the topology library | fixed revisions | by hand |

The system reads every port file it uses (udev rules, scripts, UCM, the
topology, the config fragment, the hexagonrpc and iris-vaapi patches)
straight from the `nx809j-port` input, so a bump brings the port's changes
with it. A file the port moves or drops fails evaluation
(`pkgs/default.nix`, `portFile`). The kernel's version comes from the
kernel source itself.

## The weekly bump

`.github/workflows/bump-port.yml` runs every Monday (and by hand). It runs
`nix flake update nx809j-port nx809j-linux`, evaluates the flake and the
example system, and opens a pull request.

**It only evaluates.** GitHub's runners cannot build an aarch64 kernel
cheaply (about an hour on a fast x86_64 machine), and the system needs the
phone's own firmware, which is never public. Evaluation does build one small
thing, the kernel's resolved `.config`, so a port config change that
contradicts `pkgs/kernel/extra.config` fails in CI. Before merging, someone
builds the kernel:

```sh
nix build .#kernel
```

That shows whether this flake's patches still apply.

## This flake's kernel patches

`pkgs/kernel/patches/` holds 25 patches on top of the port's tree. They are
being sent to the port; when the port takes one, it is dropped here.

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
they go at the first bump of `nx809j-port` and `nx809j-linux`.

`pkgs/kernel/extra.config` adds UHID and hidraw (Bluetooth LE input), the
Wi-Fi country hint options, the nftables FIB modules (NixOS's firewall) and
joydev. `hardware.nx809j.kernel.patches` and `.configFragments` add your
own.
