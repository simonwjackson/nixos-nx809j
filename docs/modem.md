# Mobile data: a carrier example

The module makes the modem work (ModemManager with a fix, NetworkManager
that keeps modems up through sleep, SIM provisioning). Your carrier's
settings are yours. This is T-Mobile US, which is IPv6-only:

```nix
{ config, lib, pkgs, ... }:
{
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
