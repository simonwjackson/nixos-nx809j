# The under-display fingerprint sensor (Goodix GUM5228, ultrasonic) with
# Phonewave's stack (../pkgs/fingerprint, docs/fingerprint.md): fprintd on
# libfprint's uff driver, the Goodix worker, the Gatekeeper PIN provider and
# secure storage. Denial finds it through fprintd, /run/gatekeeper/worker.sock
# and /etc/denial/fingerprint.json.
#
# What Phonewave's boot tail carries for the phone (fingerprint/sensor.conf,
# firmware/goodix/goodixfp64.elf, denial/fingerprint.json) is staged in
# /run/phonewave-fingerprint/tail, and the programs the helper starts in
# /run/phonewave-fingerprint/programs, as root's own single-link files.
#
# Writes: persist's data/ (secure storage's protected files, as stock does)
# and RPMB commits through the Goodix trusted app. The factory calibration
# (persist goodix/) is copied once and only read.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  fcfg = cfg.fingerprint;
  fp = cfg.packages.fingerprint.override { kernelSource = cfg.kernel.source; };
  # The sensor's control node: the mainline port's goodix-tee-fp, or
  # linux-perpetua's tee-fp (../pkgs/fingerprint).
  controlNode = if cfg.kernel.source == "perpetua" then "/dev/tee_fp" else "/dev/goodix_fp";
  lib' = "${fp.stack}/lib/phonewave-fingerprint";
  run = "/run/phonewave-fingerprint";
  tail = fp.tail fcfg.firmware;

  # Copies the tail and the programs to /run as root's own files.
  stage = pkgs.writeShellScript "phonewave-fingerprint-stage" ''
    set -eu
    PATH=${lib.makeBinPath [ pkgs.coreutils ]}
    rm -rf ${run}/tail ${run}/programs
    install -d -m 0755 ${run}/tail/fingerprint ${run}/tail/firmware/goodix ${run}/tail/denial ${run}/programs
    install -m 0644 ${tail}/fingerprint/sensor.conf ${run}/tail/fingerprint/
    install -m 0644 ${tail}/firmware/goodix/goodixfp64.elf ${run}/tail/firmware/goodix/
    install -m 0644 ${tail}/denial/fingerprint.json ${run}/tail/denial/
    install -m 0755 ${lib'}/goodix-worker ${lib'}/touch ${run}/programs/
  '';

  calibration = pkgs.writeShellScript "phonewave-fingerprint-calibration" ''
    PATH=${
      lib.makeBinPath [
        pkgs.bash
        pkgs.coreutils
        pkgs.util-linux
        pkgs.gawk
        pkgs.findutils
      ]
    }
    exec bash ${lib'}/calibration "$@"
  '';

  hardening = {
    NoNewPrivileges = true;
    ProtectHome = true;
    ProtectSystem = "strict";
    LimitCORE = 0;
  };
in
{
  options.hardware.nx809j.fingerprint = {
    enable = lib.mkEnableOption "the under-display fingerprint sensor (needs bootChain.via = \"abl\")";
    firmwareHash = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "sha256 of nx809j-goodixfp64.tar.gz, the Goodix trusted app from the phone's modem partition (docs/fingerprint.md).";
    };
    firmware = lib.mkOption {
      type = lib.types.package;
      default = cfg.buildPackages.goodixFirmware fcfg.firmwareHash;
      defaultText = lib.literalMD "assembled from the tarball with `firmwareHash`";
      description = "goodixfp64.elf, the Goodix trusted app.";
    };
    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Users in the gatekeeper group: Denial's lock PIN and fingerprint settings use the PIN provider.";
    };
  };

  config = lib.mkIf (cfg.enable && fcfg.enable) {
    assertions = [
      {
        assertion = cfg.bootChain.via == "abl" || cfg.bootChain.via == "perpetua-abl";
        message = "hardware.nx809j.fingerprint needs hardware.nx809j.bootChain.via = \"abl\" or \"perpetua-abl\": only ABL sets KeyMint up.";
      }
      {
        assertion = fcfg.firmwareHash != null;
        message = "hardware.nx809j.fingerprint.firmwareHash is not set (docs/fingerprint.md).";
      }
    ];

    services.fprintd = {
      enable = true;
      package = fp.fprintd;
    };

    users.groups.gatekeeper.members = fcfg.users;

    # Denial reads only a regular file: copy it on each boot.
    systemd.tmpfiles.rules = [
      "d ${run} 0700 root root -"
      "r /etc/denial/fingerprint.json"
      "C /etc/denial/fingerprint.json - - - - ${tail}/denial/fingerprint.json"
    ];

    # Persist, read-write, for secure storage; only units that need it
    # (RequiresMountsFor=/run/persist) mount it.
    systemd.mounts = [
      {
        what = "/dev/disk/by-partlabel/persist";
        where = "/run/persist";
        type = "ext4";
        options = "rw,nosuid,nodev,noexec";
        mountConfig.DirectoryMode = "0700";
      }
    ];

    systemd.services.phonewave-fingerprint-stage = {
      description = "Fingerprint sensor description and programs for fprintd";
      after = [ "systemd-tmpfiles-setup.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = stage;
      };
    };

    systemd.services.phonewave-fingerprint-calibration = {
      description = "Fingerprint sensor calibration from the phone's partition";
      requires = [ "phonewave-fingerprint-stage.service" ];
      after = [
        "local-fs.target"
        "run-persist.mount"
        "phonewave-fingerprint-stage.service"
      ];
      before = [ "fprintd.service" ];
      unitConfig.ConditionPathExists = "!/var/lib/phonewave-fingerprint/calibration";
      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "phonewave-fingerprint";
        StateDirectoryMode = "0700";
        ExecStart = calibration;
      };
    };

    systemd.services.goodix-secure-storage = {
      description = "Goodix protected-file storage and RPMB callbacks";
      wantedBy = [ "multi-user.target" ];
      before = [ "fprintd.service" ];
      wants = [ "phonewave-fingerprint-calibration.service" ];
      after = [ "phonewave-fingerprint-calibration.service" ];
      unitConfig.RequiresMountsFor = "/run/persist";
      serviceConfig = hardening // {
        Type = "notify";
        NotifyAccess = "main";
        ExecStart = "${lib'}/goodix-secure-storage";
        StateDirectory = "goodix-secure-storage phonewave-fingerprint/templates";
        StateDirectoryMode = "0700";
        UMask = "0077";
        TimeoutStartSec = 15;
        TimeoutStopSec = 5;
        ReadWritePaths = "-/run/persist/data";
        RestrictAddressFamilies = "AF_UNIX";
      };
    };

    # The phone's PIN provider, which Denial finds by this socket.
    systemd.sockets.goodix-gatekeeper = {
      description = "Gatekeeper PIN requests for the phone's user";
      wantedBy = [ "sockets.target" ];
      socketConfig = {
        ListenStream = "/run/gatekeeper/worker.sock";
        DirectoryMode = "0755";
        SocketUser = "root";
        SocketGroup = "gatekeeper";
        SocketMode = "0660";
        Accept = true;
        MaxConnections = 4;
        RemoveOnStop = true;
      };
    };
    systemd.services."goodix-gatekeeper@" = {
      description = "One Gatekeeper PIN request";
      requires = [ "goodix-secure-storage.service" ];
      after = [ "goodix-secure-storage.service" ];
      serviceConfig = hardening // {
        Type = "exec";
        ExecStart = "${lib'}/goodix-gatekeeper-worker";
        StandardInput = "socket";
        StandardOutput = "inherit";
        StandardError = "journal";
        TimeoutStartSec = 35;
        RuntimeMaxSec = 35;
        LimitMEMLOCK = "1M";
        StateDirectory = "goodix-gatekeeper";
        StateDirectoryMode = "0700";
      };
    };

    # Phonewave's drop-in (services/fingerprint/uff/system/fprintd.conf),
    # with this kernel's control node and the staged tail.
    systemd.services.fprintd = {
      requires = [
        "goodix-secure-storage.service"
        "phonewave-fingerprint-stage.service"
      ];
      wants = [ "phonewave-fingerprint-calibration.service" ];
      after = [
        "goodix-secure-storage.service"
        "phonewave-fingerprint-stage.service"
        "phonewave-fingerprint-calibration.service"
      ];
      serviceConfig = {
        StateDirectory = "phonewave-fingerprint";
        ReadWritePaths = [ "-${run}" ];
        DeviceAllow = [
          "/dev/tee0 rw"
          "${controlNode} rw"
          "/dev/dma_heap/system rw"
          "char-input r"
        ];
        RestrictRealtime = false;
      };
    };
  };
}
