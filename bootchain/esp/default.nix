# What goes on the NX809J's `esp` partition, apart from the system itself:
#
#   mu          Mu-Silicium for the NX809J: Mu-nx809j.img and MU.fd
#               (./mu-silicium.nix, with the phone's uefi_a and our DTB)
#   muRecovery  the same without TzDxe, for recovery_a (the ABL boot)
#   dispatch    BOOTAA64.EFI, the ESP dispatcher (./dispatch.nix)
#   stage       nx809j-esp-stage: writes the ESP tree for a NixOS system
{
  pkgs,
  sources,
  inputs,
  dtb,
  canoeRoot,
}:
let
  muSource = pkgs.callPackage ./mu-silicium-source.nix { };
  mu = pkgs.callPackage ./mu-silicium.nix {
    inherit sources muSource dtb;
    uefiImg = inputs.uefi_a;
  };
  # The ABL boot (via = "abl"): Mu-Silicium without TzDxe, footed for
  # recovery_a, where the ABL copy boot.efi loads it (docs/boot-chain.md).
  muRecovery = pkgs.callPackage ./mu-silicium.nix {
    inherit sources muSource dtb;
    uefiImg = inputs.uefi_a;
    skipDxe = [ "TzDxe" ];
    partition = "recovery";
  };
  dispatch = pkgs.callPackage ./dispatch.nix { inherit sources; };

  # systemdBoot: systemd-bootaa64.efi of the system the ESP boots.
  stage =
    systemdBoot: dtbName: host:
    pkgs.writeShellApplication {
      name = "nx809j-esp-stage";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.gnused
      ];
      text = ''
        export NX809J_DISPATCH=${dispatch}/BOOTAA64.EFI
        export NX809J_MU_FD=${mu}/MU.fd
        export NX809J_CANOE_ROOT=${canoeRoot}
        export NX809J_SYSTEMD_BOOT=${systemdBoot}
        export NX809J_DTB=${dtbName}.dtb
        export NX809J_HOST=${host}
        ${builtins.readFile ./nx809j-esp-stage.sh}
      '';
    };
in
{
  inherit
    muSource
    mu
    muRecovery
    dispatch
    stage
    ;
}
