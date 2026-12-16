# Hardware video decode for VA-API clients (Firefox, Chromium, mpv,
# FFmpeg): the port's Iris VA-API driver. It needs
# qcom_iris.decode_order_output=1 (./tuning.nix) and the system DMA-BUF heap
# for the video group (./sleep.nix, 70-nx809j-dma-heap.rules).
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
    hardware.graphics.extraPackages = [ cfg.packages.irisVaapi ];
    # libva cannot pick a driver for the msm render node by itself.
    environment.sessionVariables.LIBVA_DRIVER_NAME = "vpu";
    environment.systemPackages = [ pkgs.libva-utils ];
  };
}
