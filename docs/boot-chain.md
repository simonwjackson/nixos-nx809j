# Boot chain

NixOS boots next to Android. Canoe's boot manager starts first and offers
both; Linux is the default (`hardware.nx809j.bootChain.defaultEntry`).

> [!NOTE]
> The default boot is `bootChain.via = "perpetua-abl"`: Canoe's `linux-abl`
> entry starts a copy of the phone's ABL, which boots linux-perpetua from
> `recovery_a` ([perpetua.md](perpetua.md)). The sections marked
> **legacy** describe the boot of the port's kernel
> (`kernel.source = "nx809j-mainline"`, `via = "mu"` or `"abl"`), which
> stays selectable. Canoe, the `esp` partition, slot a and the way back to
> Android are the same for both.

## The Mu boot (legacy)

```
power on -> XBL -> ABL (abl_a, the official ABL, unlocked)
  -> efisp: Canoe BDS-esp.efi
     boot root = GPT partition "esp" (FAT32)
     canoe.cfg: silent, Volume Up within 1.2 s opens the menu
       1. Linux    EFI/BOOT/BOOTAA64.EFI = the ESP dispatcher
            -> \nx809j\mu\MU.fd -> Mu-Silicium (UEFI)
            -> EFI/BOOT/BOOTAA64.EFI again, now under Mu
            -> EFI/systemd/systemd-bootaa64.efi -> loader/entries/<host>.conf
            -> /<host>/Image + kaanapali-nubia-nx809j.dtb + initrd
       2. Android  boot_a.efi = the phone's own ABL prepared by Canoe,
                   Mode 0 (plain unlocked) -> boot_a
```

| Partition (LUN 0) | Contents |
| --- | --- |
| `userdata` | Android, shrunk to 64 GiB |
| `esp` (1 GiB, FAT32, 4096-byte sectors) | Canoe's root (`canoe.cfg`, `boot_a.efi`), the dispatcher, `nx809j/mu/MU.fd`, systemd-boot, `<host>/`, `loader/` |
| `linux` (the rest, ext4) | `/` |

| Part | Built from | Package |
| --- | --- | --- |
| Canoe BDS 7.0.11 | 1vivy/gbl_root_canoe, the port's large-font patch, `bootchain/canoe/canoe-esp-boot-root.patch` | `system.build.nx809j.efisp` |
| Canoe's Android entry | the phone's ABL, `canoe-image`, the port's orange-screen skip | `system.build.nx809j.canoeAbl` |
| ESP dispatcher | Reixo0/mu-silicium-nx809j `esp-dispatch/` | `system.build.nx809j.espDispatch` |
| Mu-Silicium | Project-Silicium/Mu-Silicium + the NX809J package, the phone's `uefi_a` drivers, this kernel's DTB | `system.build.nx809j.muSilicium` |
| ESP and root images | the NixOS system | `system.build.nx809j.espImage`, `.rootfsImage` |
| LUN 0 table change | `bootchain/gpt/nx809j-gpt.py` | `system.build.nx809j.gptTool`, `.gptCheck` |

Port fixes kept, from Reixo0/nx809j-mainline `uefi/`: the orange-screen
skip (`uefi/canoe/skip-orange.py`, which checks the bytes it replaces), the
dispatcher's display power protocol (the panel stays on into Mu), and
Canoe's large menu font.

## Canoe's boot root is the esp partition

Upstream Canoe keeps its files in `persist/efisp.fat`, a FAT image on the
ext4 `persist` partition, and the `efisp` partition (3 MiB) has no room for
`MU.fd` (3 MiB). `canoe-esp-boot-root.patch` makes Canoe's boot root the one
GPT partition named `esp` with the EFI System type. `persist` is then never
mounted, read or exported. Canoe's own host tests run in the build and pass
with the patch.

Without an `esp` partition, Canoe opens its menu with **Super Fastboot**
selected; nothing boots by itself. That is a safe state.

## How NixOS updates the ESP (legacy)

With `via = "perpetua-abl"` the hook does not write the ESP's kernel or
entry: they keep the last legacy system, Canoe's **Linux (Mu)** fallback
([perpetua.md](perpetua.md#what-a-switch-writes)). On the legacy path:

`boot.loader.external` runs `nx809j-esp-install` on `switch-to-configuration
boot|switch`. It writes only `<host>/{Image,initrd,kaanapali-nubia-nx809j.dtb}`,
`loader/entries/<host>.conf` and the `default` line of `loader/loader.conf`,
each beside its target and renamed over it. It never writes `canoe.cfg`,
`boot_a.efi*`, `EFI/BOOT/BOOTAA64.EFI`, `nx809j/mu` or `EFI/systemd`, and it
refuses an ESP without the dispatcher and `canoe.cfg`.

**There is one entry and no older generation on the ESP.** A kernel or
initrd that does not boot is recovered through Canoe's menu (Volume Up at
power-on, then Android) and a new `esp.img`.

## Slot a

`nx809j-mark-boot-successful` runs `qbootctl -m a` once per boot, as the
port's service does: without it ABL counts slot a's tries down on every
Linux boot and falls back to slot b. It sets only the "successful" bit of
the `_a` entries. It is the only GPT attribute write Linux does.

## Back to Android

- At power-on: Volume Up within 1.2 s opens Canoe's menu; choose **Android**.
- From Linux: `nx809j-boot-default android-a` makes Android the default
  (`nx809j-boot-default linux` returns). It rewrites only `canoe.cfg` on the
  mounted ESP and keeps `canoe.cfg.prev`, Canoe's fallback copy.

Not supported: the port's "Linux only" install (Mu-Silicium in `boot_a`,
Linux on `userdata`). The one-shot reboot to Linux or Android exists only
with the ABL boot (below).

## The ABL boot (legacy)

The Perpetua boot uses the same Canoe entry and ABL copy, with Perpetua in
`recovery_a` instead of Mu-Silicium.

`hardware.nx809j.bootChain.via = "abl"` starts Linux the way the port's
Canoe entry `linux-abl` does (Reixo0/nx809j-mainline `uefi/README.md`):

```
ABL -> efisp: Canoe BDS-esp.efi -> canoe.cfg entry linux-abl
  -> boot.efi = boot_a.efi patched to load recovery_a as its boot image
     (bootchain/canoe/abl-boot-from-recovery.py, the port's script)
     ABL sets KeyMint up, as for Android
  -> recovery_a: Mu-Silicium without TzDxe (SKIP_DXE=TzDxe), AVB footer
     for recovery
  -> EFI/BOOT/BOOTAA64.EFI on the ESP (the dispatcher, now under Mu)
  -> systemd-boot -> NixOS
```

The fingerprint needs it ([fingerprint.md](fingerprint.md)): only ABL sets
KeyMint up, and without TzDxe Linux owns the TrustZone listeners.

What it writes, from `switch-to-configuration boot|switch`
(`nx809j-abl-install`, after `nx809j-esp-install`), each only when it
differs:

| Where | What |
| --- | --- |
| `recovery_a` (100 MiB) | Mu-Silicium without TzDxe (`system.build.nx809j.muRecovery`). Android's stock recovery on slot a is gone; Android still boots from `boot_a`, and `recovery_b` is untouched. The first write keeps the old contents in `/var/lib/nx809j-abl/recovery_a.before.img`. Every write is read back and compared. |
| ESP `boot.efi{,.gm2p,.tzmap}` | the ABL copy and `boot_a.efi`'s sidecars |
| ESP `canoe.cfg` | the entries `linux-abl` (Canoe mode `bootChain.ablMode`, 2 by default, as the port's), `linux` (Mu, the fallback) and `android-a` (mode 0); the ESP's `default` line stays (`nx809j-boot-default`), the old file becomes `canoe.cfg.prev` |
| `misc`, first 32 bytes | on each reboot, Canoe's boot-once record `canoe-once:linux-abl` (`nx809j-canoe-once.service`, the port's) |

Never `boot_a`, `boot_a.efi`, `efisp`, `abl`, `keymaster`, `devinfo`,
`persist` (apart from the fingerprint's secure storage) or RPMB.

Every reboot takes `linux-abl` once, whatever the default is; Canoe clears
the record before it starts the entry. A power on takes `canoe.cfg`'s
`default`. So try it with the default on `linux` (Mu): if the ABL boot
fails, the next power on (hold power to restart) starts Mu. Once it works,
`nx809j-boot-default linux-abl` makes it the default too.

- Android once: `nx809j-reboot-android` (arms `canoe-once:android-a`).
- Mu by hand: Volume Up at power-on, then **Linux (Mu)**.

How to tell which way Linux started: the ABL boot has no TzDxe, so the
kernel's `qcomtee` loads trusted apps and secure storage registers its
listener (`journalctl -u goodix-secure-storage`); Canoe's menu names the
entry it ran.

### Undo

1. `nx809j-boot-default linux`, and `bootChain.via = "mu"` (no more
   `canoe-once` arming; the `linux-abl` entry may stay in `canoe.cfg`).
2. recovery_a back to stock, from Linux:
   `dd if=/var/lib/nx809j-abl/recovery_a.before.img of=/dev/disk/by-partlabel/recovery_a bs=4M conv=fsync`
   and compare `sha256sum` with `recovery_a.before.sha256`; or from an EDL
   backup of `recovery_a`, over EDL.
3. Remove `boot.efi*` from the ESP (optional).
