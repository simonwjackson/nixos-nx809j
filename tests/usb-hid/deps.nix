# Select the existing x86 dummy harness without evaluating a phone or system.
let
  nodes = (builtins.fromJSON (builtins.readFile ../../flake.lock)).nodes;
  locked = name: (builtins.fetchTree nodes.${name}.locked).outPath;
  pkgs = import (locked "nixpkgs") { system = "x86_64-linux"; };
in
{
  package = pkgs.callPackage ../../pkgs/phonewave/usb-hid.nix {
    phonewaveUsb = locked "nx809j-phonewave-usb";
  };
  harness = "${locked "nx809j-phonewave-inventory"}/services/usb/usb-controls/tests";
}
