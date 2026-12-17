# The modem: one of two stacks owns it (docs/modem.md).
#
# - dmail (default): Phonewave's modem service. Mobile data on rmnet,
#   SMS, calls, and the modem's GNSS for GeoClue and for Droidloom
#   (org.dmail.Location1). ./dmail.nix.
# - modemmanager: ModemManager over QRTR/QMI, data through IPA
#   (rmnet_ipa0 -> qmapmux0.0), with NetworkManager's modem support. GNSS
#   comes from the port's nx809j-gnss bridge (./gnss.nix). No calls.
#
# The two conflict: both open QMI clients on the same modem.
#
# The carrier's settings (APN, 464XLAT for IPv6-only carriers) belong to
# the user's configuration; docs/modem.md shows an example.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
  mm = cfg.enable && cfg.modem.enable && cfg.modem.stack == "modemmanager";
in
{
  options.hardware.nx809j.modem = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run a modem stack: mobile data, and on dmail SMS, calls and GNSS.";
    };
    stack = lib.mkOption {
      type = lib.types.enum [
        "dmail"
        "modemmanager"
      ];
      default = "dmail";
      description = ''
        What owns the modem. `dmail`: Phonewave's modem service, which
        also serves the modem's GNSS (GeoClue and org.dmail.Location1).
        `modemmanager`: ModemManager and NetworkManager for mobile data,
        with the port's nx809j-gnss bridge for GeoClue.
      '';
    };
  };

  config = lib.mkIf mm {
    networking.modemmanager.enable = true;
    networking.modemmanager.package = p.modemmanager;
    # NetworkManager's keep-modems-through-suspend patch: ./network.nix.

    systemd.services.ModemManager = {
      # The modem stays up through s2idle and wakes the phone for calls and
      # data. The default hooks tear every modem down before each sleep and
      # probe it again after; the sleep policy sleeps for seconds at a time.
      # Quick mode only re-syncs state on resume.
      serviceConfig.ExecStart = [
        ""
        "${config.networking.modemmanager.package}/sbin/ModemManager --test-quick-suspend-resume"
      ];
      wantedBy = [ "multi-user.target" ];
      after = [ "nx809j-sim-provision.service" ];
      wants = [ "nx809j-sim-provision.service" ];
    };

    # The modem opens no SIM provisioning session by itself (Android's RIL
    # asks for it); ../device/nx809j-sim-provision opens one when none is.
    # dmail opens it itself.
    systemd.services.nx809j-sim-provision = {
      description = "Open the SIM's provisioning session on the modem";
      after = [
        "rmtfs.service"
        "tqftpserv.service"
      ];
      wants = [ "rmtfs.service" ];
      before = [ "ModemManager.service" ];
      path = [
        pkgs.libqmi
        pkgs.gawk
        pkgs.gnugrep
        pkgs.coreutils
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.bash}/bin/bash ${../device/nx809j-sim-provision}";
      };
    };
  };
}
