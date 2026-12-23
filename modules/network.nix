# Wi-Fi: Qualcomm "peach" (WCN7880) on PCIe with ath12k, through
# NetworkManager. From the port's device/rootfs: nx809j-wifi-mac (+ its
# service) and NetworkManager's 60-nx809j-wifi-mac.conf.
#
# Wake-on-WLAN (Phonewave's 70-phone-wowlan.conf and networkmanager-denial):
# ath12k offers it, so Wi-Fi stays associated through s2idle.
# NetworkManager keeps a device with wake-on-WLAN up when the phone
# sleeps, but on wake it used to take it down and reconnect (4-8 s of
# deauth, scan and DHCP). Its patch keeps it up on wake as well and renews
# the DHCP lease in place. nx809j-sleep (./sleep.nix) still sets the wake
# triggers it wants just before it suspends.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
  driver = "ath12k_wifi7_pci";

  # Gives a device that came before nx809j-wifi-mac's .link file the
  # address from persist (../device/nx809j-wifi-mac-reapply.sh).
  reapplyWifiMac = pkgs.writeShellApplication {
    name = "nx809j-wifi-mac-reapply";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnused
      pkgs.systemd
    ];
    text = builtins.readFile ../device/nx809j-wifi-mac-reapply.sh;
  };
in
{
  options.hardware.nx809j.wifi.country = lib.mkOption {
    type = lib.types.nullOr (lib.types.strMatching "[A-Z]{2}");
    default = null;
    example = "US";
    description = ''
      The Wi-Fi regulatory country, an ISO 3166 code. Without it ath12k
      stays at the world domain: every 5 and 6 GHz channel is passive-scan
      and capped at 20 dBm. Compliance with the country's rules is the
      owner's responsibility.
    '';
  };

  options.hardware.nx809j.wifi.wakeOnWlan = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Keep Wi-Fi associated through sleep: NetworkManager's
      wifi.wake-on-wlan defaults to disconnect, and its patch keeps the
      link up on wake. Off, NetworkManager reconnects after every wake.
    '';
  };

  config = lib.mkIf cfg.enable {
    networking.networkmanager = {
      enable = lib.mkDefault true;
      # keep-modems-through-suspend and keep-wowlan-connected-on-wake
      # (../pkgs/default.nix).
      package = p.networkmanager;
      # 4: wake only when the access point is lost (NetworkManager's
      # NMSettingWirelessWakeOnWLan), as Phonewave's 70-phone-wowlan.conf.
      connectionConfig."wifi.wake-on-wlan" = lib.mkIf cfg.wifi.wakeOnWlan (lib.mkDefault 4);
      # Keep the address nx809j-wifi-mac set from persist: the phone's own
      # address, the one routers know.
      wifi.macAddress = "preserve";
      # With power save on, ath12k misses the LAN's broadcast ARP: the
      # phone reaches the router, but no host can reach the phone.
      wifi.powersave = lib.mkDefault false;
    };

    # ath12k's power_save_allowed (the port's patch 0185) starts at 1; keep
    # it 0 and root's, so a desktop shell cannot turn power save on.
    services.udev.extraRules = ''
      ACTION=="add|bind", SUBSYSTEM=="pci", TEST=="power_save_allowed", ATTR{power_save_allowed}="0", RUN+="${pkgs.coreutils}/bin/chown root:root /sys%p/power_save_allowed", RUN+="${pkgs.coreutils}/bin/chmod 0644 /sys%p/power_save_allowed"
    '';

    boot.extraModprobeConfig = lib.mkIf (cfg.wifi.country != null) ''
      options cfg80211 ieee80211_regdom=${cfg.wifi.country}
    '';

    # Keep the kernel's name, wlan0, on every boot. Without this file a
    # device that appears before nx809j-wifi-mac's /run file gets
    # 99-default.link's name, wlp1s0, and NetworkManager profiles,
    # firewall rules and scripts that name wlan0 stop matching. udev uses
    # the first matching file by name: the /run 10-nx809j-wlan-mac.link
    # (MAC address, no name, so the name stays wlan0) sorts before this one.
    systemd.network.links."10-nx809j-wlan" = {
      matchConfig.Driver = driver;
      linkConfig.Name = "wlan0";
    };

    # The script reads persist read only (debugfs -c, no mount) and writes
    # a .link file under /run.
    systemd.services.nx809j-wifi-mac = {
      description = "Wi-Fi MAC address from the persist partition";
      after = [ "systemd-udevd.service" ];
      wants = [ "systemd-udevd.service" ];
      before = [ "NetworkManager.service" ];
      wantedBy = [ "multi-user.target" ];
      path = [
        pkgs.e2fsprogs
        pkgs.coreutils
        pkgs.gnused
        pkgs.gawk
        pkgs.systemd
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.runtimeShell} ${p.portRootfs "usr/libexec/nx809j-wifi-mac"}";
        ExecStartPost = lib.getExe reapplyWifiMac;
      };
    };

    # nftables, not iptables: the kernel has no xt match modules (pkttype),
    # so the iptables firewall fails to load.
    networking.nftables.enable = lib.mkDefault true;
  };
}
