# Boot: the kernel, the mounts and the ESP hook (docs/boot-chain.md).
#
#   - `/` is the GPT partition `linux` (ext4), `/boot` the partition `esp`
#     (FAT32), both made by the GPT tool (docs/install.md);
#   - the root image fits its contents and grows to the partition on first
#     boot;
#   - boot.loader.external installs each generation on the ESP
#     (../device/esp-install.sh). NixOS's systemd-boot installer never runs:
#     it would replace EFI/BOOT/BOOTAA64.EFI, which on this ESP is the
#     Mu-Silicium dispatcher.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;

  espInstall = pkgs.writeShellApplication {
    name = "nx809j-esp-install";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
      pkgs.gnugrep
    ];
    text = ''
      export NX809J_DTB=${cfg.dtbName}.dtb
      export NX809J_HOST=${config.networking.hostName}
      ${builtins.readFile ../device/esp-install.sh}
    '';
  };

  # The hook NixOS runs: the ESP install, then what other parts add (the
  # ABL boot, ./abl-boot.nix), each with the toplevel as $1.
  # With Perpetua (docs/perpetua.md) the ESP keeps the last system of the old
  # kernel, the fallback through Mu: the hook does not write it, and keeps
  # that system from garbage collection.
  perpetua = cfg.bootChain.via == "perpetua-abl";
  espStep =
    if perpetua then
      ''
        fallback=$(${pkgs.gnused}/bin/sed -n 's|.* init=\(/nix/store/[^ ]*\)/init.*|\1|p' \
          /boot/loader/entries/${config.networking.hostName}.conf 2>/dev/null || true)
        if [ -n "$fallback" ] && [ -e "$fallback" ]; then
          ln -sfn "$fallback" /nix/var/nix/gcroots/nx809j-esp-fallback
        fi
      ''
    else
      ''
        ${lib.getExe espInstall} "$1"
      '';

  installHook = pkgs.writeShellScript "nx809j-install-hook" ''
    set -euo pipefail
    ${espStep}
    ${cfg.boot.extraInstallCommands}
  '';
in
{
  options.hardware.nx809j.boot.fileSystems = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Mount `/` from the partition labelled `linux` and `/boot` from `esp`, as the install makes them.";
  };
  options.hardware.nx809j.boot.extraInstallCommands = lib.mkOption {
    type = lib.types.lines;
    default = "";
    internal = true;
    description = "Shell lines run after nx809j-esp-install in the boot loader's install hook; $1 is the toplevel.";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        boot.kernelPackages = pkgs.linuxPackagesFor cfg.kernel.package;
      }

      # Perpetua: the kernel mounts the root and starts stage 2 itself, and
      # its command line is the built-in tree's (pkgs/kernel/perpetua/0001).
      (lib.mkIf perpetua {
        boot.initrd.enable = false;
        boot.kernelParams = [ "mem_sleep_default=s2idle" ];
      })

      (lib.mkIf (!perpetua) {
        # The port's systemd-boot entry for its Fedora image
        # (fedora/rpm/nx809j.conf), without its bring-up initramfs
        # arguments: this kernel has no built-in initramfs and NixOS's
        # initrd mounts the root.
        boot.kernelParams = [
          "console=tty0"
          "fbcon=font:TER16x32"
          "mem_sleep_default=s2idle"
          "panic=10"
          "fw_devlink.sync_state=timeout"
          "pcie_port_pm=force"
          # Every screen wake is a full panel restart (~0.25 s) instead of
          # the driver's fast "retained" wake (~15 ms): with retain on, a
          # power-button wake reported success but the panel stayed dark
          # (2026-12-01, kernel Reixo0/linux 8ad4fba). Drop this when the
          # port fixes the retained wake.
          "panel_raydium_rm692h5.retain=0"
        ];
        boot.consoleLogLevel = lib.mkDefault 4;

        # UFS, SCSI disk, ext4 and vfat are built into the kernel (the
        # port's config, arm64 defconfig); the initrd needs none of nixpkgs'
        # default storage modules, which this kernel does not build.
        boot.initrd.includeDefaultModules = false;
        boot.initrd.availableKernelModules = lib.mkForce [ ];
        # No TPM the kernel drives: the systemd initrd's TPM2 units would
        # ask for tpm-crb and tpm-tis, which the kernel does not build.
        boot.initrd.systemd.tpm2.enable = false;
      })

      {
        boot.loader.grub.enable = false;
        boot.loader.systemd-boot.enable = false;
        boot.loader.external = {
          enable = true;
          inherit installHook;
        };
        # bootctl cannot manage this ESP (the dispatcher starts
        # systemd-boot, NixOS does not install it): no random seed.
        systemd.suppressedSystemUnits = [ "systemd-boot-random-seed.service" ];

        # Register the image's store paths and set the system profile once,
        # as NixOS's sd-image does (make-ext4-fs writes
        # /nix-path-registration).
        boot.postBootCommands = ''
          if [ -f /nix-path-registration ]; then
            ${config.nix.package.out}/bin/nix-store --load-db < /nix-path-registration
            ${config.nix.package.out}/bin/nix-env -p /nix/var/nix/profiles/system --set /run/current-system
            rm -f /nix-path-registration
          fi
        '';

        # Android's boot control HAL marks the booted slot successful every
        # boot; without it ABL counts slot a's tries down on every Linux
        # boot and falls back to slot b (the port's
        # nx809j-mark-boot-successful.service). `-m a` only: it sets the
        # "successful" bit (and clears "unbootable") on the _a entries of
        # the primary and backup GPT. It never sets the active slot and
        # never names slot b. This is the only GPT attribute write Linux
        # does; qbootctl is not on PATH.
        systemd.services.nx809j-mark-boot-successful = {
          description = "Mark boot slot a successful";
          after = [ "multi-user.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.qbootctl}/bin/qbootctl -m a";
          };
        };

        environment.systemPackages = [
          espInstall
          cfg.packages.bootDefault
        ];
      }

      (lib.mkIf cfg.boot.fileSystems {
        fileSystems."/" = {
          device = "/dev/disk/by-partlabel/linux";
          fsType = "ext4";
          options = [ "noatime" ];
          # The image fits its contents; grow it on first boot.
          autoResize = true;
        };
        fileSystems."/boot" = {
          device = "/dev/disk/by-partlabel/esp";
          fsType = "vfat";
          # A missing or damaged ESP must not stop the system.
          options = [
            "nofail"
            "umask=0077"
          ];
        };
      })
    ]
  );
}
