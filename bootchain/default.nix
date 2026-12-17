# The NX809J boot chain: Canoe (efisp), Mu-Silicium, the ESP dispatcher, the
# flashable images and the LUN 0 partition-table tool. docs/boot-chain.md
# explains the chain; docs/install.md uses it.
#
# All of it builds on an x86_64-linux machine (`pkgs`): the Mu-Silicium
# build uses BaseTools' x86-64 binaries. Nothing here writes to a phone.
#
# `phoneFiles` are the phone's own files, by hash (requireFile). Only the
# parts that need them fail without them:
#   uefi_a    Mu-Silicium (the phone's Qualcomm UEFI drivers)
#   abl       Canoe's Android entry (boot_a.efi), from the official ABL
#   vbmeta_a  canoe-image (it requires one; Mode 0 does not read the sidecar)
#   gpt_txt   the GPT tool's check
# `system` is the NixOS system the images hold (null: no images).
{
  nixpkgs,
  pkgs,
  sources,
  kernel,
  dtbName,
  phoneFiles,
  system ? null,
  via ? "mu",
  ablMode ? 2,
  defaultEntry ? "linux",
  ablTitle ? "Linux (ABL)",
}:
let
  canoe = import ./canoe {
    inherit
      pkgs
      sources
      via
      ablMode
      defaultEntry
      ablTitle
      ;
    inherit (pkgs) lib;
    inputs = phoneFiles;
  };

  esp = import ./esp {
    inherit pkgs sources;
    inputs = phoneFiles;
    dtb = "${kernel}/dtbs/${dtbName}.dtb";
    canoeRoot = canoe.bootRoot;
  };

  images = import ./images.nix {
    inherit
      nixpkgs
      pkgs
      esp
      canoe
      kernel
      dtbName
      ;
    consoleConfiguration = system;
  };

  gpt = import ./gpt {
    inherit pkgs;
    gptTxt = phoneFiles.gpt_txt;
  };
in
{
  inherit
    canoe
    esp
    images
    gpt
    ;
  efisp = canoe.efisp;
  canoeBds = canoe.bds;
  canoeAbl = canoe.abl;
  muSilicium = esp.mu;
  muRecovery = esp.muRecovery;
  ablRecovery = canoe.ablRecovery;
  espDispatch = esp.dispatch;
  espImage = images.esp;
  rootfsImage = images.rootfs;
  gptTool = gpt.tool;
  gptCheck = gpt.check;
}
