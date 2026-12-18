# Audio and calls on linux-perpetua (docs/perpetua.md, "Calls"), as
# Phonewave runs the NX809J (devices/nx809j/README.md, "Audio"):
#
#   - the topology and the voice call profile in the firmware;
#   - Phonewave's UCM (HiFi and "Voice Call");
#   - adsprpcd's audio domain with the stock DSP modules (Fluence for calls),
#     in place of the mainline port's hexagonrpcd audio PD;
#   - callaudio in each person's session: it puts the card on "Voice Call"
#     while dmail has a call;
#   - PipeWire with Phonewave's WirePlumber rules (software volume).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  pa = cfg.perpetuaAudio;
  audioRoot = "${cfg.firmware.package}/share/qcom/kaanapali/Nubia/NX809J-audio";
  wpConf = "${cfg.packages.phonewaveImage}/usr/share/wireplumber/wireplumber.conf.d";
  people = {
    wantedBy = [ "default.target" ];
    unitConfig.ConditionUser = lib.mkDefault "!@system";
  };
  adsp = "dev-fastrpc\\x2dadsp\\x2dsecure.device";
in
{
  options.hardware.nx809j.audio.acdbHash = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    description = ''
      sha256 of the phone's stock MTP_canoe_wsa884x_acdb_cal.acdb (vendor
      partition, etc/acdbdata/canoe_mtp_wsa884x), added to the store by hash.
      Phonewave's voicegen makes the voice call profile from it. Null: no
      profile, no calls (docs/perpetua.md).
    '';
  };

  config = lib.mkIf (cfg.enable && cfg.kernel.source == "perpetua") {
    warnings = lib.optional (pa.voiceProfile == null) ''
      hardware.nx809j.audio.acdbHash is not set: no voice call profile, so
      calls have no audio (docs/perpetua.md, "Calls").
    '';

    hardware.firmware = [ pa.topology ] ++ lib.optional (pa.voiceProfile != null) pa.voiceProfile;

    # The audio domain loads the stock modules (Fluence) at call start.
    systemd.services.adsprpcd-audiopd = {
      description = "ADSP audio domain listener (adsprpcd audiopd)";
      wantedBy = [ "multi-user.target" ];
      after = [ adsp ];
      wants = [ adsp ];
      unitConfig.ConditionPathExists = "${audioRoot}/dsp/adsp";
      environment.ADSP_LIBRARY_PATH = "${audioRoot}/dsp/adsp";
      serviceConfig = {
        Type = "exec";
        ExecStart = "${cfg.packages.fastrpc}/bin/adsprpcd audiopd";
        Restart = "on-failure";
        RestartSec = 5;
        RestartPreventExitStatus = "2 32";
      };
    };

    environment.systemPackages = [ pa.callaudio ];
    services.dbus.packages = [ pa.callaudio ];
    systemd.packages = [ pa.callaudio ];
    # Only the phone's people talk to dmail (group dmail); another account's
    # callaudio (Korri's) was refused by dmail's bus policy.
    systemd.user.services.callaudio = people // {
      environment.ALSA_CONFIG_UCM2 = "${pa.ucm2}";
      unitConfig = people.unitConfig // {
        ConditionGroup = "dmail";
      };
    };

    services.pipewire.wireplumber.configPackages = [
      (pkgs.runCommand "nx809j-phonewave-wireplumber" { } ''
        mkdir -p $out/share/wireplumber/wireplumber.conf.d
        cp ${wpConf}/51-phone-audio.conf ${wpConf}/53-call-sink-running.conf \
          $out/share/wireplumber/wireplumber.conf.d/
      '')
    ];

    security.rtkit.enable = lib.mkDefault true;
    services.pipewire = {
      enable = lib.mkDefault true;
      alsa.enable = lib.mkDefault true;
      pulse.enable = lib.mkDefault true;
      wireplumber.enable = lib.mkDefault true;
    };
    environment.sessionVariables.ALSA_CONFIG_UCM2 = "${pa.ucm2}";
    systemd.user.services.wireplumber = people // {
      environment.ALSA_CONFIG_UCM2 = "${pa.ucm2}";
    };
    systemd.user.services.pipewire = people // {
      environment.ALSA_CONFIG_UCM2 = "${pa.ucm2}";
    };
    systemd.user.services.pipewire-pulse.unitConfig.ConditionUser = lib.mkDefault "!@system";
  };
}
