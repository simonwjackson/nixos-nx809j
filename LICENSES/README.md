# Licences

The Nix code, the scripts and the docs are MIT (`../LICENSE`), except the
files below. Most are GPL-2.0-only (`GPL-2.0-only.txt`), the licence of
the port (Reixo0/nx809j-mainline) and of the kernel:

| Path | Why |
| --- | --- |
| `pkgs/kernel/patches/*.patch` | patches to Linux |
| `pkgs/patches/nx809j-sleep-nixos.patch` | a change to the port's `nx809j-sleep` |
| `pkgs/firmware/squash.py` | `squash()` is the port's `scripts/pack-firmware.py` |
| `bootchain/canoe/abl-boot-from-recovery.py` | the port's `uefi/canoe/abl-boot-from-recovery.py`, unchanged |
| `device/nx809j-canoe-once.sh`, `device/nx809j-reboot-android.sh` | changes to the port's `nx809j-canoe-once` and `nx809j-reboot-android` |
| `pkgs/patches/session-log.patch` | a change to the port's `nx809j-gnss` |
| `bootchain/canoe/canoe-esp-boot-root.patch` | a change to Canoe: GPL-3.0, the licence of its tree (`GPL-3.0.txt`) |
| `pkgs/patches/base-manager-fix-cleanup-of-multiplexed-bearers.patch` | ModemManager's upstream fix (GPL-2.0-or-later) |
| `pkgs/patches/keep-modems-through-suspend.patch` | a change to NetworkManager (GPL-2.0-or-later) |
| `pkgs/patches/keep-wowlan-connected-on-wake.patch` | Phonewave's change to NetworkManager (GPL-2.0-or-later), from `image/recipes/networkmanager-denial` |

Every other file the system uses from the port is read from the
`nx809j-port` flake input, not copied here. The phone's firmware is
proprietary; it is never in this repository or any build output it
publishes.
