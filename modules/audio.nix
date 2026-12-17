# Audio: the port's UCM profile, the AudioReach topology, the ADSP's audio
# PD (hexagonrpcd) and PipeWire. From the port's device/rootfs:
#   usr/share/alsa/ucm2/...                      UCM profile
#   usr/lib/modules-load.d/nx809j-audio.conf     LPASS macros, SoundWire
#   usr/lib/systemd/system/nx809j-audio-hexagonrpcd.service
#   usr/share/wireplumber/wireplumber.conf.d/50-nx809j-roles.conf
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
  # The ADSP's voice modules from Android's vendor/dsp/adsp, in the phone's
  # own firmware (the port's /usr/share/qcom/kaanapali/Nubia/NX809J-audio).
  audioRoot = "${cfg.firmware.package}/share/qcom/kaanapali/Nubia/NX809J-audio";
  # Only people's user managers run PipeWire: root's manager on an SSH
  # login would open the card first.
  people = {
    wantedBy = [ "default.target" ];
    unitConfig.ConditionUser = lib.mkDefault "!@system";
  };
in
{
  # On linux-perpetua, ./perpetua-audio.nix (Phonewave's audio) instead.
  config = lib.mkIf (cfg.enable && cfg.kernel.source != "perpetua") {
    # Without it some boots had no sound card: the codec macros and
    # SoundWire controllers were never requested.
    environment.etc."modules-load.d/nx809j-audio.conf".source =
      p.portRootfs "usr/lib/modules-load.d/nx809j-audio.conf";

    # Serves the ADSP's voice modules (Fluence) to its audio PD.
    systemd.services.nx809j-audio-hexagonrpcd = {
      description = "RedMagic 11 Pro audio PD modules for the ADSP (hexagonrpcd)";
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExists = "${audioRoot}/dsp";
      serviceConfig = {
        Type = "exec";
        ExecStart = "${p.hexagonrpc}/bin/hexagonrpcd -f /dev/fastrpc-adsp-secure -d adsp -a -R ${audioRoot}";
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

    # The port's role sinks (the call sink does not supply telephony).
    services.pipewire.wireplumber.configPackages = [
      (pkgs.runCommand "nx809j-wireplumber-roles" { } ''
        install -Dm644 ${p.portRootfs "usr/share/wireplumber/wireplumber.conf.d/50-nx809j-roles.conf"} \
          $out/share/wireplumber/wireplumber.conf.d/50-nx809j-roles.conf
      '')
    ];

    security.rtkit.enable = lib.mkDefault true;
    services.pipewire = {
      enable = lib.mkDefault true;
      alsa.enable = lib.mkDefault true;
      pulse.enable = lib.mkDefault true;
      wireplumber.enable = lib.mkDefault true;
    };
    environment.sessionVariables.ALSA_CONFIG_UCM2 = "${p.ucm2}";
    systemd.user.services.wireplumber = people // {
      environment.ALSA_CONFIG_UCM2 = "${p.ucm2}";
    };
    systemd.user.services.pipewire = people // {
      environment.ALSA_CONFIG_UCM2 = "${p.ucm2}";
    };
    systemd.user.services.pipewire-pulse.unitConfig.ConditionUser = lib.mkDefault "!@system";
  };
}
