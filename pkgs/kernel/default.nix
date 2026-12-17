# Mainline Linux for the Nubia RedMagic 11 Pro (NX809J, SM8850 "Kaanapali"),
# built with LLVM (`LLVM=1`) as the port's scripts/build.sh builds it.
#
# Source: Reixo0/linux branch nx809j (linux-next with the port's patches/
# applied), the flake input `nx809j-linux`. Config: arm64 `defconfig`, then
# the port's configs/nx809j.config and ./extra.config merged with
# merge_config.sh -m, then olddefconfig (scripts/build.sh `config`).
#
# One difference from scripts/build.sh: the port builds its bring-up
# initramfs into the kernel (CONFIG_INITRAMFS_SOURCE). NixOS brings its own
# initrd, so this kernel has none built in.
#
# `cross` is a nixpkgs set whose host platform is aarch64-linux. It may be a
# cross set (build on x86_64, the default of the NixOS module) or a native
# aarch64 set.
#
# Outputs:
#   kernel        linuxManualConfig derivation: out has Image (EFI stub),
#                 dtbs/qcom/kaanapali-nubia-nx809j.dtb, config, System.map;
#                 the modules output has lib/modules/<version>.
#   kernelConfig  the resolved .config.
#   dtbName       qcom/kaanapali-nubia-nx809j (relative to dtbs/).
{
  cross,
  sources,
  # Extra kernel patches, applied after ./patches.
  extraPatches ? [ ],
  # Extra config fragments, merged after ./extra.config.
  extraFragments ? [ ],
}:
let
  inherit (cross) lib;
  # Native LLVM of the build machine: clang and lld are cross-capable by
  # themselves, and the host tools (fixdep, ...) need a clang that targets
  # the build machine.
  buildLlvm = cross.pkgsBuildBuild.llvmPackages;

  # The version comes from the source itself, so a bump of `nx809j-linux`
  # needs no edit here: the Makefile's VERSION.PATCHLEVEL.SUBLEVEL and
  # EXTRAVERSION, then linux-next's localversion-next (for example
  # 7.3.0-next-20261022). The port's config sets CONFIG_LOCALVERSION="-nx809j"
  # and turns LOCALVERSION_AUTO off; the config check below enforces both.
  makefile = builtins.readFile "${sources.linux}/Makefile";
  field =
    name:
    let
      m = builtins.match ".*\n${name} =[ ]*([^\n]*)\n.*" makefile;
    in
    if m == null then throw "nx809j kernel: no ${name} in the Makefile" else lib.head m;
  next = "${sources.linux}/localversion-next";
  localversion =
    if builtins.pathExists next then lib.removeSuffix "\n" (builtins.readFile next) else "";
  version = "${field "VERSION"}.${field "PATCHLEVEL"}.${field "SUBLEVEL"}${field "EXTRAVERSION"}${localversion}";
  modDirVersion = "${version}-nx809j";
  dtbName = "qcom/kaanapali-nubia-nx809j";
  fragment = "${sources.port}/configs/nx809j.config";
  # This flake's additions to the port's config (./extra.config).
  fragments = [ ./extra.config ] ++ extraFragments;

  # This flake's patches, on top of the port's already-patched tree. They
  # are being sent to the port; each one that lands there is dropped here.
  #   0001-0011  PMIC5 Gen4 ADC (v2 series) and the case, crystal and
  #              camera-flash thermistors as thermal zones
  #   0012       the heat policy: stock's CPU and GPU steps on the case
  #              temperature, the fan by case temperature, a 90 °C backstop
  #   0013       drm/edid: 2880x1800 at 60 Hz for the YMK EM160TP-A monitor
  #   0014       panel: a wake from the always-on picture leaves idle mode
  #              fully (panel_raydium_rm692h5.idle_exit, default 2)
  #   0015-0016  Neil Armstrong's Iris gen2 encoder fixes (linux-media v2):
  #              keyframe flags and the encoder frame rate
  #   0017       camera sensors on one CCI bus hold it while they power up
  #              or down (the front camera's probe timed out without it)
  #   0018-0019  drm/msm DP fixes from msm-next (190629f1cdcd, 316f1496d730):
  #              no link teardown after a failed enable, no sink requests
  #              while the link clocks are off (resets on undock)
  #   0020       drm/msm DP: set the LTTPR (retimer) up again before link
  #              training and fall back to transparent mode, as i915 does
  #   0021       the CDSP (the NPU) boots: the port's own patches/0326, which
  #              the pinned port predates (drop at the next bump)
  #   0022-0025  the port's kernel after the pin (Reixo0/linux nx809j
  #              29c3dcfb1, 5cfebec48, 095b54e10, c96958edb): Wi-Fi dead after
  #              sleep. The CESTA D0 vote for the Wi-Fi PCIe link is sometimes
  #              never served at an s2idle resume; 0025 restarts the state
  #              machine and votes again, 0022-0024 give the CRM switch time.
  #              Drop them when nx809j-linux moves past c96958edb.
  #   0026-0029  the fingerprint's kernel side, from the port's kernel after
  #              the pin (Reixo0/linux nx809j f54bd115a, 49cfe5bb3, 59bc2d27c,
  #              556e3ced8; port patches 0340, 0341, 0346, 0347): the
  #              touchscreen's screen-off FOD release, s2idle while the
  #              sensor is powered, qcomtee loads the 14 MiB Goodix trusted
  #              app from a CMA block taken at module load, and releases
  #              its objects without a full RCU wait (docs/fingerprint.md).
  #              Drop them when nx809j-linux moves past 556e3ced8.
  #   0030       the watchdog core feeds the watchdog while a system sleep
  #              transition has user space (systemd, its pinger) frozen, for
  #              at most one timeout: a slow device suspend or resume (a
  #              3 s Wi-Fi wake, a 10 s remoteproc wait) fired the pretimeout
  #              panic and reset the phone in s2idle, with no log.
  patches = [
    ./patches/0001-gen4-channel-binding.patch
    ./patches/0002-adc-hardware-enums.patch
    ./patches/0003-gen4-adc.patch
    ./patches/0004-gen4-adc-tm.patch
    ./patches/0005-adc-virtual-channels.patch
    ./patches/0006-gen4-master-binding.patch
    ./patches/0007-gen4-master-adc.patch
    ./patches/0008-gen4-clamp-resistance.patch
    ./patches/0009-adc-sdam-interrupt-names.patch
    ./patches/0010-pmk8850-adc.patch
    ./patches/0011-nx809j-thermistors.patch
    ./patches/0012-nx809j-heat-policy.patch
    ./patches/0013-edid-em160tp-a-60hz.patch
    ./patches/0014-rm692h5-idle-exit.patch
    ./patches/0015-iris-gen2-encoder-picture-type.patch
    ./patches/0016-iris-venc-frame-rate.patch
    ./patches/0017-nx809j-sensors-bus-lock.patch
    ./patches/0018-msm-dp-failed-enable-teardown.patch
    ./patches/0019-msm-dp-sink-request-clocks-off.patch
    ./patches/0020-msm-dp-lttpr-reinit-fallback.patch
    ./patches/0021-nx809j-cdsp.patch
    ./patches/0022-crm-late-pcie-switch.patch
    ./patches/0023-pcie-cesta-d0-settle.patch
    ./patches/0024-pcie-cesta-pc0e-release.patch
    ./patches/0025-pcie-cesta-unstick-d0.patch
    ./patches/0026-synaptics-fod-release.patch
    ./patches/0027-goodix-fp-s2idle.patch
    ./patches/0028-qcomtee-cma-ta-block.patch
    ./patches/0029-qcomtee-expedite-rcu.patch
    ./patches/0030-watchdog-feed-while-frozen.patch
  ]
  ++ extraPatches;

  # scripts/build.sh runs `make ARCH=arm64 LLVM=1`: clang, ld.lld and the
  # llvm binutils for the target, clang for the host tools. nixpkgs' kernel
  # builder passes CC, LD, AR, ... from the stdenv (GNU); the same
  # variables given later on the make command line override them.
  llvmMakeFlags = [
    "LLVM=1"
    "CC=${buildLlvm.clang-unwrapped}/bin/clang"
    "LD=${buildLlvm.bintools-unwrapped}/bin/ld.lld"
    "AR=${buildLlvm.bintools-unwrapped}/bin/llvm-ar"
    "NM=${buildLlvm.bintools-unwrapped}/bin/llvm-nm"
    "STRIP=${buildLlvm.bintools-unwrapped}/bin/llvm-strip"
    "OBJCOPY=${buildLlvm.bintools-unwrapped}/bin/llvm-objcopy"
    "OBJDUMP=${buildLlvm.bintools-unwrapped}/bin/llvm-objdump"
    "READELF=${buildLlvm.bintools-unwrapped}/bin/llvm-readelf"
    "HOSTCC=${buildLlvm.clang}/bin/clang"
    "HOSTCXX=${buildLlvm.clang}/bin/clang++"
    "HOSTAR=${buildLlvm.bintools-unwrapped}/bin/llvm-ar"
    "HOSTLD=${buildLlvm.bintools}/bin/ld.lld"
  ];
  makeFlags = [ "ARCH=arm64" ] ++ llvmMakeFlags;

  # defconfig + fragment, resolved by the kernel's own Kconfig. The build
  # fails if a fragment line does not survive olddefconfig: build.sh prints
  # "warn: wanted ..." for those; here they stop the build.
  kernelConfig = cross.stdenv.mkDerivation {
    pname = "linux-nx809j-config";
    inherit version;
    src = sources.linux;
    nativeBuildInputs =
      with cross.buildPackages;
      [
        bison
        flex
        perl
        bc
        python3
      ]
      # LLVM=1 links the host tools with -fuse-ld=lld. The wrapped ld.lld, so
      # host tools get the rpath of the libraries they link (libcrypto).
      ++ [ buildLlvm.bintools ];
    __structuredAttrs = true;
    inherit makeFlags;
    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      patchShebangs scripts
      make "''${makeFlags[@]}" defconfig
      scripts/kconfig/merge_config.sh -m -O . .config ${fragment} ${lib.concatStringsSep " " fragments}
      make "''${makeFlags[@]}" olddefconfig

      # The check of scripts/build.sh `config`: k=n means "is not set".
      fail=0
      while IFS='=' read -r k v; do
        case "$k" in CONFIG_*) ;; *) continue ;; esac
        got=$(grep -E "^$k=|^# $k is not set" .config || echo "$k (absent)")
        if [ "$got" != "$k=$v" ] && ! { [ "$v" = n ] && [ "$got" = "# $k is not set" ]; }; then
          echo "config: wanted $k=$v, got: $got"
          fail=1
        fi
      done < <(cat ${fragment} ${lib.concatStringsSep " " fragments})
      [ "$fail" = 0 ]
      grep -qx 'CONFIG_LOCALVERSION="-nx809j"' .config
      runHook postBuild
    '';
    installPhase = ''
      cp .config $out
    '';
  };

  kernel =
    (cross.linuxManualConfig {
      inherit version modDirVersion;
      src = sources.linux;
      kernelPatches = map (patch: {
        inherit patch;
        name = builtins.baseNameOf patch;
      }) patches;
      configfile = kernelConfig;
      extraMakeFlags = llvmMakeFlags;
      # Parse the resolved .config so NixOS sees MODULES etc.
      allowImportFromDerivation = true;
      # nixos/modules/system/boot/loader: an EFI-stub Image boots straight
      # from systemd-boot.
      features.efiBootStub = true;
      extraMeta = {
        description = "Linux ${version} (Reixo0/linux nx809j) for the Nubia RedMagic 11 Pro";
        platforms = [ "aarch64-linux" ];
        license = lib.licenses.gpl2Only;
      };
    }).overrideAttrs
      (old: {
        pname = "linux-nx809j";
        nativeBuildInputs = old.nativeBuildInputs ++ [
          cross.buildPackages.dtc
          buildLlvm.bintools
        ];
        postInstall = old.postInstall + ''
          ln -s ${kernelConfig} "$out/config"

          # What the boot chain needs: an arm64 EFI-stub Image, the board DTB
          # that decompiles and names the board, modules installed.
          img="$out/Image"
          [ "$(head -c 2 "$img")" = MZ ] || { echo "Image: no PE MZ header"; exit 1; }
          [ "$(dd if="$img" bs=1 skip=56 count=4 status=none)" = "$(printf 'ARM\x64')" ] \
            || { echo "Image: no arm64 magic"; exit 1; }
          dtb="$out/dtbs/${dtbName}.dtb"
          dtc -I dtb -O dts -o /dev/null "$dtb" || { echo "dtb: does not decompile"; exit 1; }
          # patches/0003: compatible = "nubia,nx809j", "qcom,kaanapali"
          compat="$(fdtget "$dtb" / compatible)"
          [ "$compat" = "nubia,nx809j qcom,kaanapali" ] || { echo "dtb: compatible is '$compat'"; exit 1; }
          source ${./check-thermal-dtb.sh}
          # patches/0021: the CDSP boots
          [ "$(fdtget "$dtb" /soc@0/remoteproc@26300000 status)" = okay ] \
            || { echo "dtb: CDSP not enabled"; exit 1; }
          [ -d "$modules/lib/modules/${modDirVersion}/kernel" ] || { echo "no modules installed"; exit 1; }
          # built with clang (LLVM=1), not the cross gcc
          grep -q '^CONFIG_CC_IS_CLANG=y' ${kernelConfig} || { echo "config: not a clang build"; exit 1; }
        '';
        passthru = (old.passthru or { }) // {
          inherit dtbName;
        };
      });
in
{
  inherit kernel kernelConfig dtbName;
}
