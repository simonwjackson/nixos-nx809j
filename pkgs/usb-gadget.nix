# The gadget writer, ../device/usb-gadget.sh. With input functions,
# ../device/usb-gadget-hid.sh goes in front of its bind; without them the
# script is that file, unchanged.
{
  lib,
  writeShellApplication,
  coreutils,
  kmod,
  util-linux,
  # ./phonewave/usb-hid-profiles.nix; used only with input functions.
  hidProfiles,
  hid ? [ ],
}:
let
  # Bits of the product ID. Every set has its own, because Windows caches
  # descriptors per VID:PID. The order is also the interface order.
  bits = {
    keyboard = 1;
    trackpad = 2;
    gamepad = 4;
  };
  capabilities = lib.filter (c: lib.elem c hid) [
    "keyboard"
    "trackpad"
    "gamepad"
  ];
  product = "0x011${toString (lib.foldl' (sum: c: sum + bits.${c}) 0 capabilities)}";

  base = builtins.readFile ../device/usb-gadget.sh;
  bind = ''
    echo "$UDC" > UDC
  '';
  parts = lib.splitString bind base;
  withHid =
    assert lib.assertMsg (lib.length parts == 2) "usb-gadget.sh: expected exactly one bind";
    lib.concatStrings [
      (lib.head parts)
      ''
        hid_capabilities=(${lib.concatStringsSep " " capabilities})
        hid_profiles=${hidProfiles}
        hid_product=${product}
      ''
      (builtins.readFile ../device/usb-gadget-hid.sh)
      bind
      (lib.last parts)
    ];
in
writeShellApplication {
  name = "nx809j-usb-gadget";
  runtimeInputs = [
    coreutils
    kmod
    util-linux
  ];
  text = if capabilities == [ ] then base else withHid;
}
