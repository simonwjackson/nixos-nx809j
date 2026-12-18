<p align="center">
  <img src=".github/logo.svg" alt="" width="72">
</p>

<h1 align="center">nixos-nx809j</h1>

<p align="center">NixOS on the Nubia RedMagic 11 Pro.</p>

<p align="center">
  <a href="https://github.com/simonwjackson/nixos-nx809j/actions/workflows/check.yml"><img src="https://img.shields.io/github/actions/workflow/status/simonwjackson/nixos-nx809j/check.yml?branch=main&label=check" alt="check"></a>
  <img src="https://img.shields.io/badge/NixOS-unstable-5277c3?logo=nixos&logoColor=white" alt="NixOS unstable">
  <img src="https://img.shields.io/badge/device-NX809J-d7262d" alt="device NX809J">
  <img src="https://img.shields.io/badge/SoC-SM8850-444" alt="SoC SM8850">
  <a href="https://github.com/denialwm/linux-perpetua"><img src="https://img.shields.io/badge/kernel-linux--perpetua-444" alt="kernel linux-perpetua"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-444" alt="MIT"></a>
</p>

---

A NixOS module and boot chain for the NX809J. It is built on
[linux-perpetua](https://github.com/denialwm/linux-perpetua), Denial's phone
kernel, boots it through the phone's stock ABL, and keeps Android on
slot A.

> [!WARNING]
> Install rewrites the partition table and erases Android's data.
> Read [docs/install.md](docs/install.md) first.

## Use

```nix
inputs.nixos-nx809j.url = "github:simonwjackson/nixos-nx809j";
```

```nix
imports = [ nixos-nx809j.nixosModules.default ];
hardware.nx809j.enable = true;
```

Start from [examples/configuration.nix](examples/configuration.nix).

## Hardware

| | |
| --- | --- |
| ✅ | Display, touch, power key, speaker |
| ✅ | Wi-Fi, Bluetooth, mobile data, VoLTE, GNSS |
| ✅ | GPU, sensors, ADSP, CDSP and NPU |
| 🧪 | Calls: incoming reaches dmail, no app |
| 🧪 | Fingerprint: enrols, doesn't unlock yet |
| 🧪 | Not confirmed on Perpetua yet: DP dock, cameras, VA-API video, vibration, game slider, shoulder triggers, RGB, SMS, Android apps |
| ❌ | Sleep: off, s2idle resets the phone |

## Docs

| | |
| --- | --- |
| [install](docs/install.md) | Back up, build, repartition, flash |
| [perpetua](docs/perpetua.md) | The kernel, the boot from recovery_a, rollback, test boots |
| [scope](docs/scope.md) | What the module sets and what it leaves to you |
| [boot-chain](docs/boot-chain.md) | Canoe and ABL; Mu-Silicium (legacy) |
| [firmware](docs/firmware.md) | Pack your phone's firmware |
| [modem](docs/modem.md) | dmail or ModemManager |
| [npu](docs/npu.md) | CDSP, QNN, npud |
| [fingerprint](docs/fingerprint.md) | Goodix stack, fprintd |
| [tracking](docs/tracking.md) | How the Perpetua and port pins move |
| [contributing](docs/contributing.md) | What goes here, what goes upstream |

## Notes

- Builds on x86_64. The kernel takes about an hour. No binary cache.
- Your firmware stays yours: it is never in this repo or its outputs.
- Built on Denial's [linux-perpetua](https://github.com/denialwm/linux-perpetua)
  and [Phonewave](https://github.com/denialwm/phonewave), and on Reixo0's
  [nx809j-mainline](https://github.com/Reixo0/nx809j-mainline): its device
  files, the legacy kernel and Mu boot (`kernel.source = "nx809j-mainline"`),
  and the port this flake started from.
- MIT, with GPL files listed in [LICENSES](LICENSES/README.md).
