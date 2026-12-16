# Wi-Fi: Qualcomm "peach" (WCN7880) on PCIe with ath12k, through
# NetworkManager. From the port's device/rootfs: nx809j-wifi-mac (+ its
# service) and NetworkManager's 60-nx809j-wifi-mac.conf.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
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

  config = lib.mkIf cfg.enable {
    networking.networkmanager = {
      enable = lib.mkDefault true;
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
      };
    };

    # nftables, not iptables: the kernel has no xt match modules (pkttype),
    # so the iptables firewall fails to load.
    networking.nftables.enable = lib.mkDefault true;
  };
}
