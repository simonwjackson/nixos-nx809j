# Fingerprint

The under-display sensor is a Goodix GUM5228 (ultrasonic). Its trusted app
(`goodixfp64`) runs in QTEE; Linux powers the sensor through the port's
`goodix-tee-fp` driver (`/dev/goodix_fp`) and talks to the app through
`qcomtee` (`/dev/tee0`). The stack is Phonewave's (denialwm/phonewave
`services/fingerprint`, MIT), as its nx809j image runs it.

```nix
hardware.nx809j = {
  bootChain.via = "abl";
  fingerprint = {
    enable = true;
    firmwareHash = "<sha256 of nx809j-goodixfp64.tar.gz>";
    users = [ "alice" ];   # the gatekeeper group: Denial's PIN and fingerprint settings
  };
};
```

## Why it needs the ABL boot

The trusted app checks KeyMint, and only the phone's ABL sets KeyMint up
(root of trust, boot state, versions). With `via = "mu"` Canoe starts
Mu-Silicium directly and no ABL runs for Linux; Mu-Silicium's own TzDxe
also registers the TrustZone listeners that Linux's secure storage needs.
`via = "abl"` boots through a copy of ABL and a Mu-Silicium without TzDxe
([boot-chain.md](boot-chain.md#the-abl-boot)). The module refuses
`fingerprint.enable` without it.

The `linux-abl` entry must run in Canoe mode 2 (`bootChain.ablMode`, the
default), as the port runs it: ABL's KeyMint then sees the locked identity
of `boot.efi.gm2p`. Measured on 2026-12-17: in mode 0 the trusted app
loads and KeyMint answers, but its init reports `calibration=0` (status
-61) and no enrolment can start; in mode 2 it reports `calibration=1`.
With `devinfo-repair never` Canoe does not write DeviceInfo for it.

Check from a root shell (no finger needed; it powers the sensor briefly):

```sh
/run/phonewave-fingerprint/programs/goodix-worker --project=NX809J list \
  /run/phonewave-fingerprint/tail/firmware/goodix/goodixfp64.elf </dev/null 2>&1 | grep 'init status'
# Goodix init status=0 calibration=1 ...
```

On the Mu fallback, secure storage fails (`listener=0x2000 ...
errno=17`: Mu's TzDxe holds that listener), and fprintd with it.

## Status (2026-12-17): experimental, resets in s2idle

On the author's phone the ABL boot hard-resets during s2idle within
minutes while `goodix-secure-storage` holds its QTEE listeners: 3 of 3
ABL boots, after 17 to ~260 sleeps. The same ABL boot slept 208 times in
21 minutes with secure storage and fprintd stopped, and reset ~3.5
minutes after secure storage alone was started again. Enrolment was not
reached. Inferred cause: Linux-owned QTEE listeners across s2idle with
this kernel; the port's kernel, which runs the same stack, has later sleep
patches (Reixo0/linux 1c23b21267 and the DDR bandwidth changes) that this
pin lacks. Until that is solved, keep `fingerprint.enable` off on a phone
that sleeps.

## The parts

| Part | Where | What |
| --- | --- | --- |
| Kernel | `pkgs/kernel/patches/0026-0029` | screen-off FOD release (touchscreen), s2idle while the sensor is powered, the 14 MiB trusted app from a CMA block, faster object release |
| fprintd | `services.fprintd`, on libfprint 1.94.100 with Phonewave's `uff` driver | the D-Bus service Denial and `fprintd-*` use |
| Helper and workers | `pkgs/fingerprint` | the helper the uff driver starts; `goodix-worker` (the sensor), `touch` (a finger on the circle at (608, 2024) px, radius 120) |
| PIN provider | `goodix-gatekeeper.socket` (`/run/gatekeeper/worker.sock`, group `gatekeeper`) | Gatekeeper in QTEE; Denial's lock PIN, and the PIN that opens fingerprint settings |
| Secure storage | `goodix-secure-storage.service` | the trusted apps' protected files under persist's `data/` and their RPMB commits |
| Calibration | `phonewave-fingerprint-calibration.service` | copies persist's `goodix/` once to `/var/lib/phonewave-fingerprint/calibration` |
| Sensor files | `phonewave-fingerprint-stage.service` | `/run/phonewave-fingerprint/{tail,programs}`: Phonewave's `sensor.conf`, `goodixfp64.elf` and the worker binaries as root's own single-link files (the helper refuses store paths) |
| Denial's mark | `/etc/denial/fingerprint.json` | copied by tmpfiles on each boot (Denial reads only a regular file) |

State: `/var/lib/phonewave-fingerprint/{calibration,templates}`,
`/var/lib/goodix-secure-storage`, `/var/lib/goodix-gatekeeper` (the PIN's
handle; remove it to set a new PIN).

## The trusted app

`goodixfp64` is proprietary and comes from the phone's own modem partition
(`image/goodixfp64.mdt` and `.b00`-`.b08`, which Android mounts as
`vendor_firmware_mnt`). Make the input from an EDL dump and add it to the
store; the build assembles `goodixfp64.elf` from it with Phonewave's
`goodix/build.py --assemble-only`. Never commit or cache it.

```sh
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
  -C ~/nx809j-edl/firmware/modem/image -cf - goodixfp64.mdt goodixfp64.b0? \
  | gzip -n > nx809j-goodixfp64.tar.gz
nix-store --add-fixed sha256 nx809j-goodixfp64.tar.gz
sha256sum nx809j-goodixfp64.tar.gz     # fingerprint.firmwareHash
```

## Enrol and unlock

Denial's Settings: Security → set a PIN (it goes to the PIN provider), then
Fingerprint → enter the PIN → touch the circle until the progress fills.
Settings runs `sudo -n deniald --fingerprint-settings`, so the user needs
passwordless sudo for that command (wheel without a password, or a rule).
From a shell: `fprintd-enroll` and `fprintd-verify`. Denial's lock screen
then accepts the finger.

## What it writes

- persist's `data/`: secure storage writes the trusted apps' files where
  stock Android does (`/run/persist`, mounted read-write only for it).
- RPMB: the trusted apps commit authenticated writes through secure storage.
  RPMB's monotonic counters cannot be rolled back.

Back up persist before the first start (`dd` of
`/dev/disk/by-partlabel/persist`). The factory calibration (`goodix/`) is
only read.

## Differences from Phonewave's image

- The control node is `/dev/goodix_fp` (driver `goodix-tee-fp`), not
  `/dev/tee_fp` (`tee-fp`); the sources are patched at build time.
- The programs link dynamically.
- The helper finds its programs in `/run/phonewave-fingerprint/programs`
  and keeps its lock there, since fprintd's `ProtectSystem=strict` leaves
  `/run/lock` read-only.
- Phonewave's `qcom-keymint` proxy (for Android containers) is not here.

## Handoff (2026-12-17, wip/fingerprint-s2idle): the s2idle reset

Paused for the move to linux-perpetua. What was found, and what is left.

- **Lead: the hardware watchdog, not the trusted app.** systemd pings
  `qcom_wdt` (`90-nx809j-watchdog.conf`: 30 s, pretimeout 10 s, governor
  panic). A sleep freezes systemd at PM_SUSPEND_PREPARE; `qcom_wdt` stops
  only in its late suspend and starts again in its early resume, and
  systemd is thawed last. The journals show 3.4-3.7 s Wi-Fi WoW waits and
  10 s glink waits inside suspend and resume, and the reset always comes
  with "PM: suspend entry" as the last line (the journal is frozen).
  Inferred, not proven.
- **Test:** an ABL boot (mode 2) with secure storage and fprintd running
  and the runtime watchdog off (`RuntimeWatchdogUSec=0` at run time):
  259 good sleeps over 82 min, no reset (three earlier ABL boots reset
  after 17, 46 and 262 sleeps). Wi-Fi broke during it, so the last 35 min
  slept on mobile data, 2-7 min per sleep.
- **Fix, built, not tested on the phone:** `pkgs/kernel/patches/0030`:
  the watchdog core pings from its worker between PM_SUSPEND_PREPARE and
  PM_POST_SUSPEND, for at most one timeout, so a real hang still resets.
  Next: boot it on ABL with the watchdog on, soak 1 h / 500+ sleeps.
  Propose it upstream (Perpetua, the port) only after that.
- **Wi-Fi on ABL:** `ath12k ... failed to wakeup from wow: -110`, then
  `failed to resume core: -110`; Wi-Fi stayed dead 17 min until
  nx809j-sleep reloaded the driver, then broke again. Seen on Mu boots
  too (the same message in most boots since 2026-12-15), so not
  ABL-specific as far as the logs show. Perpetua turns WoWLAN off on this
  phone (e5232801c81d, 186c0b08bfbf).
- **No crash logs on this chain:** after a forced panic (`sysrq c`) on
  both Mu and the ABL boot, the 2 MiB at 0xE2000000 came back with ~1.5 %
  of its bytes changed and no panic text: the warm reset does not keep
  that RAM here (ramoops "uncorrectable error in header" every boot).
  The PMIC's PON registers (`/sys/kernel/debug/regmap/0-00`, 0x8c0-0x8cf)
  are the only reset evidence left.
- **Perpetua:** no commit there names a fingerprint s2idle fix. Its
  `tee-fp` returned -EBUSY in suspend while the gum5228 was powered until
  73562389b303 (2026-12-17); qcomtee is upstream plus one CMA patch.
- **Secure storage** made no persist writes (persist equals the
  before-fingerprint backup, checked 2026-12-17 15:00).
