# Qualcomm's QNN runtime (QAIRT 2.53) for the HTP (the NPU), as Qualcomm
# ships it on PyPI in onnxruntime-qnn 2.9.0: libQnnHtp, libQnnSystem, the
# HTP stubs and the Hexagon skeletons (v68 to v85; the phone's CDSP is
# v81), libQnnGpu, libGenie and ONNX Runtime's QNN execution provider
# (a plugin library for ONNX Runtime >= 1.24).
#
# Layout:
#   lib/qnn/*.so          the ARM libraries (autoPatchelf: glibc, libstdc++,
#                         libcdsprpc from ./../fastrpc.nix)
#   lib/qnn/dsp/*Skel.so  the Hexagon skeletons, which the CDSP loads through
#                         FastRPC (the DSP search path, ADSP_LIBRARY_PATH)
#   lib/python3.x/site-packages/onnxruntime_qnn
#                         the wheel's Python module; its libraries are links
#                         to lib/qnn
#
# Licence: the QNN libraries are under Qualcomm's licence
# (share/doc/qnn-runtime/Qualcomm_LICENSE.pdf), so the package is unfree.
# The ONNX Runtime parts are MIT. Never put this package in a binary cache.
{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
  autoPatchelfHook,
  stdenv,
  fastrpc,
  python3,
}:
let
  version = "2.9.0";
  qnnVersion = "2.53.0";
  # One wheel per CPython; only its small Python loader differs. Take the
  # one for the system's Python, so the module imports there.
  wheels = {
    "3.12" = {
      tag = "cp312";
      url = "https://files.pythonhosted.org/packages/8d/48/7cc54d3a0b88f6f05536eb44ef2237a20799e88f3c61c6dc1640348b070b/onnxruntime_qnn-2.9.0-cp312-cp312-manylinux_2_34_aarch64.whl";
      sha256 = "cbdbae0f7379dc47c9960c073ca358c5aa528e068e291462db4ca2e769336875";
    };
    "3.13" = {
      tag = "cp313";
      url = "https://files.pythonhosted.org/packages/9c/b5/f3e54c8ea5eb2707ba8b6902f1e9930759fda7efed098b8e1529dcd0806d/onnxruntime_qnn-2.9.0-cp313-cp313-manylinux_2_34_aarch64.whl";
      sha256 = "7aec45311ef88a6336d01fe0995a63093920e5c3a2629567b7210ebb5687604c";
    };
    "3.14" = {
      tag = "cp314";
      url = "https://files.pythonhosted.org/packages/b4/0c/180923c34097fa71f73d4d5f2f3303f38006e638b20c761983d5fb2387e6/onnxruntime_qnn-2.9.0-cp314-cp314-manylinux_2_34_aarch64.whl";
      sha256 = "2211f5c2f175bd0ff4bb7e476bbc1d697831399b6d028cc4018e9ab8ee21fa32";
    };
  };
  wheel =
    wheels.${python3.pythonVersion}
      or (throw "qnn-runtime: no onnxruntime-qnn ${version} wheel for Python ${python3.pythonVersion}");
  sitePackages = python3.sitePackages;
in
stdenvNoCC.mkDerivation {
  pname = "qnn-runtime";
  inherit version;

  src = fetchurl {
    name = "onnxruntime_qnn-${version}-${wheel.tag}-${wheel.tag}-manylinux_2_34_aarch64.whl";
    inherit (wheel) url sha256;
  };

  nativeBuildInputs = [
    unzip
    autoPatchelfHook
  ];
  buildInputs = [
    stdenv.cc.cc.lib
    fastrpc
  ];

  unpackPhase = ''
    runHook preUnpack
    unzip -q $src
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall
    m=onnxruntime_qnn
    q=$out/lib/qnn
    py=$out/${sitePackages}/$m
    mkdir -p $q/dsp $py $out/share/doc/qnn-runtime

    mv $m/libQnnHtpV*Skel.so $q/dsp/
    # The loader for this wheel's own Python only (DLC model tools), in
    # some of the wheels.
    for f in $m/libDlModelToolsPy*.so; do
      if [ -e "$f" ]; then mv "$f" $py/; fi
    done
    mv $m/*.so $q/

    cp $m/*.py $py/
    for f in $q/*.so $q/dsp/*.so; do ln -s "$f" $py/; done
    cp -r onnxruntime_qnn-${version}.dist-info $out/${sitePackages}/

    cp $m/LICENSE $m/Qualcomm_LICENSE.pdf $m/ThirdPartyNotices.txt $m/Privacy.md \
      $out/share/doc/qnn-runtime/
    echo ${qnnVersion} > $out/share/doc/qnn-runtime/QNN_VERSION
    runHook postInstall
  '';

  # The libraries dlopen each other by bare name (the EP opens libQnnHtp,
  # which opens libQnnHtpV81Stub); the wheel's RPATH $ORIGIN said where.
  appendRunpaths = [ "${placeholder "out"}/lib/qnn" ];
  # The skeletons are Hexagon code for the DSP: keep them as they are.
  dontStrip = true;
  autoPatchelfIgnoreMissingDeps = [
    "libc++.so.1"
    "libc++abi.so.1"
  ];

  doInstallCheck = true;
  installCheckPhase = ''
    for f in libQnnHtp.so libQnnSystem.so libQnnHtpPrepare.so libQnnHtpV81Stub.so \
      libonnxruntime_providers_qnn.so dsp/libQnnHtpV81Skel.so; do
      test -e $out/lib/qnn/$f || { echo "missing lib/qnn/$f"; exit 1; }
    done
  '';

  passthru = {
    inherit qnnVersion;
    pythonModule = python3;
  };

  meta = {
    description = "Qualcomm QNN runtime (HTP, GPU, System, Genie) and ONNX Runtime's QNN execution provider";
    homepage = "https://pypi.org/project/onnxruntime-qnn/";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "aarch64-linux" ];
  };
}
