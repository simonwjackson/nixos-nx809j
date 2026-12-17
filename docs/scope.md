# What the module does, and what it leaves to you

`hardware.nx809j.enable = true` gives a booting phone with its hardware
working. It does not choose a desktop, users, a network or a carrier.

## In the module

| Area | What | Option |
| --- | --- | --- |
| Kernel | Reixo0/linux `nx809j` + this flake's patches, LLVM, cross-built on x86_64 | `kernel.*`, `buildSystem` |
| Boot | partition mounts, the ESP install hook, `nx809j-boot-default`, slot a marked successful | `boot.fileSystems` |
| Boot chain | Canoe, Mu-Silicium, the dispatcher, ESP and root images, the GPT tool; the ABL boot (Mu-Silicium in recovery_a) | `bootChain.*` |
| Fingerprint (experimental: resets in s2idle) | Phonewave's Goodix stack, fprintd, the PIN provider for Denial ([fingerprint.md](fingerprint.md)) | `fingerprint.*` |
| Firmware | the phone's own (by hash), GPU microcode, the audio topology, Realtek USB Ethernet | `firmware.*` |
| Modem file system | rmtfs (from copies), tqftpserv 1.3, the DSP crash rules | |
| Audio | UCM, topology, the audio PD (hexagonrpcd), PipeWire, the port's role sinks | |
| Wi-Fi, Bluetooth | MAC and Bluetooth addresses from `persist`, power save off, nftables | `wifi.country` |
| Modem | Phonewave's dmail (mobile data IPv4 and IPv6, SMS, VoLTE registration, GNSS) or ModemManager (patched) with NetworkManager (patched) ([modem.md](modem.md)) | `modem.stack`, `modem.apn` |
| Sensors, vibration | Phonewave's steinerd (light, proximity, orientation) and hapticd | |
| Cameras | Phonewave's braun and v4l2loopback webcams | `camera.enable` |
| GNSS | dmail's NMEA socket (or, with ModemManager, the port's QMI LOC bridge) into GeoClue | `gnss.enable` |
| Video | the Iris VA-API driver | |
| NPU | the CDSP and FastRPC to it (Qualcomm fastrpc, cdsprpcd); the QNN runtime, ONNX Runtime's QNN EP and npud ([npu.md](npu.md)) | `npu.*` |
| Sleep | the port's sleep policy, WoWLAN, no sleep while USB-C is in use | `sleep.enable` |
| Controls | game slider, shoulder triggers as a gamepad, RGB lights and torch | |
| Stability | watchdog, lockup panics, deep idle only in suspend, zram | |
| USB lifeline | RNDIS network at 172.16.42.1 and a serial console | `usbGadget.enable` |

## Left to your configuration

- A desktop or phone shell (the port uses Larks).
- Users, SSH keys, Tailscale and the like.
- Android apps: Droidloom. The module's sleep policy and dmail already
  work with it ([modem.md](modem.md)); the container itself is yours to add.
- Your carrier: APN profile, 464XLAT for IPv6-only carriers
  ([modem.md](modem.md)).
- `nix.settings.max-jobs = 0` and remote builders, so the phone does not
  build.

## Not supported yet

| What | Why |
| --- | --- |
| Calls | need Phonewave's dmail and callaudio (they conflict with ModemManager) and the ACDB voice profile |
| Fingerprint with `bootChain.via = "mu"` | KeyMint is set up only by ABL: use `via = "abl"` ([fingerprint.md](fingerprint.md)) |
| The port's "Linux only" install | this flake installs next to Android only |
| One-shot reboot with `via = "mu"` | it writes Canoe's record into `misc`; only the ABL boot does ([boot-chain.md](boot-chain.md#the-abl-boot)) |
| A binary cache | the kernel builds from source, and closures hold the phone's firmware |
