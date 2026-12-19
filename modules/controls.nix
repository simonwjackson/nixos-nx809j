# The game-mode slider, the shoulder triggers as one gamepad, and the RGB
# lights and torch: the port's scripts and udev rules. The slider's script is
# this flake's copy (../device/nx809j-slider.py): it finds a slider it can
# only read, and it can flip the fan mode (./fan-mode.nix).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
  python = pkgs.python3.withPackages (ps: [ ps.evdev ]);
  rules = pkgs.runCommand "nx809j-controls-rules" { } ''
    install -Dm644 ${p.portRootfs "usr/lib/udev/rules.d/70-nx809j-triggers.rules"} \
      $out/lib/udev/rules.d/70-nx809j-triggers.rules
    sed -e 's|/bin/sh|${pkgs.runtimeShell}|g' \
        -e 's|chgrp |${pkgs.coreutils}/bin/chgrp |g' \
        -e 's|chmod |${pkgs.coreutils}/bin/chmod |g' \
      ${p.portRootfs "usr/lib/udev/rules.d/70-nx809j-leds.rules"} > $out/lib/udev/rules.d/70-nx809j-leds.rules
  '';
in
{
  options.hardware.nx809j.slider.action = lib.mkOption {
    type = lib.types.enum [
      "flashlight"
      "camera"
      "silent-mode"
      "none"
    ];
    default = "flashlight";
    description = ''
      What the game-mode slider does while the user has no
      ~/.config/denial/slider.json. "silent-mode" inverts the fan mode at
      every move (hardware.nx809j.fanMode).
    '';
  };

  config = lib.mkIf cfg.enable {
    # The video group may drive the LEDs and the torch.
    services.udev.packages = [ rules ];
    # Stage 2 only: the pattern trigger is not loaded on demand.
    environment.etc."modules-load.d/nx809j-leds.conf".source =
      p.portRootfs "usr/lib/modules-load.d/nx809j-leds.conf";

    # The right trigger's udev event starts this unit.
    systemd.services.nx809j-triggers = {
      description = "Shoulder triggers as a gamepad";
      serviceConfig = {
        ExecStartPre = "-${pkgs.kmod}/bin/modprobe uinput";
        ExecStart = "${python}/bin/python3 ${p.portRootfs "usr/bin/nx809j-triggers"}";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
    # The slider's actions (the torch, among others) follow the graphical
    # session.
    systemd.user.services.nx809j-slider = {
      description = "Game mode slider actions";
      wantedBy = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      unitConfig.ConditionUser = lib.mkDefault "!@system";
      serviceConfig = {
        ExecStart = "${python}/bin/python3 ${../device/nx809j-slider.py}";
        Environment = [
          "NX809J_SLIDER_ACTION=${cfg.slider.action}"
          # busctl, for the silent-mode action.
          "PATH=${lib.makeBinPath [ pkgs.systemd ]}"
        ];
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
