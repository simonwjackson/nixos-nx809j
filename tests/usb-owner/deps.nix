# Only cached x86 tools and the existing isolated ramdisk runner.
let
  nodes = (builtins.fromJSON (builtins.readFile ../../flake.lock)).nodes;
  pkgs = import (builtins.fetchTree nodes.nixpkgs.locked) { system = "x86_64-linux"; };
in
{
  inherit (import ../usb-hid/deps.nix) harness;
  tools = map pkgs.lib.getBin (
    with pkgs;
    [
      bash
      coreutils
      kmod
      util-linux
    ]
  );
}
