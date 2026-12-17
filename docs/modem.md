# Modem: mobile data, SMS and location

One stack owns the modem, chosen by `hardware.nx809j.modem.stack`. Both
open QMI clients on the same modem, so only one runs.

| | `dmail` (default) | `modemmanager` |
|---|---|---|
| What | Phonewave's modem service ([dmail](https://github.com/denialwm/phonewave/tree/main/services/modem/dmail)), from the `nx809j-phonewave` pin | ModemManager (patched) and NetworkManager's modem support (patched) |
| Mobile data | dmail brings the session up itself on `rmnet_data0`, IPv4 and IPv6 | NetworkManager's `gsm` profile on `qmapmux0.0` |
| Carrier DNS | dmail tells systemd-resolved, per link | NetworkManager |
| SIM session | dmail opens it | `nx809j-sim-provision` opens it |
| SMS, calls | SMS, calls (call audio needs callaudio, not here), VoLTE registration | SMS only |
| Location | the modem's GNSS: `org.dmail.Location1` on the system bus, NMEA on `/run/dmail/nmea.sock` for GeoClue | the port's `nx809j-gnss` bridge, NMEA on `/run/nx809j-gnss/nmea.sock` |
| Bus API | `org.dmail` (Modem1, Data1, Messages1, Voice1, Location1) | `org.freedesktop.ModemManager1` |

Denial's shell reads whichever of the two runs.

## dmail

The module (`modules/dmail.nix`) installs dmail, its unit and its bus
policy, makes it bus-activatable, writes `/etc/dmail/device.toml` (from
Phonewave's `devices/nx809j/boot/tail/dmail/device.toml`, with `[ims]`)
and `/etc/dmail/apn.toml`. It also creates group `dmail` and turns
ModemManager off.

- **Access.** Only root and group `dmail` may call `org.dmail`. Put the
  phone's user in it: Denial's status bar, Droidloom's location and the
  Messages app call it as that user. A process started before the user
  joined the group has no access until it restarts, and its session too
  (log in again or reboot).
- **No modem-setup.** Phonewave's `modem-setup` is not installed. The
  modem boots by itself here, and a modem restart resets the SoC
  (80-nx809j-modem-recovery.rules). Without the script dmail goes straight
  to the modem's services.
- **State** is in `/var/lib/dmail`: settings, the SMS store
  (`messages.db`) and the GNSS engine's predicted orbits (`xtra.bin`).
- **IPv6.** Phonewave's QMI data path asks for IPv4 only. The package
  carries `pkgs/phonewave/patches/dmail-qmi-ipv6.patch`, which adds the
  IPv6 half on a second WDS client
  ([denialwm/phonewave#66](https://github.com/denialwm/phonewave/issues/66),
  branch `local/dmail-qmi-ipv6` on recompithecus/phonewave). Drop it once
  upstream has it.
- **Routes.** The default routes on `rmnet_data0` have metric 10000, so
  Wi-Fi wins while it is up. NetworkManager leaves rmnet links alone.
- **Sleep.** The session stays up through s2idle. The sleep policy counts
  `rmnet_data*` as a mobile link.

### Carrier example: T-Mobile US

```nix
{
  hardware.nx809j.modem.apn = "fast.t-mobile.com";
  users.users.<you>.extraGroups = [ "dmail" ];
}
```

On 2026-12-17 T-Mobile gave both families on `fast.t-mobile.com`:
`192.0.0.2/27` (native IPv4, no 464XLAT needed) and an IPv6 `/64`, DNS
`192.0.0.30`, `fd00:976a::9` and `fd00:976a::10`. With Wi-Fi off, ping
over both families and HTTPS worked. dmail also registered VoLTE (IMS) on
T-Mobile within 2 s.

Check it:

```sh
journalctl -u dmail -b | grep 'data session'
busctl get-property org.dmail /org/dmail org.dmail.Data1 State Address Dns
busctl get-property org.dmail /org/dmail org.dmail.Modem1 State Technology Signal
ping -I rmnet_data0 1.1.1.1; ping -6 -I rmnet_data0 2606:4700:4700::1111
```

## Location

The GNSS engine is in the modem (QMI LOC). With dmail:

- dmail runs the engine only while someone wants location: a
  `Location1.Start` caller or a reader on the NMEA socket. Otherwise the
  engine stays locked.
- When it starts, it gives the engine the time and the predicted orbits
  (XTRA, Qualcomm's `xtra3grcej.bin` from xtracloud.net, fetched with curl
  into `/var/lib/dmail/xtra.bin` and kept for a day).
- GeoClue reads `/run/dmail/nmea.sock` (`modules/gnss.nix` writes the
  drop-in and runs GeoClue patched so the socket stops LAN NMEA
  discovery). GeoClue derives accuracy from HDOP and reports 0-1 m where
  dmail says about 5-10 m. `Location1.Position` has the real radius.
- Android apps under Droidloom get location from `Location1` only.
- Wi-Fi location stays NixOS's `services.geoclue2.enableWifi`.
  `Location1.SetWifiLocation` has no effect here: the module does not link
  the GeoClue drop-in it writes.

Measured on asama, 2026-12-17, indoors: from GeoClue's `where-am-i` start
to the first fix took 18 s (time and XTRA injected at engine start). The
fix had ±6.5 m (68%), 13 satellites used and 16 tracked.

```sh
busctl get-property org.dmail /org/dmail org.dmail.Location1 State Position SatellitesUsed SatellitesTracked
```

## ModemManager

`hardware.nx809j.modem.stack = "modemmanager"` gives ModemManager with
upstream's fix for multiplexed bearers, NetworkManager that keeps modems
up through suspend, SIM provisioning, and the `nx809j-gnss` bridge for
GeoClue. Your carrier's settings are yours. T-Mobile US:

```nix
{ config, lib, pkgs, ... }:
{
  hardware.nx809j.modem.stack = "modemmanager";
  networking.networkmanager.ensureProfiles.profiles.mobile = {
    connection = {
      id = "mobile";
      type = "gsm";
      autoconnect = true;
    };
    gsm.apn = "fast.t-mobile.com";
    ipv4.method = "auto";
    ipv6.method = "auto";
  };

  # IPv4 over IPv6-only mobile data: 464XLAT through clatd. The carrier's
  # router advertisement carries no PREF64, so set the prefix.
  services.clatd = {
    enable = true;
    settings.plat-prefix = "64:ff9b::/96";
  };
  # Without an IPv6 route to the prefix (Wi-Fi without IPv6, mobile data
  # reconnecting) skip the start instead of failing it.
  systemd.services.clatd.serviceConfig = {
    ExecCondition = "${pkgs.runtimeShell} -c '${pkgs.iproute2}/bin/ip -6 route get 64:ff9b:: >/dev/null 2>&1 || exit 1'";
    Restart = "on-failure";
    RestartSec = 30;
  };
}
```

Data runs on `qmapmux0.0` (IPA). The sleep policy counts `qmapmux*` and
`clat` as mobile links.

**Switching stacks** without a reboot leaves the other stack's link on mux
1 (`qmapmux0.0` or `rmnet_data0`). The new stack then fails with "Device
or resource busy" until you delete that link (`ip link del qmapmux0.0`).
