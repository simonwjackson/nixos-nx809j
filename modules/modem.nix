# Mobile data: ModemManager over QRTR/QMI, data through IPA
# (rmnet_ipa0 -> qmapmux0.0). Calls need Phonewave's dmail and callaudio
# instead, which conflict with ModemManager; they are not here.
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
in
{
  options.hardware.nx809j.modem.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Mobile data through ModemManager, with the fixes this modem needs.";
  };

  config = lib.mkIf (cfg.enable && cfg.modem.enable) {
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
