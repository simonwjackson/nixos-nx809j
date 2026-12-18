# Install

> This changes the phone's partition table and erases Android's data. Read
> the whole page first and keep full backups. The boot chain and the system
> here run on one phone daily, but that phone came to Perpetua from an
> earlier install (the legacy Mu boot). This flake's images have not yet
> been flashed to a fresh phone: see [Not covered yet](#not-covered-yet).
> Expect to need EDL.

The phone ends up like this:

```
power on -> XBL -> ABL (abl_a, the official ABL, unlocked)
  -> efisp: Canoe, default entry linux-abl (Canoe mode 2)
  -> boot.efi on the esp partition: a copy of the phone's ABL that loads
     recovery_a as its boot image
  -> recovery_a: linux-perpetua, command line init=<the NixOS system>
  -> the kernel mounts the partition `linux` itself; NixOS, no initrd
```

Android stays on slot A: `boot_a`, `init_boot_a`, `vendor_boot_a` and
`super` are not written. Canoe's menu (Volume Up at power on) starts it.
Only `recovery_a` changes on the Android side.

## What you need

- An NX809J with an **unlocked bootloader** on firmware base **REDMAGICOS
  11.0.18**.
- EDL access: [edl-ng](https://github.com/strongtz/edl-ng) and the phone's
  Firehose loader, for the backups, the reads below, the partition table
  change and the first `recovery_a`.
- A full EDL backup of every LUN. Keep `recovery_a` from it: it is the only
  copy of the stock recovery once the install writes the partition.
- An **x86_64-linux** machine with Nix to build on. The kernel takes about
  an hour on a fast machine; there is no binary cache.

## 1. Collect the phone's files

All read only:

| File | Where from |
| --- | --- |
| `uefi_a.img` | the `uefi_a` partition (Mu-Silicium, the fallback entry) |
| `vbmeta_a.img` | the `vbmeta_a` partition |
| the official ABL | your firmware package's `abl.img` (the one in `abl_a`, without the zero padding) |
| `gpt.txt` | `edl-ng ... printgpt` of every LUN |
| `lun0-primary.bin`, `lun0-backup.bin` | LUN 0's primary and backup GPT sectors (step 4) |
| the firmware | [firmware.md](firmware.md) |
| the stock ACDB (optional, for calls) | `vendor_a`, `etc/acdbdata/canoe_mtp_wsa884x` ([perpetua.md](perpetua.md#calls)) |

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

with the lines `stage-phone-files` printed in `configuration.nix` (the
system itself needs `abl` and `vbmeta_a`: each switch installs the ABL
copy built from them). The
defaults give the boot above: `kernel.source = "perpetua"`,
`bootChain.via = "perpetua-abl"`, `bootChain.defaultEntry = "linux-abl"`,
`bootChain.ablMode = 2`. The hostname names the ESP's fallback entry
(`networking.hostName`).

## 3. Build

```sh
nix build .#nixosConfigurations.phone.config.system.build.nx809j.efisp
nix build .#nixosConfigurations.phone.config.system.build.nx809j.espImage
nix build .#nixosConfigurations.phone.config.system.build.nx809j.rootfsImage
nix build .#nixosConfigurations.phone.config.system.build.nx809j.perpetuaBoot
nix build .#nixosConfigurations.phone.config.system.build.nx809j.gptCheck
```

`perpetuaBoot` is `recovery_a.img` (100 MiB) for this system: the image a
switch on the phone writes later. `gptCheck` runs the partition-table
change on a synthetic copy of your LUN 0 in a VM, with tampered tables that
must be refused.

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

Through EDL:

1. `esp.img` to `esp`, `rootfs.img` to `linux`.
2. `recovery_a.img` (`perpetuaBoot`) to `recovery_a`. Read it back and
   compare with its `SHA256SUMS`.
3. `efisp.img` to `efisp` (3 MiB, zero-padded).

Order matters only for safety: Canoe in `efisp` without an `esp` partition
opens Super Fastboot, which is a safe state. With an `esp` but the stock
`recovery_a`, Canoe's default entry starts Android's recovery.

**Recovery:** writing zeros to `efisp` (its stock state) returns the phone
to plain ABL and Android. Your backup's `recovery_a` returns the stock
recovery. `abl_a`, `boot_a`, `persist`, `misc` (apart from Canoe's
boot-once record) and the firmware partitions are never written by anything
here.

## Updates

The root image registers its store paths on first boot. After that, build
on your PC and switch the phone, for example:

```sh
nixos-rebuild switch --flake .#phone --target-host root@phone
```

or set `nix.distributedBuilds` on the phone. The phone should not build its
own kernel.

Each `switch` or `boot` writes the new system's image to `recovery_a` from
Linux when it differs (`nx809j-abl-install`), reads it back and compares
it, and updates `boot.efi` and `canoe.cfg` on the ESP. The first write
keeps what `recovery_a` held before in
`/var/lib/nx809j-abl/recovery_a.before.img`; after this install that is
the first Perpetua image, not the stock recovery. `recovery_a` holds one
system: a reboot is needed for any change, and rollback is
`nixos-rebuild switch --rollback` and a reboot
([perpetua.md](perpetua.md#generations-and-rollback)).

## Not covered yet

| What | State |
| --- | --- |
| These steps on a fresh phone | not done: the one Perpetua phone came from the legacy install, and its `recovery_a` was first written from Linux |
| Canoe's **Linux (Mu)** entry after this install | it would start the Perpetua kernel through Mu-Silicium and systemd-boot without an initrd; never tried. Use Canoe's Android entry and EDL as the way back |
| The root growing to the `linux` partition on first boot | `autoResize` becomes `x-systemd.growfs`, which systemd should run in stage 2 without an initrd; not seen on a phone |
| `recovery_a` through Canoe's Super Fastboot instead of EDL | not tried |
| Sleep | off on Perpetua: s2idle resets the phone ([perpetua.md](perpetua.md#sleep-open)) |

The legacy install (the port's kernel through Mu-Silicium,
`kernel.source = "nx809j-mainline"`) needs no `recovery_a` and builds no
`perpetuaBoot`; [boot-chain.md](boot-chain.md) describes it.
