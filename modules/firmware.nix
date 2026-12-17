# Firmware in the closure: the phone's own (imported from the phone by hash,
# docs/firmware.md) and the redistributable parts (GPU microcode, the audio
# topology, Realtek USB Ethernet). The kernel and tqftpserv read them from
# /run/current-system/firmware, the firmware_class.path NixOS sets.
#
# The phone's firmware is proprietary: a closure of this system must never
# go to a binary cache.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.nx809j;
in
{
  config = lib.mkIf cfg.enable {
    hardware.firmware = [
      cfg.firmware.package
      cfg.packages.usbEthernetFirmware
    ]
    ++ (
      if cfg.kernel.source == "perpetua" then
        # Perpetua's names for the same files, the GPU microcode; the
        # topology is Phonewave's (./perpetua-audio.nix).
        [
          cfg.packages.gpuMicrocode
          (pkgs.callPackage ../pkgs/firmware/perpetua.nix { deviceFirmware = cfg.firmware.package; })
        ]
      else
        [ cfg.packages.publicFirmware ]
    );
    # Signed remoteproc images stay byte for byte as the port installs them.
    hardware.firmwareCompression = "none";
    # linux-firmware's qcom and ath12k files would clash with the phone's.
    hardware.enableRedistributableFirmware = lib.mkForce false;
  };
}
