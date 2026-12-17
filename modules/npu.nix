# The CDSP (the NPU's processor) and FastRPC to it.
#
# The kernel boots the CDSP (patch 0021); its FastRPC node gives
# /dev/fastrpc-cdsp and /dev/fastrpc-cdsp-secure. Qualcomm's open fastrpc
# (../pkgs/fastrpc.nix) runs cdsprpcd, the listener of the CDSP's root
# process, and gives libcdsprpc to programs. A user process on the CDSP runs
# in a shell, fastrpc_shell_3 (signed) or fastrpc_shell_unsigned_3, which are
# Qualcomm-signed files of the phone's stock dsp partition, in the phone's
# own firmware (share/qcom/.../NX809J-npu). This module links them to
# /run/current-system/sw/lib/rfsa/adsp, the first directory libcdsprpc
# searches.
#
# Only the CDSP, as Phonewave's fastrpc package does: hexagonrpcd keeps the
# ADSP (./audio.nix, ./sensors.nix); upstream's 60-fastrpc.rules would start
# adsprpcd on the ADSP's node.
#
# Access: /dev/fastrpc-cdsp is root:fastrpc 0640 (libcdsprpc opens it read-only);
# `npu.users` join the group. A group, not a udev uaccess tag: uaccess
# follows the active seat session only, and the phone's NPU users include
# services and nested sessions (Korri's games run as their own user). The
# secure node stays root-only.
#
# Status: nx809j-npu-status (../device/nx809j-npu-status.py), for the user
# who runs it. Smoke test, as root: fastrpc_test -d 3 -U 1 -t linux -a v75
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  fastrpc = cfg.packages.fastrpc;

  # The stock dsp/cdsp directory: the shells and the stock skeletons.
  cdspLibs = pkgs.runCommand "nx809j-cdsp-dsp-libs" { } ''
    mkdir -p $out/lib/rfsa
    ln -s ${cfg.firmware.package}/share/qcom/kaanapali/Nubia/NX809J-npu/dsp/cdsp $out/lib/rfsa/adsp
  '';

  # The kernel creates the node when the CDSP's FastRPC GLINK channel opens,
  # after remoteproc booted the CDSP. Start at that device event.
  device = "dev-fastrpc\\x2dcdsp.device";

  status = pkgs.writers.writePython3Bin "nx809j-npu-status" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ../device/nx809j-npu-status.py);
in
{
  options.hardware.nx809j.npu = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "FastRPC to the CDSP (Qualcomm fastrpc, cdsprpcd). Programs that use it join the fastrpc group.";
    };
    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "alice" ];
      description = "Users who may use the NPU: they join the fastrpc group, which opens /dev/fastrpc-cdsp.";
    };
  };

  config = lib.mkIf (cfg.enable && cfg.npu.enable) {
    environment.systemPackages = [
      fastrpc
      cdspLibs
      status
    ];

    users.users = lib.genAttrs cfg.npu.users (_: {
      extraGroups = [ "fastrpc" ];
    });

    # Upstream's sysusers group; programs that use the CDSP join it.
    users.groups.fastrpc = { };

    # Upstream's rule for the CDSP only (files/60-fastrpc.rules).
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="misc", KERNEL=="fastrpc-cdsp", OWNER="root", GROUP="fastrpc", MODE="0640", TAG+="systemd", ENV{SYSTEMD_WANTS}+="cdsprpcd.service"
      ACTION=="add", SUBSYSTEM=="misc", KERNEL=="fastrpc-cdsp-secure", TAG+="systemd", ENV{SYSTEMD_WANTS}+="cdsprpcd.service"
    '';

    # Upstream's files/cdsprpcd.service.in, bound to the node.
    systemd.services.cdsprpcd = {
      description = "Default listener for the CDSP's root process (cdsprpcd)";
      bindsTo = [ device ];
      after = [ device ];
      unitConfig.ConditionPathExists = "/dev/fastrpc-cdsp";
      serviceConfig = {
        Type = "exec";
        ExecStart = "${fastrpc}/bin/cdsprpcd";
        Restart = "on-failure";
        RestartSec = 5;
        RestartForceExitStatus = "SIGTERM";
        # AEE_EITEMBUSY: another listener holds the root process.
        RestartPreventExitStatus = 32;
        DevicePolicy = "closed";
        DeviceAllow = [
          "/dev/fastrpc-cdsp rw"
          "/dev/fastrpc-cdsp-secure rw"
          "/dev/dma_heap/system rw"
        ];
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
