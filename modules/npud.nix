# Phonewave's npud (../pkgs/phonewave/npud.nix), the NPU daemon for games:
# FSR 4.1.1 INT8 upscaling and RIFE v4.22-lite frame generation, for
# denial-gaming's denial-ffx layer and Gamescope (docs/npu.md). npud serves
# the same protocol on two sockets:
#   - @denial-npud, the abstract socket: any local user may connect, as
#     upstream.
#   - /run/npud/socket, mode 0660, group fastrpc (`npu.users`): for clients
#     in sandboxes that block abstract sockets (Korri's nested sandbox
#     scopes them with Landlock, EPERM). npud sets the group and mode after
#     bind; RuntimeDirectory makes /run/npud (0755: the socket's own mode
#     decides who connects).
#
# The unit is upstream's services/dsp/npud/npud.service: root, the fastrpc
# and video groups, CacheDirectory, StateDirectory and RuntimeDirectory
# npud, restart on failure. Differences: the QNN runtime by store path (--qnn, upstream
# LD_LIBRARY_PATH=/usr/lib/qnn) and NixOS's DSP search path; it starts
# with the CDSP's FastRPC node, as cdsprpcd does (./npu.nix).
#
# Frame generation needs the RIFE weights. `frameGeneration.enable` builds
# them (../pkgs/npud-fg-weights, on `buildSystem`) and names them with
# --fg-weights, which npud reads before /var/lib/npud/fg_rife422_qnn.bin.
# Without weights INIT_FG answers ENOENT and FSR 4 still works.
#
# OCR models (`ocrModels.enable`, docs/npu.md "OCR models"): PP-OCRv6
# small as QNN context binaries for npud's CTX_LOAD (protocol 3;
# ../pkgs/npud-ocr-models, unfree, built on x86_64-linux); npud gets their
# directory with --models. With `ocrModels.cpuFallback` (default on) the
# system profile also holds ONNX Runtime's library, for clients that read
# on the CPU when npud is busy; the float models are always there:
#   /run/current-system/sw/share/ocr/ppocrv6s  det.onnx,
#       rec_{320,800,1600}.onnx, det.yml, rec.yml (free)
#   /run/current-system/sw/lib/libonnxruntime.so
# Needs an npud with protocol 3 (recompithecus/phonewave
# local/npud-context-binary): an older npud stops at --models.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  ncfg = cfg.npu.npud;
  fg = ncfg.frameGeneration;
  ocr = ncfg.ocrModels;
  photo = ncfg.photoModels;
  # QNN's offline HTP prepare runs on x86_64 only. The models are data for
  # the phone, so they build on an x86_64 builder whatever buildSystem is.
  modelPkgs = import pkgs.path {
    localSystem = "x86_64-linux";
    config.allowUnfreePredicate =
      p:
      builtins.elem (lib.getName p) [
        "npud-ocr-models"
        "npud-photo-models"
      ];
  };
  qnn = cfg.packages.qnn;
  sw = "/run/current-system/sw";
  device = "dev-fastrpc\\x2dcdsp.device";
  args = [
    "--cache /var/cache/npud"
    "--qnn ${qnn.tree}/lib/qnn"
    "--socket /run/npud/socket"
    "--socket-group fastrpc"
  ]
  ++ lib.optional fg.enable "--fg-weights ${fg.package}/share/npud/fg_rife422_qnn.bin"
  ++ lib.optional ocr.enable "--models ${ocr.package}/share/npud/models"
  ++ lib.optional photo.enable "--models ${photo.package}/share/npud/models";
in
{
  options.hardware.nx809j.npu.npud = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = cfg.npu.qnn.enable;
      defaultText = lib.literalExpression "config.hardware.nx809j.npu.qnn.enable";
      description = "Phonewave's npud, the NPU inference daemon for games (FSR 4 upscaling, RIFE frame generation).";
    };
    frameGeneration = {
      enable = lib.mkEnableOption ''
        npud's frame generation (RIFE v4.22-lite on the NPU). This builds
        the MIT-licensed weights with PyTorch on `hardware.nx809j.buildSystem`
        (docs/npu.md)'';
      package = lib.mkOption {
        type = lib.types.package;
        default = cfg.buildPackages.npudFgWeights;
        defaultText = lib.literalMD "Practical-RIFE v4.22-lite, exported by denial-gaming's export_rife422.py";
        description = "The weights: a package with share/npud/fg_rife422_qnn.bin (DFG422Q1).";
      };
    };
    photoModels = {
      enable = lib.mkEnableOption ''
        CLIP ViT-B/32 image and text encoders for photo search. QNN compiles
        the contexts for HTP v81 on x86_64. Never upload the weights, QNN
        outputs or system closure to a binary cache'';
      package = lib.mkOption {
        type = lib.types.package;
        default = modelPkgs.callPackage ../pkgs/npud-photo-models { };
        defaultText = lib.literalMD "CLIP ViT-B/32 for SM8850 (../pkgs/npud-photo-models)";
        description = "QNN contexts in share/npud/models and tokenizer in share/denial-photo-search.";
      };
    };
    ocrModels = {
      enable = lib.mkEnableOption ''
        OCR models for npud's context-binary requests: PP-OCRv6 small text
        detection and recognition as QNN HTP v81 context binaries. They are
        built with Qualcomm's QNN compiler on an x86_64 builder (unfree;
        never put them in a binary cache)'';
      package = lib.mkOption {
        type = lib.types.package;
        default = modelPkgs.callPackage ../pkgs/npud-ocr-models { onnxModels = ocr.onnxPackage; };
        defaultText = lib.literalMD "PP-OCRv6 small, det a8w8 and rec a16w8, for SM8850 (../pkgs/npud-ocr-models)";
        description = "A package with share/npud/models/*.bin (npud --models).";
      };
      onnxPackage = lib.mkOption {
        type = lib.types.package;
        default = modelPkgs.callPackage ../pkgs/npud-ocr-models/onnx.nix { };
        defaultText = lib.literalMD "PP-OCRv6 small, fixed-shape float ONNX (../pkgs/npud-ocr-models/onnx.nix)";
        description = "The float models and det.yml/rec.yml in share/ocr/ppocrv6s (free); the NPU build quantises them.";
      };
      cpuFallback = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          ONNX Runtime's libonnxruntime.so in the system profile (lib/), so
          an OCR client can run `onnxPackage`'s float models on the CPU when
          npud is busy or absent. `onnxPackage` itself is always installed:
          NPU clients need its rec.yml too.
        '';
      };
    };
  };

  config = lib.mkIf (cfg.enable && cfg.npu.enable) (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = fg.enable -> ncfg.enable;
            message = "hardware.nx809j.npu.npud.frameGeneration needs hardware.nx809j.npu.npud.enable.";
          }
          {
            assertion = photo.enable -> ncfg.enable;
            message = "hardware.nx809j.npu.npud.photoModels needs hardware.nx809j.npu.npud.enable.";
          }
          {
            assertion = ocr.enable -> ncfg.enable;
            message = "hardware.nx809j.npu.npud.ocrModels needs hardware.nx809j.npu.npud.enable.";
          }
        ];
      }
      (lib.mkIf ncfg.enable {
        assertions = [
          {
            assertion = cfg.npu.qnn.enable;
            message = "hardware.nx809j.npu.npud needs hardware.nx809j.npu.qnn.enable (the QNN runtime).";
          }
        ];

        # npud-test, upstream's client (PING, an FSR 4 session, timed runs).
        environment.systemPackages = [
          qnn.npud
        ]
        ++ lib.optional photo.enable photo.package
        ++ lib.optionals ocr.enable [
          ocr.package
          ocr.onnxPackage
        ]
        ++ lib.optional (ocr.enable && ocr.cpuFallback) pkgs.onnxruntime;
        # NixOS links only the listed share/ directories into
        # /run/current-system/sw; without this, share/ocr/ppocrv6s (rec.yml
        # for NPU clients, the float models for the CPU) is left out.
        environment.pathsToLink =
          lib.optional ocr.enable "/share/ocr" ++ lib.optional photo.enable "/share/denial-photo-search";

        systemd.services.npud = {
          # A missing photo model must not prevent OCR or games from starting.
          preStart = lib.mkIf photo.enable ''
            for file in ${photo.package}/share/npud/models/clip-vit-base-patch32-{vision,text}.bin \
                        ${photo.package}/share/denial-photo-search/{vocab.json,merges.txt}; do
              if ! test -r "$file" || ! test -s "$file"; then
                echo "<3>npud: photo search unavailable: missing or unreadable $file" >&2
              fi
            done
          '';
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
            RuntimeDirectory = "npud";
            RuntimeDirectoryMode = "0755";
            ExecStart = "${qnn.npud}/bin/npud ${lib.concatStringsSep " " args}";
            Restart = "on-failure";
            RestartSec = 2;
          };
        };
      })
    ]
  );
}
