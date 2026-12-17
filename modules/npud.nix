# Phonewave's npud (../pkgs/phonewave/npud.nix), the NPU daemon for games:
# FSR 4.1.1 INT8 upscaling and RIFE v4.22-lite frame generation over the
# abstract socket @denial-npud, for denial-gaming's denial-ffx layer
# (docs/npu.md). Any local user may connect, as upstream.
#
# The unit is upstream's services/dsp/npud/npud.service: root, the fastrpc
# and video groups, CacheDirectory and StateDirectory npud, restart on
# failure. Differences: the QNN runtime by store path (--qnn, upstream
# LD_LIBRARY_PATH=/usr/lib/qnn) and NixOS's DSP search path; it starts
# with the CDSP's FastRPC node, as cdsprpcd does (./npu.nix).
#
# Frame generation needs /var/lib/npud/fg_rife422_qnn.bin, which this
# module does not make (docs/npu.md says why); without it INIT_FG answers
# ENOENT and FSR 4 still works.
{
  config,
  lib,
  ...
}:
let
  cfg = config.hardware.nx809j;
  qnn = cfg.packages.qnn;
  sw = "/run/current-system/sw";
  device = "dev-fastrpc\\x2dcdsp.device";
in
{
  options.hardware.nx809j.npu.npud.enable = lib.mkOption {
    type = lib.types.bool;
    default = cfg.npu.qnn.enable;
    defaultText = lib.literalExpression "config.hardware.nx809j.npu.qnn.enable";
    description = "Phonewave's npud, the NPU inference daemon for games (FSR 4 upscaling, RIFE frame generation).";
  };

  config = lib.mkIf (cfg.enable && cfg.npu.enable && cfg.npu.npud.enable) {
    assertions = [
      {
        assertion = cfg.npu.qnn.enable;
        message = "hardware.nx809j.npu.npud needs hardware.nx809j.npu.qnn.enable (the QNN runtime).";
      }
    ];

    # npud-test, upstream's client (PING, an FSR 4 session, timed runs).
    environment.systemPackages = [ qnn.npud ];

    systemd.services.npud = {
      description = "Hexagon NPU inference daemon";
      wantedBy = [ "multi-user.target" ];
      after = [
        "cdsprpcd.service"
        device
      ];
      bindsTo = [ device ];
      unitConfig.ConditionPathExists = "/dev/fastrpc-cdsp";
      environment.ADSP_LIBRARY_PATH = "${sw}/lib/qnn/dsp;${sw}/lib/rfsa/adsp;${sw}/lib/dsp";
      serviceConfig = {
        Type = "simple";
        SupplementaryGroups = [
          "fastrpc"
          "video"
        ];
        CacheDirectory = "npud";
        StateDirectory = "npud";
        ExecStart = "${qnn.npud}/bin/npud --cache /var/cache/npud --qnn ${qnn.tree}/lib/qnn";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
