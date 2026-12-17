# Data for the phone that the build machine makes (`pkgs` is its package
# set, hardware.nx809j.buildSystem): files no processor runs, so they need
# no cross-compiler.
{ pkgs, sources }:
{
  # npud's frame-generation weights (fg_rife422_qnn.bin), made with PyTorch.
  npudFgWeights = pkgs.callPackage ./npud-fg-weights {
    inherit (sources) denialGaming practicalRife;
  };

  # The Goodix fingerprint trusted app, from the phone's own files by hash.
  goodixFirmware =
    hash:
    pkgs.callPackage ./fingerprint/firmware.nix {
      inherit hash;
      inherit (sources) phonewave;
    };
}
