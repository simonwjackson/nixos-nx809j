# dmail, Phonewave's modem service, owns the modem
# (hardware.nx809j.modem.stack = "dmail", the default). docs/modem.md.
#
# - Mobile data: dmail starts the session itself and owns its link,
#   rmnet_data0 on rmnet_ipa0, with the carrier DNS through
#   systemd-resolved. NetworkManager keeps Wi-Fi and leaves rmnet alone.
# - SMS, calls (call audio needs callaudio, not here), the SIM.
# - Location: the modem's GNSS engine (QMI LOC), with time and XTRA
#   injection, as org.dmail.Location1 and as NMEA on /run/dmail/nmea.sock
#   for GeoClue (./gnss.nix wires GeoClue to it).
#
# Clients on the bus (Denial's shell, Droidloom, the Messages app) need
# group `dmail`: add the phone's user to it.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
  on = cfg.enable && cfg.modem.enable && cfg.modem.stack == "dmail";
in
{
  options.hardware.nx809j.modem = {
    apn = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "fast.t-mobile.com";
      description = ''
        The internet APN for dmail (/etc/dmail/apn.toml). Null: dmail takes
        it from mobile-broadband-provider-info by the SIM's home network,
        else the modem's default profile.
      '';
    };
    deviceFile = lib.mkOption {
      type = lib.types.path;
      default = p.dmail.deviceFile;
      defaultText = lib.literalMD "Phonewave's `devices/nx809j/boot/tail/dmail/device.toml`";
      description = ''
        dmail's device file (/etc/dmail/device.toml): the data port and,
        with `[ims]`, VoLTE. On Phonewave it comes in the boot image's tail.
      '';
    };
  };

  config = lib.mkIf on {
    assertions = [
      {
        assertion = !config.networking.modemmanager.enable;
        message = "hardware.nx809j.modem.stack = \"dmail\" owns the modem; ModemManager must stay off (or choose stack \"modemmanager\").";
      }
    ];

    # NetworkManager turns ModemManager on by default; dmail replaces it.
    networking.modemmanager.enable = lib.mkOverride 900 false;

    users.groups.dmail = { };
    services.dbus.packages = [ p.dmail ];
    systemd.packages = [ p.dmail ];
    environment.systemPackages = [ p.dmail ];

    environment.etc."dmail/device.toml".source = cfg.modem.deviceFile;
    environment.etc."dmail/apn.toml" = lib.mkIf (cfg.modem.apn != null) {
      text = ''
        apn = "${cfg.modem.apn}"
      '';
    };

    # Cellular DNS goes to resolved per link (DESIGN.md, Mobile data).
    services.resolved.enable = lib.mkDefault true;

    systemd.services.dmail = {
      wantedBy = [ "multi-user.target" ];
      # Restarted after the new units are loaded, not stopped before and
      # started after: clients call dmail all the time, and a call while it
      # was stopped started it again through bus activation (org.dmail's
      # SystemdService) before systemd reloaded, on the old binary.
      stopIfChanged = false;
      after = [
        "rmtfs.service"
        "tqftpserv.service"
        "systemd-resolved.service"
      ];
      wants = [ "rmtfs.service" ];
      # curl fetches the GNSS engine's predicted orbits (XTRA).
      path = [ pkgs.curl ];
      restartTriggers = [
        config.environment.etc."dmail/device.toml".source
      ]
      ++ lib.optional (cfg.modem.apn != null) config.environment.etc."dmail/apn.toml".text;
    };
  };
}
