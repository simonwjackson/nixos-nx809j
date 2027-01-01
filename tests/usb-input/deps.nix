# The boot writer itself, built for x86, without a phone or a system. Only its
# own four small derivations may build; everything else is cached.
let
  nodes = (builtins.fromJSON (builtins.readFile ../../flake.lock)).nodes;
  locked = name: (builtins.fetchTree nodes.${name}.locked).outPath;
  pkgs = import (locked "nixpkgs") { system = "x86_64-linux"; };
  hidProfiles = pkgs.callPackage ../../pkgs/phonewave/usb-hid-profiles.nix {
    usbHid = (import ../usb-hid/deps.nix).package;
  };
  writer = hid: pkgs.callPackage ../../pkgs/usb-gadget.nix { inherit hid hidProfiles; };
in
{
  inherit (import ../usb-hid/deps.nix) harness;
  packages = [
    (writer [ ])
    # Out of order and twice: the writer sorts them.
    (writer [
      "gamepad"
      "keyboard"
      "trackpad"
      "keyboard"
    ])
    hidProfiles
  ];
}
