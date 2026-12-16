# A minimal NixOS for the RedMagic 11 Pro: the device module and a user.
# Copy it into your own flake and change what is yours.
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
    # The files the boot-chain images need (docs/install.md):
    # bootChain.phoneFiles.uefi_a = { name = "uefi_a.img"; sha256 = "..."; };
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
