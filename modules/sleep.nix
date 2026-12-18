# The port's sleep policy: s2idle while the screen is off and nothing needs
# the phone awake, with Wi-Fi held through sleep (wake on WLAN) and the
# modem able to wake it. nx809j-sleep is the port's script with
# ../pkgs/patches/nx809j-sleep-nixos.patch; the WoWLAN hook and the udev
# rules are the port's own files.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  p = cfg.packages;
  rules = pkgs.runCommand "nx809j-sleep-rules" { } ''
    install -Dm644 ${p.portRootfs "usr/lib/udev/rules.d/70-nx809j-adsp-wakeup.rules"} \
      $out/lib/udev/rules.d/70-nx809j-adsp-wakeup.rules
    install -Dm644 ${p.portRootfs "usr/lib/udev/rules.d/70-nx809j-dma-heap.rules"} \
      $out/lib/udev/rules.d/70-nx809j-dma-heap.rules
  '';
  usbPartner = "dev-nx809j\\x2dusb\\x2dc\\x2dpartner.device";
in
{
  options.hardware.nx809j.sleep = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "The port's sleep policy (nx809j-sleep): suspend while the screen is off, as Android does.";
    };
    suspend = lib.mkOption {
      type = lib.types.bool;
      default = cfg.kernel.source != "perpetua";
      defaultText = lib.literalExpression ''kernel.source != "perpetua"'';
      description = ''
        Let the phone suspend (s2idle). Off on linux-perpetua for now: a
        20 s s2idle reset asama on 2026-12-17 with the fingerprint stack on
        and off, deep idle on and off (docs/perpetua.md). Off, logind
        refuses suspend (AllowSuspend=no) and nx809j-sleep does not run;
        the screen still turns off. Costs battery.
      '';
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = config.hardware.nx809j.packages.sleepPolicy;
      defaultText = lib.literalMD "the port's nx809j-sleep with this flake's NixOS patch";
      description = "A package with bin/nx809j-sleep, for a policy of your own.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # ADSP wakeups and the bounded-access DMA heap (also used by the
        # Iris VA-API driver).
        services.udev.packages = [ rules ];
      }
      (lib.mkIf (!cfg.sleep.suspend) {
        systemd.sleep.settings.Sleep = {
          AllowSuspend = false;
          AllowHibernation = false;
          AllowSuspendThenHibernate = false;
          AllowHybridSleep = false;
        };
      })
      (lib.mkIf (cfg.sleep.enable && cfg.sleep.suspend) {
        systemd.services.nx809j-sleep = {
          description = "Phone sleep policy";
          wantedBy = [ "multi-user.target" ];
          after = [
            "systemd-logind.service"
            "NetworkManager.service"
            "nftables.service"
          ];
          path = with pkgs; [
            coreutils
            iproute2
            iw
            kmod
            libpulseaudio
            networkmanager
            nftables
            procps
            systemd
            util-linux
          ];
          serviceConfig = {
            ExecStart = "${pkgs.python3}/bin/python3 ${cfg.sleep.package}/bin/nx809j-sleep";
            Restart = "on-failure";
            RestartSec = 5;
            StateDirectory = "nx809j-sleep";
          };
        };
        # The port's way around NetworkManager's teardown on wake: disarm
        # wake-on-WLAN before logind tells NetworkManager the system has
        # resumed. With wifi.wakeOnWlan, NetworkManager's own patch keeps
        # the link and renews DHCP (./network.nix), so this hook is off.
        environment.etc."systemd/system-sleep/nx809j-wowlan" = lib.mkIf (!cfg.wifi.wakeOnWlan) {
          source = pkgs.writeShellScript "nx809j-wowlan" ''
            export PATH=${pkgs.iw}/bin:$PATH
            exec ${pkgs.runtimeShell} ${p.portRootfs "usr/lib/systemd/system-sleep/nx809j-wowlan"} "$@"
          '';
        };

        # No sleep while anything is on the USB-C port: resume while docked
        # (USB host mode, DisplayPort) broke the dock's hub and reset the
        # phone (2026-12-01). The lock follows the USB-C partner, so
        # unplugging releases it. Drop it once resume with a dock works.
        services.udev.extraRules = ''
          ACTION=="add", SUBSYSTEM=="typec", ENV{DEVTYPE}=="typec_partner", TAG+="systemd", ENV{SYSTEMD_ALIAS}="/dev/nx809j-usb-c-partner", ENV{SYSTEMD_WANTS}+="nx809j-usb-c-awake.service"
        '';
        systemd.services.nx809j-usb-c-awake = {
          description = "No sleep while USB-C is in use";
          bindsTo = [ usbPartner ];
          after = [ usbPartner ];
          serviceConfig.ExecStart = "${pkgs.systemd}/bin/systemd-inhibit --what=sleep --mode=block --who=nx809j --why='USB-C in use: resume breaks the dock' ${pkgs.coreutils}/bin/sleep infinity";
        };
      })
    ]
  );
}
