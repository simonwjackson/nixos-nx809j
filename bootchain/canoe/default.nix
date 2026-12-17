# The Canoe boot manager for the NX809J, with its boot root on the `esp`
# partition (docs/boot-chain.md).
#
#   bds          BDS-esp.efi (./bds.nix)
#   efisp        efisp.img: BDS-esp.efi zero-padded to the efisp partition
#                (3 MiB, gpt.txt LUN 4), with its sha256, for the install
#                stage (the parent's edl-write-guarded.sh allowlist)
#   canoeImage   Canoe's canoe-image tool (tools/canoe-image)
#   abl          boot_a.efi (+ .gm2p, .tzmap): the phone's own official
#                11.0.18MR1_GB ABL, prepared by Canoe's patcher, with the
#                port's orange-screen skip
#   ablRecovery  boot.efi (+ the same sidecars): a copy of boot_a.efi that
#                loads recovery_a as its boot image (./abl-boot-from-recovery.py),
#                for the ABL boot (via = "abl", docs/boot-chain.md)
#   bootRoot     the Canoe files for the root of esp: canoe.cfg, boot_a.efi
#                and sidecars, and boot.efi with its sidecars for via = "abl".
#                The dispatcher (EFI/BOOT/BOOTAA64.EFI) and nx809j/mu/MU.fd
#                come from ../esp.
{
  lib,
  pkgs,
  sources,
  inputs,
  # How Linux starts: "mu" (Canoe -> dispatcher -> Mu-Silicium) or "abl"
  # (Canoe -> ABL copy -> recovery_a Mu-Silicium), docs/boot-chain.md.
  via ? "mu",
  # The Canoe mode of the linux-abl entry (0, 1 or 2), bootChain.ablMode.
  ablMode ? 2,
  # canoe.cfg `default`: "linux", "linux-abl" (via = "abl") or "android-a".
  defaultEntry ? "linux",
  # The linux-abl entry's title in Canoe's menu.
  ablTitle ? "Linux (ABL)",
}:
assert builtins.elem via [
  "mu"
  "abl"
];
assert builtins.elem defaultEntry [
  "linux"
  "linux-abl"
  "android-a"
];
assert defaultEntry == "linux-abl" -> via == "abl";
let
  bds = pkgs.callPackage ./bds.nix { inherit sources; };

  # efisp is 3.00 MiB (gpt.txt LUN 4: 768 sectors of 4096 bytes); the
  # parent's edl-write-guarded.sh pads to the same 3145728 bytes.
  efispBytes = 3145728;
  efisp = pkgs.runCommand "nx809j-efisp" { } ''
    mkdir -p $out
    size=$(stat -c %s ${bds}/BDS-esp.efi)
    [ "$size" -le ${toString efispBytes} ] || { echo "BDS-esp.efi ($size bytes) does not fit efisp"; exit 1; }
    cp ${bds}/BDS-esp.efi $out/BDS-esp.efi
    cp ${bds}/BDS-esp.efi $out/efisp.img
    chmod u+w $out/efisp.img
    truncate -s ${toString efispBytes} $out/efisp.img
    cmp -n "$size" $out/efisp.img $out/BDS-esp.efi
    (cd $out && sha256sum BDS-esp.efi efisp.img > SHA256SUMS)
    cat $out/SHA256SUMS
  '';

  canoeImage = pkgs.rustPlatform.buildRustPackage {
    pname = "canoe-image";
    version = "7.0.11";
    src = sources.canoe;
    sourceRoot = "source/tools/canoe-image";
    cargoLock.lockFile = "${sources.canoe}/tools/canoe-image/Cargo.lock";
    # Its tests read ablrepo fixtures outside sourceRoot; the BDS build runs
    # Canoe's own harness.
    doCheck = false;
  };

  # uefi/README.md "Dual boot with Canoe", steps 2-3, without step 1's
  # gbl-chainload profile (this phone never had one): `canoe-image build`
  # with the phone's vbmeta_a, then skip-orange.py.
  abl =
    pkgs.runCommand "nx809j-canoe-abl"
      {
        nativeBuildInputs = [
          canoeImage
          pkgs.python3
        ];
        # Built from the phone's proprietary ABL: never substituted or cached.
        preferLocalBuild = true;
        allowSubstitutes = false;
      }
      ''
        mkdir -p $out
        canoe-image build --abl ${inputs.abl} --vbmeta ${inputs.vbmeta_a} \
          --staged staged --patch-log patch.json > receipt.txt
        cat receipt.txt patch.json
        # skip-orange.py checks the bytes it replaces and refuses an ABL it
        # was not made for (the NX809J ABL built 2026-03-20).
        if python3 ${sources.port}/uefi/canoe/skip-orange.py staged/boot.efi boot_a.efi > orange.txt 2>&1; then
          echo applied > $out/orange-screen-skip
        else
          cp staged/boot.efi boot_a.efi
          echo "not applied: $(cat orange.txt)" > $out/orange-screen-skip
        fi
        cat orange.txt $out/orange-screen-skip
        cp boot_a.efi $out/boot_a.efi
        cp staged/boot.efi.gm2p $out/boot_a.efi.gm2p
        cp staged/boot.efi.tzmap $out/boot_a.efi.tzmap
        cp patch.json $out/patch-report.json
        (cd $out && sha256sum boot_a.efi boot_a.efi.gm2p boot_a.efi.tzmap > SHA256SUMS)
      '';

  # The ABL boot's loader: the same prepared ABL, loading recovery_a (Mu
  # without TzDxe) where Android's boot_a would be. The port's script checks
  # every reference it repoints and refuses an ABL it does not know.
  ablRecovery =
    pkgs.runCommand "nx809j-canoe-abl-recovery"
      {
        nativeBuildInputs = [ pkgs.python3 ];
        preferLocalBuild = true;
        allowSubstitutes = false;
      }
      ''
        mkdir -p $out
        python3 ${./abl-boot-from-recovery.py} ${abl}/boot_a.efi $out/boot.efi | tee $out/patch.txt
        cp ${abl}/boot_a.efi.gm2p $out/boot.efi.gm2p
        cp ${abl}/boot_a.efi.tzmap $out/boot.efi.tzmap
        (cd $out && sha256sum boot.efi boot.efi.gm2p boot.efi.tzmap > SHA256SUMS)
      '';

  # canoe.cfg, format of Canoe 7.0.11 (wiki/docs/canoe-cfg.md). The default is
  # `defaultEntry`; Android (the managed ABL on boot_a) is an entry, plain
  # Mode 0: honest unlocked, no DeviceInfo or KeyMint projection.
  # Silent start: Volume Up within 1.2 s opens the menu (the port's policy,
  # uefi/canoe/install-boot-root.sh `--menu-mode silent --key-window-ms 1200`).
  # With via = "abl", "linux-abl" comes first and "linux" (Mu from the ESP)
  # stays as the fallback; nx809j-canoe-once arms "linux-abl" for each reboot.
  # (Each part is its own string: an interpolation inside one indented
  # string would change how far Nix strips its lines.)
  ablEntry = lib.optionalString (via == "abl") ''
    entry linux-abl
      title ${ablTitle}
      image boot.efi
      mode ${toString ablMode}

  '';
  canoeCfg = pkgs.writeText "canoe.cfg" (
    ''
      version 1
      generation 1
      menu-mode silent
      key-window 1200
      menu-timeout 3
      show-booting yes
      fastbootd-mode2 no
      default ${defaultEntry}
      mode 0
      devinfo-repair never

    ''
    + ablEntry
    + ''
      entry linux
        title Linux${lib.optionalString (via == "abl") " (Mu)"}
        image EFI/BOOT/BOOTAA64.EFI

      entry android-a
        title Android
        image boot_a.efi
        mode 0
    ''
  );

  bootRoot = pkgs.runCommand "nx809j-canoe-boot-root" { } ''
    mkdir -p $out
    cp ${canoeCfg} $out/canoe.cfg
    # Canoe reads keys at the start of a line and entry fields indented.
    grep -qx 'default ${defaultEntry}' $out/canoe.cfg
    grep -qx 'entry linux' $out/canoe.cfg
    grep -qx 'entry android-a' $out/canoe.cfg
    cp ${abl}/boot_a.efi ${abl}/boot_a.efi.gm2p ${abl}/boot_a.efi.tzmap $out/
    ${lib.optionalString (
      via == "abl"
    ) "cp ${ablRecovery}/boot.efi ${ablRecovery}/boot.efi.gm2p ${ablRecovery}/boot.efi.tzmap $out/"}
  '';
in
{
  inherit
    bds
    efisp
    canoeImage
    abl
    ablRecovery
    canoeCfg
    bootRoot
    efispBytes
    ;
}
