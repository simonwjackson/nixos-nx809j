# The phone's userland packages, for the phone's own package set (`pkgs`,
# aarch64-linux). The kernel and the firmware are separate (./kernel,
# ./firmware): they build on the build machine (../modules/default.nix).
#
# Every file taken from the port (Reixo0/nx809j-mainline) is read from the
# `nx809j-port` input, so a bump of the port brings its changes. `portFile`
# fails evaluation when the port moves or drops a file, so `nix flake check`
# after a bump of the port (../docs/tracking.md) catches it.
{ pkgs, sources }:
let
  inherit (pkgs) lib;
  portFile =
    path:
    let
      file = "${sources.port}/${path}";
    in
    # Each file enters the store on its own, under its own name: a unit
    # then refers to that file, not to the whole port source.
    if builtins.pathExists file then
      builtins.path {
        path = file;
        name = baseNameOf path;
      }
    else
      throw "nx809j: the port has no ${path} any more";
  rootfs = "device/rootfs";
  # The camera pin's nx809j files: braun's profiles, braun-loopback's module
  # options.
  cameraRootfs = "${sources.phonewaveCamera}/devices/nx809j/rootfs";
  # What Phonewave's image gives every phone (hapticd's config).
  phonewaveImage = "${sources.phonewave}/image/rootfs";
in
rec {
  inherit portFile;
  portRootfs = path: portFile "${rootfs}/${path}";
  inherit cameraRootfs phonewaveImage;

  # The AudioReach topology, built from source (redistributable).
  audioTopology = pkgs.callPackage ./audio-topology.nix {
    library = sources.audioreach;
    m4File = portFile "audio/topology/Nubia-NX809J.m4";
  };

  # hexagonrpc at the commit the port packages, with its audio PD patch
  # (-a creates the static audio PD; file-backed fopen for voice modules).
  hexagonrpc = pkgs.hexagonrpc.overrideAttrs (old: {
    version = "0.5.0-unstable-da7a374";
    src = sources.hexagonrpc;
    patches = (old.patches or [ ]) ++ [
      (portFile "fedora/hexagonrpc/0001-hexagonrpcd-create-the-audio-PD.patch")
    ];
  });

  # tqftpserv 1.3, as the port packages it (fedora/rpm/tqftpserv.spec).
  # nixpkgs has a 2025 snapshot without the modem_pr and vendor paths the
  # modem asks for. 1.3 looks next to each remoteproc's firmware in the
  # firmware_class.path directory (/run/current-system/firmware) first.
  tqftpserv = pkgs.tqftpserv.overrideAttrs (old: {
    version = "1.3";
    src = sources.tqftpserv;
    buildInputs = old.buildInputs ++ [ pkgs.xz ];
    postPatch = "";
  });

  # alsa-ucm-conf plus the port's NX809J profile.
  ucm2 = pkgs.runCommand "nx809j-ucm2" { } ''
    mkdir -p $out
    cp -r ${pkgs.alsa-ucm-conf}/share/alsa/ucm2/. $out/
    chmod -R u+w $out
    cp -r ${portFile "${rootfs}/usr/share/alsa/ucm2"}/. $out/
  '';

  # The HID attributes for usbGadget.hid (../modules/usb-gadget.nix).
  usbHidProfiles = pkgs.callPackage ./phonewave/usb-hid-profiles.nix {
    usbHid = pkgs.callPackage ./phonewave/usb-hid.nix { inherit (sources) phonewaveUsb; };
  };

  # Adreno 840 microcode from linux-firmware, not from the phone (the
  # port's firmware/README.md: mainline does not work with the phone's newer
  # GMU firmware).
  gpuMicrocode = pkgs.runCommand "nx809j-gpu-microcode" { } ''
    mkdir -p $out/lib/firmware/qcom
    for f in gen80200_sqe.fw gen80200_gmu.bin gen80200_aqe.fw; do
      src=${pkgs.linux-firmware}/lib/firmware/qcom/$f
      if [ -e "$src" ]; then cp "$src" $out/lib/firmware/qcom/
      elif [ -e "$src.zst" ]; then cp "$src.zst" $out/lib/firmware/qcom/
      else echo "linux-firmware has no qcom/$f" >&2; exit 1
      fi
    done
  '';

  # The redistributable firmware: GPU microcode and the audio topology. Real
  # files, not symlinks: NixOS links each firmware file to its source, which
  # must sit in the same tree.
  publicFirmware = pkgs.runCommand "nx809j-public-firmware" { } ''
    mkdir -p $out
    cp -rL --no-preserve=mode ${gpuMicrocode}/. ${audioTopology}/. $out/
  '';

  # Realtek USB Ethernet firmware (docks, adapters). The module turns the
  # redistributable firmware off (it would clash with the phone's own qcom
  # and ath12k files), so this takes only rtl_nic from linux-firmware.
  usbEthernetFirmware = pkgs.runCommand "nx809j-usb-ethernet-firmware" { } ''
    mkdir -p $out/lib/firmware
    cp -r --no-preserve=mode ${pkgs.linux-firmware}/lib/firmware/rtl_nic $out/lib/firmware/
  '';

  # Phonewave services (MIT): sensors, vibration, cameras.
  steinerd = pkgs.callPackage ./phonewave/steinerd.nix { inherit (sources) phonewave; };
  hapticd = pkgs.callPackage ./phonewave/hapticd.nix { inherit (sources) phonewave; };
  braun = pkgs.callPackage ./phonewave/braun.nix { phonewave = sources.phonewaveCamera; };
  # Phonewave main: dmail, the modem service.
  dmail = pkgs.callPackage ./phonewave/dmail.nix { inherit (sources) phonewave; };

  # Qualcomm's FastRPC userspace for the CDSP (cdsprpcd, libcdsprpc).
  fastrpc = pkgs.callPackage ./fastrpc.nix { src = sources.fastrpc; };

  # The QNN runtime, its headers, npud and their Python (./qnn), from a
  # package set that allows exactly those unfree packages. Only
  # ../modules/qnn.nix uses it, when its option accepts the licence.
  qnn =
    let
      names =
        (import ./qnn {
          pkgs = null;
          fastrpc = null;
          phonewave = null;
        }).unfreeNames;
    in
    import ./qnn {
      pkgs = import pkgs.path {
        localSystem = pkgs.stdenv.hostPlatform.system;
        config.allowUnfreePredicate = p: builtins.elem (lib.getName p) names;
      };
      inherit fastrpc;
      phonewave = sources.phonewaveNpud;
    };

  # VA-API decode through the Iris V4L2 decoder, with the port's patches.
  irisVaapi = pkgs.callPackage ./iris-vaapi.nix {
    src = sources.irisVaapi;
    patches = map (p: portFile "fedora/iris-vaapi/${p}") [
      "0001-decode-skip-capture-pictures-without-a-client-timest.patch"
      "0002-vaapi-report-YUV420-for-the-10-bit-profiles-too.patch"
      "0003-Work-inside-Firefox-s-RDD-sandbox.patch"
    ];
  };

  # The port's QMI LOC -> NMEA bridge for GeoClue, with one log fix.
  gnss = pkgs.runCommand "nx809j-gnss" { } ''
    install -Dm755 ${portFile "${rootfs}/usr/libexec/nx809j-gnss"} "$out/libexec/nx809j-gnss"
    cd "$out/libexec"
    patch -p1 < ${./patches/session-log.patch}
    ${pkgs.python3}/bin/python3 -m py_compile nx809j-gnss
    rm -r __pycache__
  '';

  # The port's sleep policy (s2idle while the screen is off, wake on Wi-Fi
  # and modem), with ./patches/nx809j-sleep-nixos.patch.
  sleepPolicy = pkgs.runCommand "nx809j-sleep" { } ''
    mkdir -p src/${rootfs}/usr/bin
    cp ${portFile "${rootfs}/usr/bin/nx809j-sleep"} src/${rootfs}/usr/bin/nx809j-sleep
    chmod u+w src/${rootfs}/usr/bin/nx809j-sleep
    (cd src && patch -p1 < ${./patches/nx809j-sleep-nixos.patch})
    install -Dm755 src/${rootfs}/usr/bin/nx809j-sleep $out/bin/nx809j-sleep
    ${pkgs.python3}/bin/python3 -m py_compile $out/bin/nx809j-sleep
    rm -rf $out/bin/__pycache__
  '';

  # ModemManager with the upstream fix for multiplexed bearers (0edcb916,
  # not in a release): without it ModemManager aborts at every stop and
  # every suspend with mobile data up on IPA.
  modemmanager = pkgs.modemmanager.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./patches/base-manager-fix-cleanup-of-multiplexed-bearers.patch
    ];
  });

  # NetworkManager that leaves modems to ModemManager's own suspend
  # handling; without it mobile data dropped at every s2idle entry.
  networkmanager = pkgs.networkmanager.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./patches/keep-modems-through-suspend.patch
      # Phonewave's networkmanager-denial (image/recipes): Wi-Fi with
      # wake-on-WLAN stays up on wake, its DHCP lease renewed in place.
      ./patches/keep-wowlan-connected-on-wake.patch
    ];
  });

  # Switch Canoe's default entry between Linux and Android from Linux.
  # Phonewave's fingerprint stack (MIT) for the Goodix sensor (./fingerprint).
  fingerprint = pkgs.callPackage ./fingerprint { inherit sources; };

  bootDefault = pkgs.writeShellApplication {
    name = "nx809j-boot-default";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnused
      pkgs.gnugrep
    ];
    text = builtins.readFile ../device/nx809j-boot-default.sh;
  };
}
