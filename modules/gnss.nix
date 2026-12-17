# GNSS for GeoClue: the modem's QMI LOC engine as NMEA over a local socket.
#
# - stack "dmail": dmail serves /run/dmail/nmea.sock (group geoclue) and
#   runs the engine while GeoClue reads, with time and XTRA injection.
# - stack "modemmanager": the port's nx809j-gnss bridge serves
#   /run/nx809j-gnss/nmea.sock. ModemManager keeps mobile data; its GPS
#   sources stay off, since both would share the modem.
#
# Wi-Fi location stays NixOS's (services.geoclue2.enableWifi): dmail's
# Location1.SetWifiLocation writes a GeoClue drop-in this module does not
# link, so it has no effect here.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  dmail = cfg.modem.enable && cfg.modem.stack == "dmail";
  socket = if dmail then "/run/dmail/nmea.sock" else "/run/nx809j-gnss/nmea.sock";
  # Keep the stock D-Bus registration and change only the executable. A
  # configured Unix socket must suppress LAN discovery.
  geoclue = pkgs.geoclue2.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/gclue-nmea-source.c --replace-fail \
        '        if (priv->avahi_client) {' \
        '        if (gclue_config_get_nmea_socket (gclue_config_get_singleton ()) != NULL)
                      return;

              if (priv->avahi_client) {'
    '';
  });
in
{
  options.hardware.nx809j.gnss.enable = lib.mkOption {
    type = lib.types.bool;
    default = config.services.geoclue2.enable;
    defaultText = lib.literalExpression "config.services.geoclue2.enable";
    description = "Feed the modem's GNSS to GeoClue.";
  };

  config = lib.mkIf (cfg.enable && cfg.gnss.enable) (
    lib.mkMerge [
      {
        services.geoclue2.enableNmea = true;
        environment.etc."geoclue/conf.d/90-nx809j-gnss.conf".text = ''
          [network-nmea]
          enable=true
          nmea-socket=${socket}

          [ip]
          enable=false
        '';
        systemd.services.geoclue.serviceConfig.ExecStart = [
          ""
          "${geoclue}/libexec/geoclue"
        ];
      }

      (lib.mkIf (!dmail) {
        systemd.services.nx809j-gnss = {
          description = "NX809J modem GNSS for GeoClue";
          after = [ "rmtfs.service" ];
          serviceConfig = {
            Type = "notify";
            ExecStart = "${pkgs.python3}/bin/python3 ${cfg.packages.gnss}/libexec/nx809j-gnss";
            Restart = "on-failure";
            RestartSec = 5;
            RuntimeDirectory = "nx809j-gnss";
            ProtectSystem = "strict";
            ProtectHome = true;
            NoNewPrivileges = true;
            RestrictAddressFamilies = [
              "AF_UNIX"
              "AF_QIPCRTR"
            ];
          };
        };
        systemd.services.geoclue = {
          wants = [ "nx809j-gnss.service" ];
          after = [ "nx809j-gnss.service" ];
        };
      })
    ]
  );
}
