# Phonewave's fingerprint stack for the NX809J's Goodix ultrasonic sensor
# (services/fingerprint, MIT; image/recipes/fingerprint-phonewave/PKGBUILD
# builds the same parts for Arch). docs/fingerprint.md.
#
#   libfprint  libfprint 1.94.100 with Phonewave's uff driver, which starts
#              the helper for every operation
#   fprintd    fprintd on that libfprint
#   stack      the helper (Rust), the Goodix sensor worker, the Gatekeeper
#              PIN worker, secure storage, the touch contact child and the
#              calibration import
#
# Differences from the Arch package, all for NixOS:
#   - the programs link dynamically (the PKGBUILD links them statically
#     against its cross compiler's libc);
#   - the helper looks for the workers in /run/phonewave-fingerprint/programs
#     and the uff driver for the sensor's description in
#     /run/phonewave-fingerprint/tail: the helper refuses files with a
#     group-writable parent (/nix/store) or more than one link (the store's
#     hard links), so ../../modules/fingerprint.nix copies them there; the
#     helper's lock is in the same folder, which fprintd may write;
#   - on the mainline port's kernel the sensor control node is
#     /dev/goodix_fp and its driver goodix-tee-fp; linux-perpetua (kernel
#     "perpetua") calls them /dev/tee_fp and tee-fp, as Phonewave's sources
#     do. Same ioctls and state structure.
{
  lib,
  stdenv,
  rustPlatform,
  runCommand,
  python3,
  libfprint,
  fprintd,
  sources,
  # hardware.nx809j.kernel.source: "nx809j-mainline" or "perpetua".
  kernelSource ? "nx809j-mainline",
}:
let
  fp = "${sources.phonewave}/services/fingerprint";
  run = "/run/phonewave-fingerprint";
  perpetua = kernelSource == "perpetua";
  kernelTree = if perpetua then sources.perpetua else sources.linux;

  stack = stdenv.mkDerivation {
    pname = "phonewave-fingerprint";
    version = "0-unstable-2026-12-17";
    unpackPhase = ''
      cp -r --no-preserve=mode ${fp} fp
      cp -r --no-preserve=mode ${sources.quicTeec} quic-teec
      cp -r --no-preserve=mode ${sources.qcbor} qcbor
      cp -r --no-preserve=mode ${sources.minkipc} minkipc
    '';
    postPatch = ''
      for p in fp/uff/deps/minkipc/*.patch; do patch -d minkipc -Np1 < "$p"; done
    ''
    + lib.optionalString (!perpetua) ''
      # goodix-probe.c is included by the worker.
      substituteInPlace fp/goodix/goodix-service-worker.c fp/goodix/goodix-probe.c \
        --replace-fail '"/dev/tee_fp"' '"/dev/goodix_fp"'
      substituteInPlace fp/goodix/goodix-probe.c \
        --replace-fail '"/sys/bus/platform/drivers/tee-fp"' '"/sys/bus/platform/drivers/goodix-tee-fp"'
    ''
    + ''
      # asama, 2026-12-17: the trusted app's post-enrol stitch (1001/24, slide
      # enrolment) answered -90 right after the template was saved (1000/9
      # status 0), and every later command of the session failed, so no
      # enrolment completed. Skip the stitch: the template stays as saved,
      # and verification stitches it itself (the comment above that call).
      # Experimental; reported to Phonewave.
      # The -90 is QCOMTEE_MSG_ERROR_DEFUNCT: the app died in the stitch.
      # A template saved without it never matched (3 of 3 NoMatch), so the
      # experiment now enrols without slide mode, where the app stitches as
      # it saves (1000/9) and asks for no 1001/24.
      substituteInPlace fp/goodix/goodix-worker-ops.c --replace-fail \
        'if (!ret && w->slide_enroll) ret = simple(w, 1001, 24);' \
        'if (!ret && w->slide_enroll) fputs("Goodix post-enroll stitch skipped\n", stderr);' \
        --replace-fail \
        'w->slide_enroll = ((uint8_t *)full)[0x90] != 0;' \
        'w->slide_enroll = false; if (((uint8_t *)full)[0x90]) fputs("Goodix slide enrolment offered; enrolling without it\n", stderr);'
      # The contact child takes "the one direct multitouch device" and gives
      # up when there are two: a Razer Kishi V2 on USB-C adds one, and every
      # lock-screen verify then failed ("DFP1 unavailable", 2026-12-17).
      # Only the phone's own bus counts: skip USB, Bluetooth and virtual
      # devices. Reported to Phonewave.
      substituteInPlace fp/uff/uff-contact.h --replace-fail \
        '        if (fd<0) continue;' \
        '        if (fd<0) continue;
        { struct input_id bus; if (ioctl(fd,EVIOCGID,&bus) || bus.bustype==BUS_USB || bus.bustype==BUS_BLUETOOTH || bus.bustype==BUS_VIRTUAL) {close(fd);continue;} }'
      substituteInPlace fp/uff/calibration \
        --replace-fail '/usr/lib/modules/$(uname -r)/fingerprint/sensor.conf' '${run}/tail/fingerprint/sensor.conf'
    '';
    buildPhase = ''
      runHook preBuild
      inc=$PWD/include
      mkdir -p $inc/linux out
      cp fp/uff/include/linux/*.h $inc/linux/
      # The running kernel's TEE interface (qcomtee's object calls).
      cp ${kernelTree}/include/uapi/linux/tee.h $inc/linux/
      deps="-DUSE_QCBOR -I$inc -Iquic-teec/libqcomtee/include -Iqcbor/inc"
      mink="-Iquic-teec/libqcomtee/src -Iminkipc/listeners/libfsservice/fs -Iminkipc/listeners/libfsservice/gpfs -Iminkipc/listeners/libfsservice/cmn"
      cc="$CC -std=gnu11 -D_GNU_SOURCE -O2 -g"
      for f in libqcomtee/src/qcomtee_object.c libqcomtee/src/objects/credentials_obj.c \
          libqcomtee/src/objects/mem_obj.c; do
        $cc -fPIC $deps -Iquic-teec/libqcomtee/src -c quic-teec/$f -o out/$(basename $f).o
      done
      for f in UsefulBuf ieee754 qcbor_encode qcbor_decode qcbor_err_to_str; do
        $cc -fPIC $deps -c qcbor/src/$f.c -o out/$f.o
      done
      $AR qcs out/libtee.a out/*.o
      $cc -Wall -Wextra -pthread $deps $mink \
        fp/goodix/goodix-service-worker.c fp/goodix/goodix-worker-ops.c \
        fp/goodix/keymaster-shared-secret.c fp/goodix/keymaster-wrapped-key.c \
        out/libtee.a -o out/goodix-worker
      $cc -Wall -Wextra -pthread $deps -Iquic-teec/libqcomtee/src \
        -DGATEKEEPER_STATE_DIRECTORY='"/var/lib/goodix-gatekeeper"' fp/gatekeeper/gatekeeper-worker.c \
        fp/goodix/gatekeeper-qcomtee.c fp/goodix/gatekeeper.c fp/goodix/keymaster-shared-secret.c \
        out/libtee.a -o out/goodix-gatekeeper-worker
      $cc -Wall -Wextra -Wno-unused-function -pthread $deps $mink \
        fp/goodix/secure-storage-service.c fp/goodix/secure-storage.c \
        out/libtee.a -o out/goodix-secure-storage
      $cc -Wall -Wextra fp/uff/uff-touch-contact.c -o out/touch
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      lib=$out/lib/phonewave-fingerprint
      install -Dm755 out/goodix-worker out/goodix-gatekeeper-worker out/goodix-secure-storage \
        out/touch -t $lib
      install -Dm755 fp/uff/calibration $lib/calibration
      runHook postInstall
    '';
    meta = {
      description = "Phonewave's fingerprint workers for the Goodix sensor of the NX809J";
      homepage = "https://github.com/denialwm/phonewave";
      license = lib.licenses.mit;
      platforms = [ "aarch64-linux" ];
    };
  };

  helper = rustPlatform.buildRustPackage {
    pname = "phonewave-fingerprint-helper";
    version = "0.1.0-unstable-2026-12-17";
    src = "${fp}/uff/helper";
    cargoLock.lockFile = "${fp}/uff/helper/Cargo.lock";
    # Its fake contact child is a shell script that runs `sleep` and
    # `touch` with PATH=/usr/bin:/bin, which the build sandbox lacks.
    checkFlags = [ "--skip=tests::an_enrollment_finishes_only_after_the_contact_withdrew" ];
    postPatch = ''
      substituteInPlace src/main.rs \
        --replace-fail 'const PROGRAMS: &str = "/usr/lib/phonewave-fingerprint";' \
                       'const PROGRAMS: &str = "${run}/programs";' \
        --replace-fail 'const LOCK: &str = "/run/lock/phonewave-fingerprint.lock";' \
                       'const LOCK: &str = "${run}/helper.lock";'
    '';
    meta = {
      description = "Phonewave's fingerprint helper, which fprintd's uff driver starts";
      license = lib.licenses.mit;
      platforms = [ "aarch64-linux" ];
      mainProgram = "phonewave-fingerprint-helper";
    };
  };

  # libfprint at the release nixpkgs has (v1.94.100, Phonewave's pin), with
  # the uff driver.
  libfprintUff = libfprint.overrideAttrs (old: {
    pname = "libfprint-phonewave";
    patches = (old.patches or [ ]) ++ [
      "${fp}/uff/libfprint/0001-fix-tests-without-introspection.patch"
      "${fp}/uff/libfprint/0002-platform-device-discovery.patch"
      "${fp}/uff/libfprint/0003-build-uff-driver.patch"
      "${fp}/uff/libfprint/0004-allow-close-while-suspended.patch"
    ];
    postPatch =
      (old.postPatch or "")
      + ''
        cp ${fp}/uff/libfprint/uff.c libfprint/drivers/uff.c
        cp ${fp}/uff/libfprint/test-uff-suspend.c tests/test-uff-suspend.c
      ''
      # The mainline port's driver for the sensor is goodix-tee-fp (see the
      # top); Perpetua's is tee-fp, as the source says.
      + lib.optionalString (!perpetua) ''
        substituteInPlace libfprint/drivers/uff.c --replace-fail \
          '.platform_driver = "tee-fp", .platform_compatible = "goodix,gum5228"' \
          '.platform_driver = "goodix-tee-fp", .platform_compatible = "goodix,gum5228"'
      '';
    env = (old.env or { }) // {
      NIX_CFLAGS_COMPILE = toString [
        ''-DUFF_HELPER="${lib.getExe helper}"''
        ''-DUFF_SENSOR="${run}/tail/fingerprint/sensor.conf"''
      ];
    };
    # meson lists the tests at configure time with Python's GObject.
    nativeBuildInputs = old.nativeBuildInputs ++ [
      (python3.withPackages (p: [ p.pygobject3 ]))
    ];
    # The test suite needs umockdev recordings of USB readers.
    doInstallCheck = false;
  });
  # What Phonewave's boot tail carries for this phone, with the trusted app
  # (`firmware`, ./firmware.nix): the sensor's description and Denial's mark.
  tail =
    firmware:
    runCommand "nx809j-fingerprint-tail" { } ''
      t=${sources.phonewave}/devices/nx809j/boot/tail
      install -Dm644 $t/fingerprint/sensor.conf $out/fingerprint/sensor.conf
      install -Dm644 $t/denial/fingerprint.json $out/denial/fingerprint.json
      install -Dm644 ${firmware}/goodixfp64.elf $out/firmware/goodix/goodixfp64.elf
    '';
in
{
  inherit stack helper tail;
  libfprint = libfprintUff;
  fprintd = (fprintd.override { libfprint = libfprintUff; }).overrideAttrs { doCheck = false; };
}
