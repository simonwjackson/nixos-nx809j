# PP-OCRv6 small (text detection and recognition) as QNN HTP context
# binaries for npud's CTX_LOAD (protocol 3), for the phone's Hexagon v81
# (SM8850). docs/npu.md, "OCR models".
#
# The phase 1 study's "best" set, rebuilt from public files:
#   - the fixed-shape float models of ./onnx.nix (PaddlePaddle's PP-OCRv6
#     small, Apache-2.0); static QDQ quantisation (detector a8w8,
#     recognisers a16w8);
#   - calibration on public images only: Denial's own screenshots (by
#     commit) and synthetic phone screens rendered here (./synth.py);
#   - ONNX Runtime's QNN EP compiles each model offline (HTP prepare on
#     x86_64, soc_model SM8850, htp_arch 81; graph optimisation mode 3 for
#     the detector only) into a raw context binary.
#
# QNN's offline prepare runs on x86_64-linux only. The output holds QNN
# context binaries, made by Qualcomm's libraries: unfree. Never put it in a
# binary cache.
#
# Layout:
#   share/npud/models/<name>.bin   the context binaries (npud --models DIR)
#   share/npud/models/<name>.json  each graph's input and output names, shapes
# det.yml, rec.yml and the float models are in ./onnx.nix's package.
{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
  python3,
  dejavu_fonts,
  stdenv,
  onnxModels,
}:
let
  # ONNX Runtime's QNN EP and QNN 2.53 for x86_64 (offline HTP prepare),
  # the same release as the phone's runtime (../qnn/runtime.nix).
  qnnWheel = fetchurl {
    name = "onnxruntime_qnn-2.9.0-cp313-cp313-manylinux_2_35_x86_64.whl";
    url = "https://files.pythonhosted.org/packages/56/31/344ed49d2f6713503cdd12f1c9a0e0edb33fd2e5b55d4b4c9677b6b5ee02/onnxruntime_qnn-2.9.0-cp313-cp313-manylinux_2_35_x86_64.whl";
    sha256 = "f1868d6e44d5040c52f275c9f25f5912e9c1d004f8bc2c6ce948a32a6a12c344";
  };

  # Denial's screenshots: on-screen UI text, public.
  denialRev = "15b033b19335647808d19df7a75ace4fd48e8fa0";
  shot =
    file: sha256:
    fetchurl {
      name = "denial-${file}";
      url = "https://raw.githubusercontent.com/denialwm/denial/${denialRev}/assets/screenshots/${file}";
      inherit sha256;
    };
  shots = [
    (shot "alpine-3.24.png" "77dd2d8ab53b208e817df4eec4babdd50e1afa86387e47fb42231bec37ebc1e3")
    (shot "desktop.png" "e95ba197f3a36194cf76b875de77532fbf9a3d61fd858fc182e1ed045d0c7e9d")
    (shot "desktop-purple.png" "55763ab36e6e1d66cb5aa583acc46f8c2fe280860df387907d99991a89fd944e")
    (shot "glass-dashboard.png" "4044847e9c4bc9f0c35af4764734b309ace6baa55e9ed0899fd6424f8768bc1d")
    (shot "glass-launcher.png" "89cd326ed9b1e08fa634ce5daca2472d21f58de32b404bac17667acb657750b3")
    (shot "mobile-home.webp" "649be0a2b7062a27f1a8edf606390274b5227a0f28f6eb7dc45e7f7e527617bc")
    (shot "mobile-lock.webp" "75c747189adf182b4a2ef45003e09bd49b4bcdb0df87e1cff345b34c820aa4a5")
    (shot "mobile-quick-settings.webp" "f0e15c7befb06daf015597a88b2fb98007d0474b468c2557d04e75de5590365c")
    (shot "mobile-recents.webp" "5d204dd20301b4fb42ebd5c90913b3e6a368494dc947957de440514660118b65")
    (shot "wuthering-waves.png" "1e05bbc3f6f2ffda2486ef7be11ebe9394edb29b3d336de3d1ba2d7e584d420c")
  ];

  python = python3.withPackages (ps: [
    ps.numpy
    ps.onnx
    ps.onnxruntime
    ps.opencv4
    ps.pillow
    ps.pyclipper
    ps.pyyaml
    ps.sympy
  ]);
in
stdenvNoCC.mkDerivation {
  pname = "npud-ocr-models";
  version = "ppocrv6-small-qnn2.53-v81";

  dontUnpack = true;
  nativeBuildInputs = [
    python
    unzip
  ];

  env = {
    OMP_NUM_THREADS = "1";
    # The wheel's libraries are manylinux builds: libstdc++ from here.
    LD_LIBRARY_PATH = "${stdenv.cc.cc.lib}/lib";
  };

  buildPhase = ''
    runHook preBuild
    # The libraries and the libc++ they load through their RPATH
    # (onnxruntime_qnn.libs).
    unzip -q ${qnnWheel} 'onnxruntime_qnn/*.so' 'onnxruntime_qnn.libs/*' -d wheel
    export LD_LIBRARY_PATH=$PWD/wheel/onnxruntime_qnn:$LD_LIBRARY_PATH
    mkdir calib
    ${lib.concatMapStrings (s: "cp ${s} calib/${lib.removePrefix "denial-" s.name}\n") shots}
    python3 ${./synth.py} ${dejavu_fonts}/share/fonts/truetype calib 12
    cp ${./ocr_pipeline.py} ocr_pipeline.py
    m=${onnxModels}/share/ocr/ppocrv6s
    cp ${./build.py} build.py
    python3 build.py qnn --static $m --det-yml $m/det.yml \
      --qnn $PWD/wheel/onnxruntime_qnn --soc SM8850 --arch 81 --out models calib/*
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/npud/models
    cp models/*.bin models/*.json $out/share/npud/models/
    doc=$out/share/doc/npud-ocr-models
    mkdir -p $doc
    unzip -q -p ${qnnWheel} onnxruntime_qnn/Qualcomm_LICENSE.pdf > $doc/Qualcomm_LICENSE.pdf
    cat > $doc/SOURCES <<EOF
    models      ${onnxModels.name} (PP-OCRv6 small, Apache-2.0, PaddlePaddle)
    compiler    ONNX Runtime QNN EP 2.9.0 with QNN 2.53 (Qualcomm licence, unfree)
                ${qnnWheel.url}
    calibration denialwm/denial assets/screenshots at ${denialRev},
                and 12 synthetic screens (DejaVu fonts)
    target      soc_model SM8850, htp_arch 81
    EOF
    runHook postInstall
  '';

  meta = {
    description = "PP-OCRv6 small as QNN HTP v81 context binaries for npud (OCR on the NPU)";
    homepage = "https://huggingface.co/PaddlePaddle/PP-OCRv6_small_det_onnx";
    # PP-OCRv6 is Apache-2.0; the context binaries come out of Qualcomm's
    # QNN compiler, under Qualcomm's licence.
    license = [
      lib.licenses.asl20
      lib.licenses.unfree
    ];
    platforms = [ "x86_64-linux" ];
  };
}
