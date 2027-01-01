{
  description = "NixOS on the Nubia RedMagic 11 Pro (NX809J, SM8850), on linux-perpetua";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # linux-perpetua, Denial's phone kernel: the default kernel
    # (hardware.nx809j.kernel.source = "perpetua", docs/perpetua.md),
    # through recompithecus/perpetuum, its integration fork: Perpetua's
    # newest release branch plus the fixes that wait upstream there
    # (today pr/dpu-gamma-lut, mainline 3389406e6a03: the sm8750 DSPPs' GC
    # block, without which the CRTCs offer no GAMMA_LUT, denialwm#199;
    # pr/vadc-gen4-therm-clamp, #210; pr/nx809j-case-thermal, the board
    # thermistors and the heat policy pkgs/kernel/perpetua checks, #211).
    # The fork's hub rebuilds `integration` and tags each build integration/<date>-<sha>;
    # this input pins such a tag, and .github/workflows/bump-perpetua.yml
    # moves it to the newest one.
    nx809j-perpetua = {
      url = "github:recompithecus/perpetuum/integration/2026-12-19-86aaf6d01cf0";
      flake = false;
    };
    # Reixo0's port and its kernel, moved by hand, together
    # (docs/tracking.md). The port's files still serve every system: udev
    # rules and device scripts, the sleep policy, the GNSS bridge, the
    # iris-vaapi and hexagonrpc patches, Canoe's font patch and
    # orange-screen skip. Its kernel serves only the legacy path
    # (kernel.source = "nx809j-mainline").
    nx809j-port = {
      url = "github:Reixo0/nx809j-mainline";
      flake = false;
    };
    nx809j-linux = {
      url = "github:Reixo0/linux/nx809j";
      flake = false;
    };

    # The rest of the boot chain and userland, pinned where the port's
    # build was proven.
    nx809j-canoe = {
      url = "github:1vivy/gbl_root_canoe/ae950bb4fb296e60f12db75d872cd20c796d7f99";
      flake = false;
    };
    # Mu-Silicium: the legacy boot and Canoe's "Linux (Mu)" fallback
    # entry on the ESP image; a Perpetua system does not need it.
    nx809j-mu-silicium = {
      url = "github:Reixo0/mu-silicium-nx809j/a8138562ef4b4b8e9655b9e945ff708c1ab468d0";
      flake = false;
    };
    nx809j-audioreach = {
      url = "github:infiniti-mainline/audioreach-topology/15fd4b67df44e413e03b10226ca2d7c0c1fed0c2";
      flake = false;
    };
    nx809j-hexagonrpc = {
      url = "github:linux-msm/hexagonrpc/da7a3742ab8d5273a281b70ee11f16fb2cb6a690";
      flake = false;
    };
    # Phonewave main: steinerd (sensors), hapticd (vibration) and the
    # image's configs for them.
    nx809j-phonewave = {
      url = "github:denialwm/phonewave/452024ed422953b833951d270f3c09f329430c6e";
      flake = false;
    };
    # The cameras (braun, braun-loopback's v4l2loopback webcams and the
    # sensor profiles) stay on the Reixo0 fork, now Reixo0/larks-phone:
    # braun-loopback is not in denialwm/phonewave.
    nx809j-phonewave-camera = {
      url = "github:Reixo0/phonewave/2d774032405b97f9294e21b15882702bd32362cc";
      flake = false;
    };
    # Fixture only, integration/2026-12-31-e345a8c8dd54. Independent of the phone services.
    nx809j-phonewave-usb = {
      url = "github:recompithecus/phonewave/e345a8c8dd544473ea6bad0a68a4a65247748415";
      flake = false;
    };
    # npud (the NPU daemon): the integration fork recompithecus/phonewave,
    # tag integration/2026-12-21-448006cf57f2: Phonewave main 0e79345 with
    # local/npud-socket-path (npud also listens on /run/npud/socket;
    # denialwm/phonewave#63) and local/npud-context-binary (protocol 3:
    # prebuilt QNN context binaries, for OCR).
    nx809j-phonewave-npud = {
      url = "github:recompithecus/phonewave/448006cf57f234ce487c973eeb25360a5e1afc94";
      flake = false;
    };
    # Only for the opt-in inventory library. Integration tag
    # integration/2026-12-31-de2ce965edd3, independent of the device inputs.
    nx809j-phonewave-inventory = {
      url = "github:recompithecus/phonewave/de2ce965edd3739fc69d6832caf21e74c25923b7";
      flake = false;
    };
    # npud's frame-generation weights (pkgs/npud-fg-weights): denial-gaming's
    # export_rife422.py, and Practical-RIFE for its licence and README.
    nx809j-denial-gaming = {
      url = "github:denialwm/denial-gaming/0e53d3e92265606780ae21e83dfde11f93b99c5d";
      flake = false;
    };
    nx809j-practical-rife = {
      url = "github:hzwer/Practical-RIFE/bbfd2ea90910789a860ea3e2b32a240cd577b75e";
      flake = false;
    };
    # The open AudioReach graph services at the commit Phonewave's voicegen
    # builds (services/audio/voicegen/Makefile ARGS_COMMIT), for the voice
    # call profile on linux-perpetua (docs/perpetua.md).
    nx809j-audioreach-args = {
      url = "github:Audioreach/audioreach-graphservices/76d04ffb30caa1fe609b94f9f6081210cb962fc1";
      flake = false;
    };
    nx809j-tqftpserv = {
      url = "github:linux-msm/tqftpserv/b31de6db4f31d09119293203d39636b827f16321";
      flake = false;
    };
    nx809j-iris-vaapi = {
      url = "github:CFM880/iris-vaapi/9852479288b088699ae0c0b4c848dbda58bf7391";
      flake = false;
    };
    # Qualcomm's FastRPC userspace for the CDSP, tag v1.0.10.
    # The fingerprint stack's TEE client libraries, at the commits Phonewave
    # pins (image/recipes/fingerprint-phonewave/PKGBUILD).
    nx809j-quic-teec = {
      url = "github:qualcomm/quic-teec/736419e25a2036aac3292a10a93e394a90750ca3";
      flake = false;
    };
    nx809j-qcbor = {
      url = "github:laurencelundblade/QCBOR/a3fce5f34d7b30f12d7b9161185171c6fe137737";
      flake = false;
    };
    nx809j-minkipc = {
      url = "github:qualcomm/minkipc/6ab4aedfbbacd366f0e064c1c72b09ad54b31761";
      flake = false;
    };
    nx809j-fastrpc = {
      url = "github:qualcomm/fastrpc/84e3eff90ab902b39ec07eb1b4a87d796b507fcc";
      flake = false;
    };
    edk2-pytool-library = {
      url = "file+https://files.pythonhosted.org/packages/py3/e/edk2_pytool_library/edk2_pytool_library-0.23.18-py3-none-any.whl";
      flake = false;
    };
    edk2-pytool-extensions = {
      url = "file+https://files.pythonhosted.org/packages/py3/e/edk2_pytool_extensions/edk2_pytool_extensions-0.31.4-py3-none-any.whl";
      flake = false;
    };
    mu-onecrypto = {
      url = "file+https://github.com/microsoft/mu_crypto_release/releases/download/v1.1.2-OneCrypto/OneCrypto-Accelerated.zip";
      flake = false;
    };
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      inherit (nixpkgs) lib;
      sources = import ./pkgs/sources.nix inputs;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # The kernel as the module builds it by default: linux-perpetua,
      # cross-compiled on x86_64 for the phone. The legacy path's kernel,
      # Reixo0's nx809j-mainline, is `kernel-mainline`.
      cross = import nixpkgs {
        localSystem = "x86_64-linux";
        crossSystem = "aarch64-linux";
      };
      crossKernel = import ./pkgs/kernel/perpetua { inherit cross sources; };
      nativeKernel = import ./pkgs/kernel/perpetua {
        cross = nixpkgs.legacyPackages.aarch64-linux;
        inherit sources;
      };
      mainlineKernel = import ./pkgs/kernel { inherit cross sources; };

      # Tools that run on the PC: they read the phone's dumps and add them
      # to the store. None of them touches a phone.
      tools = pkgs: {
        firmware-tarball = pkgs.writeShellApplication {
          name = "nx809j-firmware-tarball";
          runtimeInputs = with pkgs; [
            gnutar
            gzip
            coreutils
            findutils
            e2fsprogs
            gawk
          ];
          text = builtins.readFile ./pkgs/firmware/make-tarball.sh;
        };
        stage-phone-files = pkgs.writeShellApplication {
          name = "nx809j-stage-phone-files";
          runtimeInputs = [ pkgs.coreutils ];
          text = builtins.readFile ./bootchain/stage-phone-files.sh;
        };
      };
    in
    {
      nixosModules.default = import ./modules sources;
      nixosModules.nx809j = self.nixosModules.default;

      packages = forSystems (
        pkgs:
        tools pkgs
        // {
          usb-inventory = pkgs.callPackage ./pkgs/phonewave/usb-inventory.nix {
            inherit (sources) phonewaveInventory;
          };
          kernel = crossKernel.kernel;
          kernel-config = crossKernel.kernelConfig;
          # Legacy (kernel.source = "nx809j-mainline").
          kernel-mainline = mainlineKernel.kernel;
          kernel-mainline-config = mainlineKernel.kernelConfig;
          usb-controls-fixture = pkgs.callPackage ./pkgs/phonewave/usb-controls-fixture.nix {
            inherit (sources) phonewaveUsb;
          };
          # npud's frame-generation weights (docs/npu.md has each system's hash).
          npud-fg-weights = (import ./pkgs/build.nix { inherit pkgs sources; }).npudFgWeights;
        }
        // lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "aarch64-linux") (
          let
            p = import ./pkgs { inherit pkgs sources; };
          in
          {
            # Built on an aarch64 machine (hardware.nx809j.buildSystem).
            kernel-native = nativeKernel.kernel;
            inherit (p)
              audioTopology
              hexagonrpc
              tqftpserv
              steinerd
              hapticd
              braun
              dmail
              irisVaapi
              fastrpc
              sleepPolicy
              bootDefault
              ;
          }
        )
        // lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") (
          let
            # The parts of the boot chain that need no phone files.
            chain = import ./bootchain {
              nixpkgs = nixpkgs.outPath;
              inherit pkgs sources;
              inherit (crossKernel) kernel dtbName;
              phoneFiles = import ./bootchain/phone-files.nix {
                inherit pkgs;
                spec = { };
              };
            };
          in
          {
            # Opt in explicitly. A VM closure does not belong in the default checks.
            usb-controls-fixture-systemd-test = pkgs.callPackage ./tests/usb-controls-fixture.nix {
              fixture = self.packages.x86_64-linux.usb-controls-fixture;
            };
            inherit (chain)
              efisp
              canoeBds
              espDispatch
              gptTool
              ;
          }
        )
      );

      # An example system: the module and nothing personal. The firmware
      # hash is a placeholder; replace it with your phone's (docs/firmware.md).
      nixosConfigurations.example = nixpkgs.lib.nixosSystem {
        modules = [
          self.nixosModules.default
          ./examples/configuration.nix
        ];
      };

      # Evaluation only: CI cannot build an aarch64 kernel or the phone's
      # firmware (it is not public).
      checks = forSystems (
        pkgs:
        let
          drvOf =
            name: system:
            pkgs.writeText name (
              builtins.unsafeDiscardStringContext system.config.system.build.toplevel.drvPath
            );
          # The legacy path: Reixo0's kernel through Mu-Silicium.
          legacy = self.nixosConfigurations.example.extendModules {
            modules = [ { hardware.nx809j.kernel.source = "nx809j-mainline"; } ];
          };
        in
        {
          example-evaluates = drvOf "nx809j-example-drv" self.nixosConfigurations.example;
          example-legacy-evaluates = drvOf "nx809j-example-legacy-drv" legacy;
          # The NPU with QNN, npud and its OCR models (unfree, evaluation
          # only), with share/ocr linked into the system profile.
          example-ocr-evaluates =
            let
              ocrSystem = self.nixosConfigurations.example.extendModules {
                modules = [
                  {
                    hardware.nx809j.npu.qnn.enable = true;
                    hardware.nx809j.npu.npud.ocrModels.enable = true;
                  }
                ];
              };
            in
            assert nixpkgs.lib.assertMsg (builtins.elem "/share/ocr" ocrSystem.config.environment.pathsToLink)
              "ocrModels: /share/ocr is not in environment.pathsToLink, so /run/current-system/sw/share/ocr is missing";
            drvOf "nx809j-example-ocr-drv" ocrSystem;
          # Evaluation only: never upload QNN contexts to a cache.
          example-photo-evaluates =
            let
              system = self.nixosConfigurations.example.extendModules {
                modules = [
                  {
                    hardware.nx809j.npu.qnn.enable = true;
                    hardware.nx809j.npu.npud.ocrModels.enable = true;
                    hardware.nx809j.npu.npud.photoModels.enable = true;
                  }
                ];
              };
              cfg = system.config;
              npud = cfg.hardware.nx809j.npu.npud;
              modelArg = models: "--models ${models.package}/share/npud/models";
            in
            assert !self.nixosConfigurations.example.config.hardware.nx809j.npu.npud.photoModels.enable;
            assert builtins.elem "/share/denial-photo-search" cfg.environment.pathsToLink;
            assert nixpkgs.lib.hasSuffix "${modelArg npud.ocrModels} ${modelArg npud.photoModels}"
              cfg.systemd.services.npud.serviceConfig.ExecStart;
            drvOf "nx809j-example-photo-drv" system;
          # Wi-Fi keeps wlan0 and the persist MAC whichever of ath12k and
          # nx809j-wifi-mac comes first at boot (modules/network.nix).
          wifi-mac-reapply =
            let
              example = self.nixosConfigurations.example.config;
              link = example.systemd.network.links."10-nx809j-wlan";
              service = example.systemd.services.nx809j-wifi-mac.serviceConfig;
            in
            assert nixpkgs.lib.assertMsg (
              link.matchConfig.Driver == "ath12k_wifi7_pci" && link.linkConfig.Name == "wlan0"
            ) "10-nx809j-wlan.link no longer names ath12k's device wlan0";
            assert nixpkgs.lib.assertMsg (
              service ? ExecStartPost
            ) "nx809j-wifi-mac no longer re-adds a device that came before its .link file";
            pkgs.runCommand "nx809j-wifi-mac-reapply-test" { } ''
              ${pkgs.bash}/bin/bash ${./device/nx809j-wifi-mac-reapply-test.sh} ${./device/nx809j-wifi-mac-reapply.sh}
              touch $out
            '';
          # nx809j-fan-mode: the trips it writes, and its bus contract.
          fan-mode =
            pkgs.runCommand "nx809j-fan-mode-test"
              {
                nativeBuildInputs = [
                  pkgs.dbus
                  (pkgs.python3.withPackages (ps: [ ps.dbus-fast ]))
                ];
              }
              ''
                cp ${./device/nx809j-fan-mode.py} nx809j-fan-mode.py
                cp ${./device/nx809j-fan-mode-test.py} nx809j-fan-mode-test.py
                cp ${./device/nx809j-fan-mode-trips-test.py} nx809j-fan-mode-trips-test.py
                python3 nx809j-fan-mode-trips-test.py ${./pkgs/kernel/perpetua/heat-policy.json}
                dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
                  python3 nx809j-fan-mode-test.py ${./pkgs/kernel/perpetua/heat-policy.json}
                touch $out
              '';
        }
      );

      formatter = forSystems (pkgs: pkgs.nixfmt);
    };
}
