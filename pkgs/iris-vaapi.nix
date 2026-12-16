# iris-vaapi (upstream name vpu-vaapi): a VA-API decode driver that hands
# VA-API clients' pictures to the stateful Iris V4L2 decoder (qcom_iris).
# H.264, HEVC Main/Main10, VP9 profiles 0 and 2. Built as the port does
# (fedora/rpm/iris-vaapi.spec), with its three patches, read from the
# port: 0001-0002 from the OnePlus Pad 4 packaging for the HFI gen2
# firmware, 0003 for Firefox's RDD sandbox.
{
  lib,
  stdenv,
  src,
  patches,
  pkg-config,
  libva,
  vulkan-headers,
  vulkan-loader,
}:
stdenv.mkDerivation {
  pname = "iris-vaapi";
  version = "0.2.0-unstable-2026-10-23";
  inherit src;

  inherit patches;

  nativeBuildInputs = [ pkg-config ];
  buildInputs = [
    libva
    vulkan-headers
    vulkan-loader
  ];

  buildFlags = [ "build/vpu_drv_video.so" ];
  # Upstream's hardware-independent unit tests, as the port's %check.
  doCheck = true;
  checkTarget = "check";

  installPhase = ''
    runHook preInstall
    install -Dm755 build/vpu_drv_video.so $out/lib/dri/vpu_drv_video.so
    runHook postInstall
  '';

  meta = {
    description = "VA-API decode driver for the Qualcomm Iris V4L2 video decoder";
    homepage = "https://github.com/CFM880/iris-vaapi";
    license = lib.licenses.gpl2Plus;
    platforms = [ "aarch64-linux" ];
  };
}
