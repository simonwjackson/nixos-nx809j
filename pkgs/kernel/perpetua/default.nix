# linux-perpetua for the Nubia RedMagic 11 Pro (docs/perpetua.md): Denial's
# phone kernel, branch perpetua/v7.3, configured as its `devices/config
# nx809j` does and built with LLVM=1.
#
# The device tree is built into the Image (CONFIG_BUILTIN_DTB_NAME) and
# replaces ABL's at boot (FDT handoff). ./0001 changes the tree's /chosen so
# the kernel mounts the root partition itself and starts the NixOS system the
# boot image's command line names; NixOS then runs without an initrd.
#
# Patches here:
#   0001  /chosen for NixOS: no keep-initrd, root=PARTLABEL=linux, and
#         keep-bootargs for init=/nix/store/... (this flake only)
#   0002  drm/edid: 60 Hz for the YMK EM160TP-A (../patches/0013)
#   0003  rm692h5: with retain off (0001's bootargs), the bootloader's lit
#         panel is restarted too. A retained or adopted panel reported
#         display-on but stayed dark on asama (2026-12-17 test boot), as on
#         the mainline port (panel_raydium_rm692h5.retain=0 there too).
#
# Outputs as ../default.nix: kernel (out: Image, dtbs/, config, System.map;
# modules: lib/modules/<version>), kernelConfig, dtbName.
{
  cross,
  sources,
  extraPatches ? [ ],
  extraFragments ? [ ],
}:
let
  inherit (cross) lib;
  buildLlvm = cross.pkgsBuildBuild.llvmPackages;
  src = sources.perpetua;

  makefile = builtins.readFile "${src}/Makefile";
  field =
    name:
    let
      m = builtins.match ".*\n${name} =[ ]*([^\n]*)\n.*" makefile;
    in
    if m == null then throw "perpetua kernel: no ${name} in the Makefile" else lib.head m;
  version = "${field "VERSION"}.${field "PATCHLEVEL"}.${field "SUBLEVEL"}${field "EXTRAVERSION"}";
  localversion = "-perpetua-nx809j";
  modDirVersion = "${version}${localversion}";
  dtbName = "qcom/kaanapali-nubia-nx809j";

  # devices/config's fragments, in its order, then this flake's.
  fragments = [
    "arch/arm64/configs/mobile.config"
    "arch/arm64/configs/qcom.config"
    "arch/arm64/configs/kaanapali.config"
    "devices/nx809j/kernel.config"
  ];
  ownFragments = [
    ./nixos.config
    ../extra.config
  ]
  ++ extraFragments;

  patches = [
    ./0001-nx809j-nixos-chosen.patch
    ./0002-edid-em160tp-a-60hz.patch
    ./0003-rm692h5-no-retain-restarts-splash.patch
  ]
  ++ extraPatches;

  llvmMakeFlags = import ../llvm-flags.nix buildLlvm;
  makeFlags = [ "ARCH=arm64" ] ++ llvmMakeFlags;

  # devices/config: defconfig merged with the fragments; then this flake's.
  # Like devices/config, the build fails when Kconfig drops a value that a
  # fragment asks for.
  kernelConfig = cross.stdenv.mkDerivation {
    pname = "linux-perpetua-nx809j-config";
    inherit version src;
    nativeBuildInputs =
      with cross.buildPackages;
      [
        bison
        flex
        perl
        bc
        python3
        # DEBUG_INFO_BTF (mobile.config, for sched_ext) needs pahole.
        pahole
      ]
      ++ [ buildLlvm.bintools ];
    __structuredAttrs = true;
    inherit makeFlags;
    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      patchShebangs scripts
      scripts/kconfig/merge_config.sh -m -O . arch/arm64/configs/defconfig \
        ${lib.concatStringsSep " " fragments} ${lib.concatStringsSep " " ownFragments}
      make "''${makeFlags[@]}" olddefconfig

      fail=0
      while IFS='=' read -r k v; do
        case "$k" in CONFIG_*) ;; *) continue ;; esac
        got=$(grep -E "^$k=|^# $k is not set" .config || echo "$k (absent)")
        # As devices/config: an option Kconfig does not offer counts as n.
        if [ "$got" != "$k=$v" ] && ! { [ "$v" = n ] && { [ "$got" = "# $k is not set" ] || [ "$got" = "$k (absent)" ]; }; }; then
          echo "config: wanted $k=$v, got: $got"
          fail=1
        fi
      done < <(cat ${lib.concatStringsSep " " fragments} ${lib.concatStringsSep " " ownFragments} \
        | sed -n 's/^# \(CONFIG_[A-Za-z0-9_]*\) is not set$/\1=n/p; /^CONFIG_/p' \
        | awk -F= '{ last[$1] = $0 } END { for (k in last) print last[k] }')
      [ "$fail" = 0 ]
      grep -qx 'CONFIG_LOCALVERSION="${localversion}"' .config
      runHook postBuild
    '';
    installPhase = ''
      cp .config $out
    '';
  };

  kernel =
    (cross.linuxManualConfig {
      inherit version modDirVersion src;
      kernelPatches = map (patch: {
        inherit patch;
        name = builtins.baseNameOf patch;
      }) patches;
      configfile = kernelConfig;
      extraMakeFlags = llvmMakeFlags;
      allowImportFromDerivation = true;
      extraMeta = {
        description = "linux-perpetua ${version} for the Nubia RedMagic 11 Pro";
        platforms = [ "aarch64-linux" ];
        license = lib.licenses.gpl2Only;
      };
    }).overrideAttrs
      (old: {
        pname = "linux-perpetua-nx809j";
        nativeBuildInputs = old.nativeBuildInputs ++ [
          cross.buildPackages.dtc
          cross.buildPackages.jq
          buildLlvm.bintools
        ];
        postInstall = old.postInstall + ''
          ln -s ${kernelConfig} "$out/config"
          img="$out/Image"
          [ "$(dd if="$img" bs=1 skip=56 count=4 status=none)" = "$(printf 'ARM\x64')" ] \
            || { echo "Image: no arm64 magic"; exit 1; }
          dtb="$out/dtbs/${dtbName}.dtb"
          [ "$(fdtget "$dtb" / compatible)" = "nubia,nx809j qcom,kaanapali" ] \
            || { echo "dtb: wrong compatible"; exit 1; }
          # ./0001: the handoff boots no initramfs and keeps init=.
          ! fdtget "$dtb" /chosen/fdt-handoff keep-initrd 2>/dev/null \
            || { echo "dtb: keep-initrd is still set"; exit 1; }
          fdtget "$dtb" /chosen/fdt-handoff keep-bootargs | grep -q 'init=/nix/store/' \
            || { echo "dtb: no keep-bootargs init="; exit 1; }
          fdtget "$dtb" /chosen bootargs | grep -q 'panel_raydium_rm692h5.retain=0' \
            || { echo "dtb: the panel's retained wake is not off"; exit 1; }
          fdtget "$dtb" /chosen bootargs | grep -q 'root=PARTLABEL=linux' \
            || { echo "dtb: no root= in bootargs"; exit 1; }
          # The heat policy, as ./heat-policy.json describes it.
          policy=${./heat-policy.json}
          source ${./check-thermal-dtb.sh}
          grep -qx 'CONFIG_QCOM_SPMI_ADC5_GEN3=[ym]' ${kernelConfig} \
            || { echo "config: no PMIC5 ADC for the board thermistors"; exit 1; }
          grep -qx 'CONFIG_GENERIC_ADC_THERMAL=[ym]' ${kernelConfig} \
            || { echo "config: no generic-adc-thermal for the board thermistors"; exit 1; }
          # What mounting the root needs is built in, not a module.
          for k in ARM64_FDT_HANDOFF SCSI_UFSHCD SCSI_UFS_QCOM BLK_DEV_SD EXT4_FS EFI_PARTITION DEVTMPFS; do
            grep -qx "CONFIG_$k=y" ${kernelConfig} || { echo "config: $k is not built in"; exit 1; }
          done
          grep -q "CONFIG_BUILTIN_DTB_NAME=\"${dtbName}\"" ${kernelConfig} \
            || { echo "config: no built-in nx809j tree"; exit 1; }
          [ -d "$modules/lib/modules/${modDirVersion}/kernel" ] || { echo "no modules installed"; exit 1; }
          grep -q '^CONFIG_CC_IS_CLANG=y' ${kernelConfig} || { echo "config: not a clang build"; exit 1; }
        '';
        passthru = (old.passthru or { }) // {
          inherit dtbName;
          flavour = "perpetua";
          # The case zone's trips in the built tree's order, for
          # nx809j-fan-mode (modules/fan-mode.nix).
          heatPolicy = ./heat-policy.json;
        };
      });
in
{
  inherit kernel kernelConfig dtbName;
}
