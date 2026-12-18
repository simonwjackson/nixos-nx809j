# A minimal NixOS for the RedMagic 11 Pro: the device module and a user.
# Copy it into your own flake and change what is yours.
#
# The module's defaults boot linux-perpetua through the phone's own ABL:
# Canoe's linux-abl entry (mode 2) loads the kernel from recovery_a, and
# each switch writes recovery_a (docs/install.md, docs/perpetua.md).
{ pkgs, ... }:
{
  nixpkgs.hostPlatform = "aarch64-linux";

  hardware.nx809j = {
    enable = true;
    # sha256 of your nx809j-firmware.tar.gz (docs/firmware.md). This value
    # is a placeholder: the system evaluates, but does not build, until it
    # is your phone's.
    firmware.tarballHash = "0000000000000000000000000000000000000000000000000000000000000000";
    # Your country, for full Wi-Fi power and every 5/6 GHz channel.
    # wifi.country = "US";
    # A USB network and serial console for the first boots.
    usbGadget.enable = true;
    # The phone's own boot files (docs/install.md). The system needs abl and
    # vbmeta_a (the ABL copy each switch installs); the images need all four.
    # bootChain.phoneFiles.abl = { name = "abl.img"; sha256 = "..."; };
    # bootChain.phoneFiles.vbmeta_a = { name = "vbmeta_a.img"; sha256 = "..."; };
    # bootChain.phoneFiles.uefi_a = { name = "uefi_a.img"; sha256 = "..."; };
    # bootChain.phoneFiles.gpt_txt = { name = "gpt.txt"; sha256 = "..."; };
    # The phone's stock ACDB, for audio in calls (docs/perpetua.md, "Calls"):
    # audio.acdbHash = "...";
    # The legacy path: Reixo0's nx809j-mainline kernel through Mu-Silicium
    # (docs/boot-chain.md). bootChain.via follows it ("mu").
    # kernel.source = "nx809j-mainline";
  };

  networking.hostName = "nx809j";

  users.users.nixos = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "video"
      "networkmanager"
    ];
    initialPassword = "nixos";
  };

  services.openssh.enable = true;
  # A phone should not build its own kernel; let a PC do it
  # (nix.distributedBuilds, or build there and copy the closure).

  environment.systemPackages = [ pkgs.vim ];

  system.stateVersion = "26.11";
}
