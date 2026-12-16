# Cameras: Phonewave's braun owns CAMSS (AE, AWB and focus on the CPU) and
# braun-loopback offers the back and front cameras to apps as v4l2loopback
# webcams, which PipeWire turns into nodes. WirePlumber's libcamera monitor
# is off (../device/50-nx809j-camera.conf): it held the rear camera's lens
# driver open from boot, and that failed s2idle.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
in
{
  options.hardware.nx809j.camera.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "The cameras through Phonewave's braun and v4l2loopback webcams.";
  };

  config = lib.mkIf (cfg.enable && cfg.camera.enable) {
    environment.systemPackages = [ p.braun ];
    environment.etc =
      lib.genAttrs
        (map (name: "braun/${name}.toml") [
          "ov50e40"
          "ov50d40"
          "ov02f10"
        ])
        (name: {
          source = "${p.phonewaveRootfs}/etc/${name}";
        })
      // {
        "braun/loopback.toml".source = ../device/loopback.toml;
      };

    boot.kernelModules = [ "v4l2loopback" ];
    boot.extraModprobeConfig = builtins.readFile "${p.phonewaveRootfs}/usr/lib/modprobe.d/braun-loopback.conf";

    # Upstream's braun.sysusers. The system bus starts the daemon.
    users.groups.braun = { };
    users.users.braun = {
      isSystemUser = true;
      group = "braun";
      extraGroups = [ "video" ];
    };
    services.dbus.packages = [ p.braun ];
    systemd.packages = [ p.braun ];
    # One writer per webcam. Root's and system users' managers do not run
    # it; with two people logged in at once, both would fight over it.
    systemd.user.services.braun-loopback = {
      wantedBy = [ "default.target" ];
      unitConfig.ConditionUser = lib.mkDefault "!@system";
    };
    # v4l2loopback offers capture only once braun-loopback has set the
    # format; a node PipeWire creates before that never gets capture.
    systemd.user.services.wireplumber = {
      after = [ "braun-loopback.service" ];
      wants = [ "braun-loopback.service" ];
    };

    services.pipewire.wireplumber.configPackages = [
      (pkgs.runCommand "nx809j-camera-wireplumber" { } ''
        install -Dm644 ${../device/50-nx809j-camera.conf} \
          "$out/share/wireplumber/wireplumber.conf.d/50-nx809j-camera.conf"
      '')
    ];
  };
}
