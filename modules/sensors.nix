# Sensors and vibration through Phonewave's services.
#
# Sensors: the ADSP reads its private sensor configuration (the phone's
# registry, in its firmware) over FastRPC from hexagonrpcd; steinerd then
# serves light, proximity and orientation as org.steinerd.Sensors1 on the
# system bus. The kernel creates /dev/fastrpc-adsp-secure only after the
# ADSP boots, so udev starts hexagonrpcd at that device's first event.
#
# Vibration: hapticd (org.hapticd.Haptics1) drives the AW86938 motor
# through evdev force feedback, with Phonewave's config and udev rule.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
  sensorRoot = "${cfg.firmware.package}/share/qcom/kaanapali/Nubia/NX809J";
  fastrpc = "dev-fastrpc\\x2dadsp\\x2dsecure.device";
  motor = "dev-hapticd\\x2dbuiltin.device";
  hapticRules = pkgs.runCommand "nx809j-hapticd-rules" { } ''
    install -Dm644 ${p.phonewaveRootfs}/usr/lib/udev/rules.d/70-hapticd-aw86927-haptics.rules \
      $out/lib/udev/rules.d/70-hapticd-aw86927-haptics.rules
  '';
in
{
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      p.steinerd
      p.hapticd
    ];
    services.dbus.packages = [
      p.steinerd
      p.hapticd
    ];
    systemd.packages = [
      p.steinerd
      p.hapticd
    ];
    systemd.services.steinerd.wantedBy = [ "multi-user.target" ];

    services.udev.packages = [ hapticRules ];
    # hapticd finds tagged motors once, at start; the motor appears about
    # 0.5 s after multi-user units start. Start it from the motor's device.
    services.udev.extraRules = ''
      ACTION=="add", KERNEL=="fastrpc-adsp-secure", TAG+="systemd", ENV{SYSTEMD_WANTS}+="nx809j-sensors-hexagonrpcd.service"
      ACTION!="remove", SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="aw86927-haptics", TAG+="systemd", ENV{SYSTEMD_ALIAS}="/dev/hapticd-builtin", ENV{SYSTEMD_WANTS}+="hapticd.service"
    '';
    systemd.services.hapticd = {
      requires = [ motor ];
      after = [ motor ];
    };
    environment.etc."hapticd/config.json".source = "${p.phonewaveRootfs}/etc/hapticd/config.json";

    # As the port's fedora/phonewave-nx809j service: no write access to the
    # firmware or persist, and no ADSP restart on failure.
    systemd.services.nx809j-sensors-hexagonrpcd = {
      description = "RedMagic 11 Pro sensor registry for the ADSP (hexagonrpcd)";
      bindsTo = [ fastrpc ];
      after = [ fastrpc ];
      before = [ "steinerd.service" ];
      unitConfig.ConditionPathExists = "${sensorRoot}/sensors";
      serviceConfig = {
        Type = "exec";
        ExecStart = "${p.hexagonrpc}/bin/hexagonrpcd -f /dev/fastrpc-adsp-secure -d adsp -s -R ${sensorRoot}";
        Restart = "always";
        RestartSec = 1;
        PrivateDevices = true;
        DevicePolicy = "closed";
        DeviceAllow = "/dev/fastrpc-adsp-secure rw";
        BindPaths = "/dev/fastrpc-adsp-secure";
        ProtectSystem = "strict";
        ProtectHome = true;
        NoNewPrivileges = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        PrivateTmp = true;
      };
    };
  };
}
