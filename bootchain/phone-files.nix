# The phone's own files that the boot chain needs. They are proprietary or
# specific to one phone, so they never go into git or a binary cache: each
# enters the store by hash (requireFile). `spec` maps each file to
# { name, sha256 } or null (hardware.nx809j.bootChain.phoneFiles).
#
# Stage them once on the build machine with nx809j-stage-phone-files
# (./stage-phone-files.sh), which checks each hash and adds the file.
{ pkgs, spec }:
let
  what = {
    uefi_a = "the phone's uefi_a partition (EDL or root dump)";
    abl = "the official ABL image of the phone's firmware (abl_a)";
    vbmeta_a = "the phone's vbmeta_a partition";
    gpt_txt = "edl-ng's printgpt listing of the phone's LUNs";
  };
  missing =
    key:
    pkgs.runCommand "nx809j-phone-file-${key}-missing" { } ''
      echo "nx809j: ${what.${key}} is not configured." >&2
      echo "Set hardware.nx809j.bootChain.phoneFiles.${key} = { name = ...; sha256 = ...; };" >&2
      echo "and stage the file with nx809j-stage-phone-files (docs/install.md)." >&2
      exit 1
    '';
  file =
    key: s:
    if s == null then
      missing key
    else
      pkgs.requireFile {
        inherit (s) name sha256;
        message = ''
          ${s.name} is ${what.${key}}. It is never downloaded or committed.
          Stage it on the build machine:
            nix run github:simonwjackson/nixos-nx809j#stage-phone-files -- <name> <sha256> <path>
        '';
      };
in
builtins.mapAttrs file (
  {
    uefi_a = null;
    abl = null;
    vbmeta_a = null;
    gpt_txt = null;
  }
  // spec
)
