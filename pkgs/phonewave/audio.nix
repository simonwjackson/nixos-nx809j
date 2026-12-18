# Phonewave's audio for the NX809J on linux-perpetua (docs/perpetua.md,
# "Calls"; Phonewave devices/nx809j/README.md, "Audio"):
#
#   topology      qcom/kaanapali/Nubia-NX809J-tplg.bin from Phonewave's m4
#                 and its AudioReach macros (services/audio/topology)
#   ucm2          alsa-ucm-conf with Phonewave's profiles (HiFi, Voice Call)
#   callaudio     the user service that puts the card on "Voice Call" while
#                 dmail has a call
#   voicegen      the voice profile generator (services/audio/voicegen) with
#                 ARGS, built for the build machine
#   voiceProfile  qcom/kaanapali/Nubia-NX809J-voice.bin, made by voicegen
#                 from the phone's stock ACDB (`acdb`, a phone file by hash).
#                 Vendor data: never in a cache.
#
# `pkgs` is the phone's package set; `buildPkgs` the build machine's (the
# voice profile is data and builds where the generator runs).
{
  pkgs,
  buildPkgs,
  phonewave,
  args,
  # The stock MTP_canoe_wsa884x_acdb_cal.acdb (vendor/etc/acdbdata), or null.
  acdb ? null,
}:
let
  inherit (pkgs) lib;
  device = "${phonewave}/devices/nx809j";
  audio = "${phonewave}/services/audio";
in
rec {
  topology =
    buildPkgs.runCommand "nx809j-phonewave-topology"
      {
        nativeBuildInputs = [
          buildPkgs.m4
          buildPkgs.alsa-utils
        ];
      }
      ''
        m4 -I ${audio}/topology ${device}/audio/topology/Nubia-NX809J.m4 > Nubia-NX809J.conf
        mkdir -p $out/lib/firmware/qcom/kaanapali
        # alsatplg names the back ends' own widgets, which the kernel adds, as
        # undefined (Phonewave's README).
        alsatplg -c Nubia-NX809J.conf -o $out/lib/firmware/qcom/kaanapali/Nubia-NX809J-tplg.bin
        test -s $out/lib/firmware/qcom/kaanapali/Nubia-NX809J-tplg.bin
      '';

  ucm2 = pkgs.runCommand "nx809j-phonewave-ucm2" { } ''
    mkdir -p $out
    cp -r ${pkgs.alsa-ucm-conf}/share/alsa/ucm2/. $out/
    chmod -R u+w $out
    cp -r ${audio}/ucm/ucm2/. $out/
    test -e $out/Qualcomm/kaanapali/Nubia-NX809J/VoiceCall.conf
  '';

  callaudio = pkgs.rustPlatform.buildRustPackage {
    pname = "callaudio";
    version = "0.1.0-${builtins.substring 0 7 (phonewave.rev or "phonewave")}";
    src = "${audio}/callaudio";
    cargoLock.lockFile = "${audio}/callaudio/Cargo.lock";
    nativeBuildInputs = [ pkgs.pkg-config ];
    buildInputs = [
      pkgs.pipewire
      pkgs.alsa-lib
    ];
    doCheck = false;
    postInstall = ''
      install -Dm644 packaging/callaudio.service $out/lib/systemd/user/callaudio.service
      install -Dm644 packaging/org.callaudio.service $out/share/dbus-1/services/org.callaudio.service
      sed -i "s|/usr/bin/callaudio|$out/bin/callaudio|g" \
        $out/lib/systemd/user/callaudio.service $out/share/dbus-1/services/org.callaudio.service
    '';
    meta = {
      description = "Puts the sound card on its voice call profile while the modem has a call";
      license = lib.licenses.mit;
      mainProgram = "callaudio";
    };
  };

  # voicegen's Makefile clones ARGS; here ARGS is an input, built as the
  # Makefile builds it, and make then builds the recorder and voicegen.
  voicegen = buildPkgs.stdenv.mkDerivation {
    pname = "phonewave-voicegen";
    version = "0-${builtins.substring 0 7 (phonewave.rev or "phonewave")}";
    src = "${audio}/voicegen";
    # autoreconf runs in ARGS's tree below, not in voicegen's.
    nativeBuildInputs = with buildPkgs; [
      autoconf
      automake
      libtool
      pkg-config
      python3
    ];
    # ARGS's ATS sources build with -include glib.h.
    buildInputs = [ buildPkgs.glib ];
    env.NIX_CFLAGS_COMPILE = "-I${buildPkgs.glib.dev}/include/glib-2.0 -I${buildPkgs.glib.out}/lib/glib-2.0/include";
    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      mkdir -p build
      cp -r --no-preserve=mode ${args} build/args
      chmod -R u+w build/args
      (cd build/args && autoreconf -fi && ./configure --with-dummy_diag --without-cutils \
        --with-syslog --without-ats_transport_tcp_ip)
      make -C build/args -j$NIX_BUILD_CORES CFLAGS="-g -O2 -I$PWD/host -Wno-error"
      make build/voicegen build/lib/libar-gpr.so.1
      runHook postBuild
    '';
    installPhase = ''
      mkdir -p $out
      cp -r . $out/voicegen
    '';
    dontFixup = true;
  };

  voiceProfile =
    if acdb == null then
      null
    else
      buildPkgs.runCommand "nx809j-voice-profile"
        {
          nativeBuildInputs = [ buildPkgs.python3 ];
          preferLocalBuild = true;
          allowSubstitutes = false;
          meta.license = lib.licenses.unfree;
        }
        ''
          vault=$PWD/vault
          dir=$vault/nx809j/reference/stock-audio-b/vendor/etc/acdbdata/canoe_mtp_wsa884x
          mkdir -p $dir
          ln -s ${acdb} $dir/MTP_canoe_wsa884x_acdb_cal.acdb
          cp -r ${voicegen}/voicegen gen
          chmod -R u+w gen
          mkdir -p $out/lib/firmware/qcom/kaanapali
          python3 gen/voiceprofile.py ${device}/audio/voice.toml \
            $out/lib/firmware/qcom/kaanapali/Nubia-NX809J-voice.bin --vault $vault
          test -s $out/lib/firmware/qcom/kaanapali/Nubia-NX809J-voice.bin
        '';
}
