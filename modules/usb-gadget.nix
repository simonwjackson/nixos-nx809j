# The USB lifeline: a USB gadget (RNDIS network + ACM serial) with the phone
# at 172.16.42.1 (the port's bring-up address) and a DHCP server that gives
# the PC one address and no default route. It depends on nothing but the
# kernel, so it reaches a phone whose session, Wi-Fi or display is broken.
# A login prompt runs on the ACM port. SSH is the user's choice
# (services.openssh); usb0 is a trusted firewall interface.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  gadget = pkgs.callPackage ../pkgs/usb-gadget.nix {
    inherit (cfg.usbGadget) hid;
    hidProfiles = cfg.packages.usbHidProfiles;
  };
in
{
  options.hardware.nx809j.usbGadget = {
    enable = lib.mkEnableOption "the USB lifeline (RNDIS network at 172.16.42.1 and a serial console)";

    hid = lib.mkOption {
      type = lib.types.listOf (
        lib.types.enum [
          "keyboard"
          "trackpad"
          "gamepad"
        ]
      );
      default = [ ];
      example = [
        "keyboard"
        "trackpad"
      ];
      description = ''
        USB input devices the phone offers a PC beside the lifeline, from
        boot. A change takes effect at the next boot: changing the functions
        of a bound gadget would drop the USB network and the serial console.
        When the controller refuses them, the phone logs it and starts the
        lifeline alone. Nothing sends input: /dev/hidg* stay root's.

        Before you rely on the lifeline with this set, check once that a PC
        still gets the network and the serial console. The controller reserves
        its buffers only when a PC configures the phone, after the last point
        at which the phone can fall back.
      '';
    };
  };

  config = lib.mkIf (cfg.enable && cfg.usbGadget.enable) {
    systemd.services.nx809j-usb-gadget = {
      description = "USB gadget (RNDIS network + ACM serial)";
      wantedBy = [ "sysinit.target" ];
      after = [ "sys-kernel-config.mount" ];
      requires = [ "sys-kernel-config.mount" ];
      before = [
        "systemd-networkd.service"
        "serial-getty@ttyGS0.service"
      ];
      unitConfig.DefaultDependencies = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe gadget;
      };
    };

    systemd.network.enable = true;
    systemd.network.wait-online.enable = lib.mkDefault false;
    systemd.network.networks."10-usb-gadget" = {
      matchConfig.Name = "usb0";
      address = [ "172.16.42.1/24" ];
      networkConfig = {
        DHCPServer = true;
        ConfigureWithoutCarrier = true;
        LinkLocalAddressing = "no";
        IPv6AcceptRA = false;
      };
      # One address for the PC, no default route or DNS: plugging the phone
      # in never takes the PC's internet.
      dhcpServerConfig = {
        PoolOffset = 10;
        PoolSize = 20;
        EmitRouter = false;
        EmitDNS = false;
      };
      linkConfig.RequiredForOnline = "no";
    };
    # The port's 50-nx809j-usb0-unmanaged.conf: networkd owns usb0.
    networking.networkmanager.unmanaged = [ "interface-name:usb0" ];
    networking.firewall.trustedInterfaces = [ "usb0" ];

    systemd.services."serial-getty@ttyGS0" = {
      enable = true;
      wantedBy = [ "getty.target" ];
      serviceConfig.Restart = "always";
    };
  };
}
