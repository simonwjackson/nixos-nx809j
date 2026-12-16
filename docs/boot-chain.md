# Boot chain

NixOS boots next to Android. Canoe's boot manager starts first and offers
both; Linux is the default (`hardware.nx809j.bootChain.defaultEntry`).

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

## How NixOS updates the ESP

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
Linux on `userdata`) and its one-shot "reboot to Linux/Android", which
writes the raw `misc` partition.
