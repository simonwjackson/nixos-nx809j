# hardware.nx809j: NixOS on the Nubia RedMagic 11 Pro (NX809J, SM8850).
#
# The flake applies this file to its sources (../pkgs/sources.nix), which
# gives the NixOS module `nixosModules.default`. Each part is its own file;
# this one holds the options and the build plumbing they share.
sources:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
  inherit (lib) mkOption types;

  hostSystem = pkgs.stdenv.hostPlatform.system;
  native = cfg.buildSystem == hostSystem;

  # requireFile marks its result unfree: allow exactly the phone's files.
  phoneFileNames = [
    "nx809j-firmware.tar.gz"
    "nx809j-device-firmware"
    "nx809j-goodixfp64.tar.gz"
    "MTP_canoe_wsa884x_acdb_cal.acdb"
    "nx809j-voice-profile"
  ]
  ++ map (s: s.name) (lib.filter (s: s != null) (lib.attrValues cfg.bootChain.phoneFiles));

  # The build machine's package set: firmware layout and the boot chain.
  buildPkgs = import pkgs.path {
    localSystem = cfg.buildSystem;
    config.allowUnfreePredicate = pkg: builtins.elem (pkg.name or "") phoneFileNames;
  };
  # The kernel's package set: built on `buildSystem` for the phone.
  kernelPkgs =
    if native then
      pkgs
    else
      import pkgs.path {
        localSystem = cfg.buildSystem;
        crossSystem = hostSystem;
      };

  # The kernel tree: linux-perpetua (../pkgs/kernel/perpetua,
  # docs/perpetua.md), or on the legacy path Reixo0's nx809j-mainline
  # (../pkgs/kernel).
  kernelParts =
    import (if cfg.kernel.source == "perpetua" then ../pkgs/kernel/perpetua else ../pkgs/kernel)
      {
        cross = kernelPkgs;
        inherit sources;
        extraPatches = cfg.kernel.patches;
        extraFragments = cfg.kernel.configFragments;
      };
  perpetua = cfg.kernel.source == "perpetua";

  phoneFileType = types.nullOr (
    types.submodule {
      options = {
        name = mkOption {
          type = types.str;
          description = "File name the file was added to the store under (its base name).";
        };
        sha256 = mkOption {
          type = types.str;
          description = "sha256 of the file, as nx809j-stage-phone-files prints it.";
        };
      };
    }
  );
  phoneFile =
    what:
    mkOption {
      type = phoneFileType;
      default = null;
      description = "${what}, staged by hash (docs/install.md). The images need all four; with the ABL boot (the default \"perpetua-abl\", or \"abl\") the system itself needs `abl` and `vbmeta_a`, for the ABL copy a switch writes to the ESP.";
    };
in
{
  imports = [
    ./boot.nix
    ./firmware.nix
    ./device.nix
    ./network.nix
    ./modem.nix
    ./dmail.nix
    ./audio.nix
    ./sensors.nix
    ./sleep.nix
    ./camera.nix
    ./video.nix
    ./controls.nix
    ./tuning.nix
    ./gnss.nix
    ./usb-gadget.nix
    ./npu.nix
    ./qnn.nix
    ./npud.nix
    ./abl-boot.nix
    ./fingerprint.nix
    ./perpetua-audio.nix
    ./fan-mode.nix
  ];

  options.hardware.nx809j = {
    enable = lib.mkEnableOption "support for the Nubia RedMagic 11 Pro (NX809J)";

    buildSystem = mkOption {
      type = types.str;
      default = "x86_64-linux";
      example = "aarch64-linux";
      description = ''
        The system that builds the kernel, the firmware layout and the boot
        chain. The default cross-compiles the kernel on x86_64 with LLVM, as
        the port does; the phone itself should not build a kernel. Set it to
        "aarch64-linux" to build the kernel natively on an aarch64 builder.
        The boot-chain images (Mu-Silicium) build on x86_64-linux only.
      '';
    };

    kernel = {
      source = mkOption {
        type = types.enum [
          "nx809j-mainline"
          "perpetua"
        ];
        default = "perpetua";
        description = ''
          The kernel tree. "perpetua", the default: denialwm/linux-perpetua,
          Denial's phone kernel, booted from recovery_a through the phone's
          ABL without an initrd (bootChain.via = "perpetua-abl",
          docs/perpetua.md). "nx809j-mainline", the legacy path:
          Reixo0/linux `nx809j` with this flake's patches, booted through
          Mu-Silicium (bootChain.via "mu" or "abl", docs/boot-chain.md).
          The defaults that depend on the kernel (the boot chain, sleep,
          audio, firmware names, the fingerprint node, the watchdog) follow
          this option.
        '';
      };
      package = mkOption {
        type = types.package;
        default = kernelParts.kernel;
        defaultText = lib.literalMD "the tree `kernel.source` names, with this flake's patches";
        description = "The kernel. Its outputs must hold the board DTB (dtbs/qcom/kaanapali-nubia-nx809j.dtb).";
      };
      patches = mkOption {
        type = types.listOf types.path;
        default = [ ];
        description = "Extra kernel patches, applied after this flake's.";
      };
      configFragments = mkOption {
        type = types.listOf types.path;
        default = [ ];
        description = "Extra kernel config fragments, merged after this flake's. Each line must survive olddefconfig.";
      };
    };

    firmware = {
      tarballHash = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "36bee5596a6ab26f32ef440d47368c982325544d9882314a0bc03ee7a2b1a544";
        description = ''
          sha256 of this phone's nx809j-firmware.tar.gz, made from its own
          partitions with `nix run .#firmware-tarball` and added to the store
          (docs/firmware.md). The firmware is never downloaded or shipped.
        '';
      };
      package = mkOption {
        type = types.package;
        default = buildPkgs.callPackage ../pkgs/firmware { tarballHash = cfg.firmware.tarballHash; };
        defaultText = lib.literalMD "built from the tarball with `tarballHash`";
        description = "The phone's own firmware, laid out as the port's scripts/firmware-files.sh maps it.";
      };
    };

    bootChain = {
      via = mkOption {
        type = types.enum [
          "mu"
          "abl"
          "perpetua-abl"
        ];
        default = if perpetua then "perpetua-abl" else "mu";
        defaultText = lib.literalExpression ''if kernel.source == "perpetua" then "perpetua-abl" else "mu"'';
        description = ''
          How Canoe starts Linux (docs/boot-chain.md). "perpetua-abl", the
          default (with kernel.source = "perpetua", docs/perpetua.md): Canoe's
          `linux-abl` entry starts the ABL copy, which boots Perpetua from
          recovery_a; the kernel mounts the root itself and NixOS runs
          without an initrd. The ESP's systemd-boot entry keeps the last
          system of the old kernel as the fallback. Legacy, with
          kernel.source = "nx809j-mainline": "mu": the ESP
          dispatcher starts Mu-Silicium. "abl": a copy of the phone's ABL
          starts Mu-Silicium without TzDxe from recovery_a (Canoe entry
          `linux-abl`), so ABL sets KeyMint up and Linux owns the TrustZone
          listeners, which the fingerprint needs. "abl" writes recovery_a
          on each switch where it differs, and arms `linux-abl` in misc for
          each reboot (nx809j-canoe-once); the `linux` (Mu) entry stays in
          Canoe's menu as the fallback.
        '';
      };
      ablMode = mkOption {
        type = types.enum [
          0
          1
          2
        ];
        default = 2;
        description = ''
          Canoe's mode for the `linux-abl` entry (Canoe wiki canoe-cfg.md,
          "Sidecars and modes"). 2, as the port runs it: ABL's KeyMint sees
          the locked identity of boot.efi.gm2p. In mode 0 (honest unlocked)
          the Goodix trusted app loads but reports no calibration
          (2026-12-17); docs/fingerprint.md. With `devinfo-repair never`
          Canoe never writes DeviceInfo.
        '';
      };
      defaultEntry = mkOption {
        type = types.enum [
          "linux"
          "linux-abl"
          "android-a"
        ];
        default = if cfg.bootChain.via == "perpetua-abl" then "linux-abl" else "linux";
        defaultText = lib.literalExpression ''if bootChain.via == "perpetua-abl" then "linux-abl" else "linux"'';
        description = ''
          What Canoe starts at power-on in the ESP image (Volume Up opens its
          menu). "linux-abl" needs `via = "abl"` or "perpetua-abl"; it is the
          default with "perpetua-abl", so a power-on boots Perpetua and
          "linux" (Mu) stays in the menu. On an installed phone
          nx809j-boot-default changes it; a switch keeps the ESP's choice.
        '';
      };
      phoneFiles = {
        uefi_a = phoneFile "The phone's uefi_a partition (Mu-Silicium takes its drivers)";
        abl = phoneFile "The official ABL image the phone runs (Canoe's Android entry)";
        vbmeta_a = phoneFile "The phone's vbmeta_a partition (canoe-image requires it)";
        gpt_txt = phoneFile "edl-ng's printgpt listing of the phone (the GPT tool's check)";
      };
    };

    packages = mkOption {
      type = types.attrsOf types.unspecified;
      internal = true;
      readOnly = true;
      description = "The phone's userland packages (../pkgs).";
    };
    buildPackages = mkOption {
      type = types.attrsOf types.unspecified;
      internal = true;
      readOnly = true;
      default = import ../pkgs/build.nix {
        pkgs = buildPkgs;
        inherit sources;
      };
      description = "Data for the phone that `buildSystem` makes (../pkgs/build.nix).";
    };
    perpetuaAudio = mkOption {
      type = types.attrsOf types.unspecified;
      internal = true;
      readOnly = true;
      default = import ../pkgs/phonewave/audio.nix {
        inherit pkgs buildPkgs;
        inherit (sources) phonewave;
        args = sources.audioreachArgs;
        acdb =
          if cfg.audio.acdbHash == null then
            null
          else
            buildPkgs.requireFile {
              name = "MTP_canoe_wsa884x_acdb_cal.acdb";
              sha256 = cfg.audio.acdbHash;
              message = "Add the phone's stock ACDB to the store: nix-store --add-fixed sha256 MTP_canoe_wsa884x_acdb_cal.acdb (docs/perpetua.md).";
            };
      };
      description = "Phonewave's audio for linux-perpetua (../pkgs/phonewave/audio.nix).";
    };
    dtbName = mkOption {
      type = types.str;
      internal = true;
      readOnly = true;
      default = kernelParts.dtbName;
      description = "The board DTB, relative to the kernel's dtbs/.";
    };
  };

  config = lib.mkIf cfg.enable {
    hardware.nx809j.packages = import ../pkgs { inherit pkgs sources; };

    assertions = [
      {
        assertion = hostSystem == "aarch64-linux";
        message = "hardware.nx809j: the system must be aarch64-linux (nixpkgs.hostPlatform).";
      }
      {
        assertion = cfg.firmware.tarballHash != null;
        message = ''
          hardware.nx809j.firmware.tarballHash is not set. The phone's firmware
          comes from the phone itself; docs/firmware.md says how to import it.
        '';
      }
      {
        assertion = perpetua == (cfg.bootChain.via == "perpetua-abl");
        message = ''
          hardware.nx809j: kernel.source = "perpetua" boots only with
          bootChain.via = "perpetua-abl", and that way only boots Perpetua.
        '';
      }
      {
        # The Adreno 840 needs Mesa 26.0 or newer (port README, "GPU").
        assertion = lib.versionAtLeast pkgs.mesa.version "26.0";
        message = "hardware.nx809j: the Adreno 840 needs Mesa 26.0 or newer; nixpkgs has ${pkgs.mesa.version}.";
      }
    ];

    # The boot chain, built on x86_64 from this system (docs/install.md).
    system.build.nx809j =
      lib.optionalAttrs perpetua {
        # recovery_a for this system, as a switch writes it
        # (../device/nx809j-perpetua-image.sh): for the first install, when no
        # Linux runs yet to write it (docs/install.md).
        perpetuaBoot =
          buildPkgs.runCommand "nx809j-perpetua-boot"
            {
              nativeBuildInputs = [ buildPkgs.android-tools ];
            }
            ''
              mkdir $out
              bash ${../device/nx809j-perpetua-image.sh} ${config.system.build.toplevel} $out/recovery_a.img
              echo ${config.system.build.toplevel} > $out/toplevel
              (cd $out && sha256sum recovery_a.img > SHA256SUMS)
            '';
      }
      // import ../bootchain {
        nixpkgs = pkgs.path;
        pkgs = buildPkgs;
        inherit sources;
        kernel = cfg.kernel.package;
        inherit (kernelParts) dtbName;
        phoneFiles = import ../bootchain/phone-files.nix {
          pkgs = buildPkgs;
          spec = lib.filterAttrs (_: v: v != null) cfg.bootChain.phoneFiles;
        };
        system = {
          inherit config;
        };
        inherit (cfg.bootChain) ablMode defaultEntry;
        # Canoe's side of perpetua-abl is the ABL boot's: the same entry and
        # ABL copy, with Perpetua in recovery_a instead of Mu.
        via = if cfg.bootChain.via == "perpetua-abl" then "abl" else cfg.bootChain.via;
        ablTitle = if perpetua then "Linux (Perpetua)" else "Linux (ABL)";
      };
  };
}
