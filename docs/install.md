# Install

> This changes the phone's partition table and erases Android's data. Read
> the whole page first and keep full backups. The boot chain and the system
> here run on one phone daily; this flake's own images have not yet been
> flashed to a fresh phone. Expect to need EDL and the port's notes.

## What you need

- An NX809J with an **unlocked bootloader** on firmware base **REDMAGICOS
  11.0.18** (the port's requirement).
- EDL access: [edl-ng](https://github.com/strongtz/edl-ng) and the phone's
  Firehose loader, for the backups, the reads below and the partition
  table change.
- A full EDL backup of every LUN.
- An **x86_64-linux** machine with Nix to build on. The kernel takes about
  an hour on a fast machine; there is no binary cache.

## 1. Collect the phone's files

All read only:

| File | Where from |
| --- | --- |
| `uefi_a.img` | the `uefi_a` partition |
| `vbmeta_a.img` | the `vbmeta_a` partition |
| the official ABL | your firmware package's `abl.img` (the one in `abl_a`, without the zero padding) |
| `gpt.txt` | `edl-ng ... printgpt` of every LUN |
| `lun0-primary.bin`, `lun0-backup.bin` | LUN 0's primary and backup GPT sectors (step 4) |
| the firmware | [firmware.md](firmware.md) |

Stage them by hash on the build machine; the tool prints the settings:

```sh
nix run github:simonwjackson/nixos-nx809j#stage-phone-files -- \
  uefi_a=uefi_a.img abl=abl.img vbmeta_a=vbmeta_a.img gpt_txt=gpt.txt \
  firmware=nx809j-firmware.tar.gz
```

## 2. Configure

```nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.nixos-nx809j.url = "github:simonwjackson/nixos-nx809j";

  outputs = { nixpkgs, nixos-nx809j, ... }: {
    nixosConfigurations.phone = nixpkgs.lib.nixosSystem {
      modules = [
        nixos-nx809j.nixosModules.default
        ./configuration.nix # start from examples/configuration.nix
      ];
    };
  };
}
```

with the lines `stage-phone-files` printed in `configuration.nix`. The
hostname names the ESP entry (`networking.hostName`).

## 3. Build

```sh
nix build .#nixosConfigurations.phone.config.system.build.nx809j.efisp
nix build .#nixosConfigurations.phone.config.system.build.nx809j.espImage
nix build .#nixosConfigurations.phone.config.system.build.nx809j.rootfsImage
nix build .#nixosConfigurations.phone.config.system.build.nx809j.gptCheck
```

`gptCheck` runs the partition-table change on a synthetic copy of your
LUN 0 in a VM, with tampered tables that must be refused.

## 4. The partition table

`nx809j-gpt` shrinks `userdata` to 64 GiB and adds `esp` (1 GiB, EFI System
type) and `linux` (the rest) in the first free entry slots. Every other
entry keeps every byte. It needs LUN 0's raw GPT sectors (sector size 4096):

```sh
edl-ng --loader <loader> --memory Ufs read-sector 0 6 lun0-primary.bin --lun 0
edl-ng --loader <loader> --memory Ufs read-sector <last usable LBA + 1> 5 lun0-backup.bin --lun 0
nix run .#nixosConfigurations.phone.config.system.build.nx809j.gptTool -- \
  check --primary lun0-primary.bin --backup lun0-backup.bin --gpt-txt gpt.txt
nix run .#nixosConfigurations.phone.config.system.build.nx809j.gptTool -- \
  build --primary lun0-primary.bin --backup lun0-backup.bin --gpt-txt gpt.txt --out new/
```

`build` refuses unless the raw table matches every field in `gpt.txt`,
both CRCs included. Write `new/primary.bin` at LBA 0 and `new/backup.bin`
where `lun0-backup.bin` came from, then read both back and compare. Then
Android must format `userdata` (`fastboot -w` or recovery): **its data is
gone**.

## 5. Flash

Through EDL or Canoe's Super Fastboot:

1. `esp.img` to `esp`, `rootfs.img` to `linux`.
2. `efisp.img` to `efisp` (3 MiB, zero-padded).

Order matters only for safety: Canoe in `efisp` without an `esp` partition
opens Super Fastboot, which is a safe state.

**Recovery:** writing zeros to `efisp` (its stock state) returns the phone
to plain ABL and Android. `abl_a`, `persist`, `misc` and the firmware
partitions are never written by anything here.

## Updates

The root image registers its store paths on first boot. After that, build
on your PC and switch the phone, for example:

```sh
nixos-rebuild switch --flake .#phone --target-host root@phone
```

or set `nix.distributedBuilds` on the phone. Use `boot` and a reboot when
the kernel or initrd changes. The phone should not build its own kernel.
