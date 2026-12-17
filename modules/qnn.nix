# The QNN runtime system-wide (docs/npu.md): any program that wants the NPU
# (QNN HTP) finds it, with no setup.
#
#   /run/current-system/sw/lib/qnn    libQnnHtp, libQnnSystem, the HTP
#                                     stubs, libQnnGpu, libGenie, ONNX
#                                     Runtime's QNN EP, libcdsprpc
#   /run/current-system/sw/lib/qnn/dsp
#   /run/current-system/sw/lib/dsp    the Hexagon skeletons (v81 for this CDSP)
#   /usr/lib/qnn                      a link to the first, the path upstream
#                                     software (npud, Phonewave) expects
#
# ADSP_LIBRARY_PATH (semicolons: libcdsprpc's separator) names the skeleton
# directories in every login session (environment.sessionVariables, also
# the user manager's) and every system service (systemd's
# DefaultEnvironment). ONNX Runtime's QNN EP sets ADSP_LIBRARY_PATH to an
# empty value when it is unset, so the variable is needed, not only the
# default search path.
#
# The runtime and the headers are Qualcomm's (unfree). Enabling this option
# accepts Qualcomm's licence for them: the module builds them from a package
# set that allows exactly those packages. Never push them to a binary cache.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  qcfg = cfg.npu.qnn;
  qnn = cfg.packages.qnn;
  sw = "/run/current-system/sw";
  adspPath = lib.concatStringsSep ";" [
    "${sw}/lib/qnn/dsp"
    "${sw}/lib/rfsa/adsp"
    "${sw}/lib/dsp"
  ];
in
{
  options.hardware.nx809j.npu.qnn = {
    enable = lib.mkEnableOption ''
      Qualcomm's QNN runtime for the NPU (HTP), system-wide, from the
      onnxruntime-qnn wheel. This accepts Qualcomm's licence for the QNN
      libraries and headers (unfree)'';
    python = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Python 3 with ONNX Runtime and its QNN execution provider
        (`import onnxruntime, onnxruntime_qnn`) in the system packages,
        and nx809j-npu-onnx-demo.
      '';
    };
  };

  config = lib.mkIf (cfg.enable && cfg.npu.enable && qcfg.enable) {
    environment.systemPackages = [
      qnn.tree
    ]
    ++ lib.optionals qcfg.python [
      qnn.python
      qnn.demo
    ];

    environment.sessionVariables.ADSP_LIBRARY_PATH = adspPath;
    systemd.settings.Manager.DefaultEnvironment = ''"ADSP_LIBRARY_PATH=${adspPath}"'';

    systemd.tmpfiles.rules = [ "L+ /usr/lib/qnn - - - - ${sw}/lib/qnn" ];

    # Programs from outside Nix load libraries through nix-ld, when on.
    programs.nix-ld.libraries = lib.mkIf config.programs.nix-ld.enable [ qnn.flat ];
  };
}
