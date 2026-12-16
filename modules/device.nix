# The phone's base services, from the port's device/rootfs: the modem's
# remote file system, the QRTR TFTP server, the Bluetooth address, the
# DSP recovery rules, deep idle, zram, the GPU, the charge limit.
#
# No partition is written. rmtfs serves copies of the modem's file system
# from /var/lib/rmtfs; the copies are made once from modemst1, modemst2, fsc
# and fsg, which are only read. persist is only read (debugfs -c, no mount).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
  files = pkgs.runCommand "nx809j-device-files" { } ''
    install -Dm644 ${p.portRootfs "usr/lib/udev/rules.d/80-nx809j-modem-recovery.rules"} \
      $out/lib/udev/rules.d/80-nx809j-modem-recovery.rules
    install -Dm644 ${p.portRootfs "usr/lib/udev/rules.d/80-nx809j-adsp-recovery.rules"} \
      $out/lib/udev/rules.d/80-nx809j-adsp-recovery.rules
    install -Dm644 ${p.portRootfs "usr/lib/tmpfiles.d/nx809j-cpuidle.conf"} \
      $out/lib/tmpfiles.d/nx809j-cpuidle.conf
  '';
in
{
  config = lib.mkIf cfg.enable {
    # --- Modem file system: rmtfs from copies ------------------------------
    systemd.services.nx809j-rmtfs-copies = {
      description = "Copies of the modem file system partitions for rmtfs";
      after = [
        "local-fs.target"
        "systemd-udevd.service"
      ];
      before = [ "rmtfs.service" ];
      unitConfig.DefaultDependencies = false;
      path = [ pkgs.coreutils ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.runtimeShell} ${p.portRootfs "usr/libexec/nx809j-rmtfs-copies"}";
      };
    };

    # rmtfs.service with the port's drop-in merged in: serve the copies
    # (-o /var/lib/rmtfs), never the partitions (no -P), and start the
    # modem once ready (-s).
    systemd.services.rmtfs = {
      description = "Qualcomm remotefs service";
      wantedBy = [ "multi-user.target" ];
      requires = [ "nx809j-rmtfs-copies.service" ];
      after = [ "nx809j-rmtfs-copies.service" ];
      before = [ "NetworkManager.service" ];
      unitConfig.ConditionPathExists = "/dev/qcom_rmtfs_mem1";
      serviceConfig = {
        ExecStart = "${pkgs.rmtfs}/bin/rmtfs -s -o /var/lib/rmtfs";
        Restart = "always";
        RestartSec = 1;
      };
    };

    systemd.services.tqftpserv = {
      description = "QRTR TFTP service";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        ExecStart = lib.getExe p.tqftpserv;
        Restart = "always";
        StateDirectory = "tqftpserv";
      };
    };

    services.udev.packages = [
      # rmtfs.rules: start rmtfs when /dev/qcom_rmtfs_mem* appears.
      pkgs.rmtfs
      # A modem or ADSP restart freezes the SoC (an ADSP restart takes
      # storage down), so a crashed one stays down until reboot.
      files
    ];

    # --- Bluetooth address from persist -------------------------------------
    hardware.bluetooth = {
      enable = lib.mkDefault true;
      powerOnBoot = lib.mkDefault true;
    };
    systemd.services.nx809j-bt-addr = {
      description = "Bluetooth address from the persist partition";
      after = [ "bluetooth.service" ];
      wants = [ "bluetooth.service" ];
      wantedBy = [ "multi-user.target" ];
      path = [
        pkgs.e2fsprogs
        pkgs.coreutils
        pkgs.gnugrep
        pkgs.bluez
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.runtimeShell} ${p.portRootfs "usr/libexec/nx809j-bt-addr"}";
      };
    };

    # --- Deep CPU idle off while awake --------------------------------------
    # The phone reset every few minutes with cpu-sleep-0; the system-sleep
    # hook turns it back on only while suspended.
    systemd.tmpfiles.packages = [ files ];
    environment.etc."systemd/system-sleep/nx809j-deep-idle".source =
      pkgs.writeShellScript "nx809j-deep-idle" (
        builtins.readFile (p.portRootfs "usr/lib/systemd/system-sleep/nx809j-deep-idle")
      );

    # Half of the memory, zstd (the port's zram-generator drop-in).
    zramSwap = {
      enable = lib.mkDefault true;
      algorithm = lib.mkDefault "zstd";
      memoryPercent = lib.mkDefault 50;
    };

    # Adreno 840: Mesa freedreno and Turnip.
    hardware.graphics.enable = lib.mkDefault true;

    environment.systemPackages = [
      pkgs.alsa-utils
      pkgs.iw
    ];

    # Charge limit. qcom_battmgr reads the stored limit (as Android left it
    # in the PMIC) and reports it, but sends it to the charger firmware only
    # when the threshold is written, so the battery charged to 100 %. Write
    # the stored value back whenever the battery supply appears.
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="power_supply", KERNEL=="qcom-battmgr-bat", RUN+="${pkgs.runtimeShell} -c 'cat /sys%p/charge_control_end_threshold > /sys%p/charge_control_end_threshold'"
    '';
  };
}
