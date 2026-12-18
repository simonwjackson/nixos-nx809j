# The ABL boot (hardware.nx809j.bootChain.via = "abl", docs/boot-chain.md):
# Canoe's `linux-abl` entry starts a copy of the phone's ABL that loads
# Mu-Silicium without TzDxe from recovery_a. ABL then sets KeyMint up and
# Linux owns the TrustZone listeners, which the fingerprint needs
# (docs/fingerprint.md).
#
#   - the install hook writes recovery_a, boot.efi and canoe.cfg where they
#     differ (../device/nx809j-abl-install.sh);
#   - nx809j-canoe-once arms `linux-abl` in misc for each reboot, so a
#     reboot takes the ABL boot whatever canoe.cfg's default is, and a
#     failed one falls back to the default at the next power on;
#   - nx809j-reboot-android restarts into Android once.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  chain = config.system.build.nx809j;
  perpetua = cfg.bootChain.via == "perpetua-abl";

  # recovery_a's boot image for one system (docs/perpetua.md).
  perpetuaImage = pkgs.writeShellApplication {
    name = "nx809j-perpetua-image";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.android-tools
    ];
    text = builtins.readFile ../device/nx809j-perpetua-image.sh;
  };

  ablInstall = pkgs.writeShellApplication {
    name = "nx809j-abl-install";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
      pkgs.gnugrep
      pkgs.gnused
      pkgs.gawk
      pkgs.diffutils
    ];
    text = ''
      export NX809J_CANOE_ROOT=${chain.canoe.bootRoot}
      ${
        if perpetua then
          "export NX809J_PERPETUA_IMAGE=${lib.getExe perpetuaImage}"
        else
          "export NX809J_MU_RECOVERY=${chain.muRecovery}/Mu-nx809j.img"
      }
      ${builtins.readFile ../device/nx809j-abl-install.sh}
    '';
  };

  canoeOnce = pkgs.writeShellApplication {
    name = "nx809j-canoe-once";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.gnused
    ];
    text = builtins.readFile ../device/nx809j-canoe-once.sh;
  };

  rebootAndroid = pkgs.writeShellApplication {
    name = "nx809j-reboot-android";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.systemd
    ];
    text = builtins.readFile ../device/nx809j-reboot-android.sh;
  };
in
{
  options.hardware.nx809j.bootChain.armOnReboot = lib.mkOption {
    type = lib.types.bool;
    default = cfg.bootChain.via == "abl";
    defaultText = lib.literalExpression ''bootChain.via == "abl"'';
    description = ''
      Arm Canoe's `linux-abl` entry in misc on every reboot
      (nx809j-canoe-once.service). Off with via = "perpetua-abl": its
      defaultEntry is `linux-abl`, so every power-on and reboot boots
      Perpetua without the record. With defaultEntry = "linux", a Perpetua
      boot is armed by hand, once, with `nx809j-canoe-once`
      (docs/perpetua.md).
    '';
  };

  config = lib.mkIf (cfg.enable && (cfg.bootChain.via == "abl" || perpetua)) {
    hardware.nx809j.boot.extraInstallCommands = ''
      ${lib.getExe ablInstall} "$1"
    '';

    # Pulled in by reboot.target, so every reboot arms the boot-once record
    # while the journal still runs; power off does not.
    systemd.services.nx809j-canoe-once = lib.mkIf cfg.bootChain.armOnReboot {
      description = "Come back to Linux through Canoe's linux-abl entry after this reboot";
      wantedBy = [ "reboot.target" ];
      before = [ "systemd-reboot.service" ];
      unitConfig.DefaultDependencies = false;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe canoeOnce;
      };
    };

    environment.systemPackages = [
      ablInstall
      rebootAndroid
      # Arms linux-abl for the next boot only.
      canoeOnce
    ]
    ++ lib.optional perpetua perpetuaImage;
  };
}
