# The fan mode, normal or silent: nx809j-fan-mode, a system service on the
# system bus (org.nx809j.FanMode, ../device/nx809j-fan-mode.py).
#
# The kernel's heat policy is the case zone's trips (the Perpetua kernel's
# heat-policy.json, which its build checks against the built tree). Silent
# mode moves them through their writable temperatures: fan1-fan4 off, so the
# fan runs at most at fan0's level 3 (heard only with an ear next to the
# phone), and every CPU and GPU step on the case 4 °C earlier. "Off" parks a
# trip 1 °C below the zone's critical trip, never THERMAL_TEMP_INVALID: the
# governor skips an invalid trip and keeps the fan level it asked for. The LLC zones'
# 90 °C fan backstop, the CPU zones' passive trips and every critical trip are not
# touched, so the kernel's own protection holds in either mode. When the
# service stops, the trips go back to the kernel's values.
#
# Who may change the mode: polkit action org.nx809j.fan-mode.set, for the
# active local session, and always for `fanMode.users` (the slider's user
# service runs outside the login session).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  heatPolicy = cfg.kernel.package.passthru.heatPolicy or null;
  python = pkgs.python3.withPackages (ps: [ ps.dbus-fast ]);
  fanMode = pkgs.writeShellApplication {
    name = "nx809j-fan-mode";
    runtimeInputs = [ python ];
    text = ''exec python3 ${../device/nx809j-fan-mode.py} --policy ${heatPolicy} "$@"'';
  };
  busPolicy = pkgs.writeTextDir "share/dbus-1/system.d/org.nx809j.FanMode.conf" ''
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
     "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig>
      <policy user="root">
        <allow own="org.nx809j.FanMode"/>
      </policy>
      <!-- Anyone may read the mode; SetMode and Toggle ask polkit. -->
      <policy context="default">
        <allow send_destination="org.nx809j.FanMode"/>
      </policy>
    </busconfig>
  '';
  polkitPolicy = pkgs.writeTextDir "share/polkit-1/actions/org.nx809j.fan-mode.policy" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
     "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
    <policyconfig>
      <action id="org.nx809j.fan-mode.set">
        <description>Set the fan mode (normal or silent)</description>
        <message>Authentication is required to set the fan mode</message>
        <defaults>
          <allow_any>auth_admin</allow_any>
          <allow_inactive>auth_admin</allow_inactive>
          <allow_active>yes</allow_active>
        </defaults>
      </action>
    </policyconfig>
  '';
in
{
  options.hardware.nx809j.fanMode = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = cfg.enable && heatPolicy != null;
      defaultText = lib.literalMD "on with a kernel whose package carries `heatPolicy` (Perpetua)";
      description = "The fan mode service, nx809j-fan-mode (normal or silent).";
    };
    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "alice" ];
      description = "Users who may set the fan mode from outside their login session (the slider's user service).";
    };
  };

  config = lib.mkIf cfg.fanMode.enable {
    assertions = [
      {
        assertion = heatPolicy != null;
        message = "hardware.nx809j.fanMode needs a kernel package with passthru.heatPolicy (the Perpetua kernel).";
      }
    ];
    environment.systemPackages = [
      fanMode
      polkitPolicy
    ];
    services.dbus.packages = [ busPolicy ];
    security.polkit.enable = true;
    security.polkit.extraConfig = lib.mkIf (cfg.fanMode.users != [ ]) ''
      polkit.addRule(function (action, subject) {
        if (action.id == "org.nx809j.fan-mode.set" &&
            ${builtins.toJSON cfg.fanMode.users}.indexOf(subject.user) >= 0) {
          return polkit.Result.YES;
        }
      });
    '';
    systemd.services.nx809j-fan-mode = {
      description = "Fan mode (normal or silent)";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "dbus";
        BusName = "org.nx809j.FanMode";
        ExecStart = lib.getExe fanMode;
        # Even after a crash the trips go back to the kernel's.
        ExecStopPost = "${lib.getExe fanMode} --restore";
        StateDirectory = "nx809j-fan-mode";
        Restart = "on-failure";
        RestartSec = 5;
        # It waits up to 120 s for the case zone (its ADC is a module).
        TimeoutStartSec = 180;
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
      };
    };
  };
}
