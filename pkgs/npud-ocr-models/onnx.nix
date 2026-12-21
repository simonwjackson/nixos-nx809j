# PP-OCRv6 small as fixed-shape float ONNX models, for OCR on the phone's
# CPU (the fallback when npud is busy or absent) and as the input of the
# NPU build (./default.nix). Free (Apache-2.0); no Qualcomm code takes part.
#
# Layout, share/ocr/ppocrv6s/:
#   det-1216x2688.onnx   detector, input x [1,3,2688,1216], output
#                        fetch_name_0 [1,1,2688,1216] (probability map)
#   rec-320.onnx         recognisers with argmax on the class axis:
#   rec-800.onnx         input x [8|4|2,3,48,W], outputs idx (int64) and
#   rec-1600.onnx        conf (float) [N, W/8]
#   det.yml, rec.yml     PaddleOCR's pre/post-processing parameters and the
#                        recogniser's character dictionary
# The same shapes and tensor names as npud's context binaries, so one
# client drives both.
{
  lib,
  stdenvNoCC,
  fetchurl,
  python3,
}:
let
  hf =
    repo: rev: file: sha256:
    fetchurl {
      name = "${repo}-${file}";
      url = "https://huggingface.co/PaddlePaddle/${repo}/resolve/${rev}/${file}";
      inherit sha256;
    };
  detRev = "28fe5895c24fd108c19eb3e8479f4ab385fbfc62";
  recRev = "b8f84f0b80c529de40b4fbb3544b84fa7233a513";
  detOnnx =
    hf "PP-OCRv6_small_det_onnx" detRev "inference.onnx"
      "d73e0058b7a8086bbd57f3d10b8bcd4ff95363f67e06e2762b5e814fe9c9410e";
  detYml =
    hf "PP-OCRv6_small_det_onnx" detRev "inference.yml"
      "193f435274bf9f0b5f71a929bbfbcf148282df7e633b34e7c373e8f44741b516";
  recOnnx =
    hf "PP-OCRv6_small_rec_onnx" recRev "inference.onnx"
      "5435fd747c9e0efe15a96d0b378d5bd157e9492ed8fd80edf08f30d02fa24634";
  recYml =
    hf "PP-OCRv6_small_rec_onnx" recRev "inference.yml"
      "ab078671bb49f06228eadccd34f1bb501e157f7a047095ffb943ba81512c77d1";
  python = python3.withPackages (ps: [
    ps.numpy
    ps.onnx
    ps.onnxruntime
    ps.opencv4
    ps.pyclipper
    ps.pyyaml
  ]);
in
stdenvNoCC.mkDerivation {
  pname = "ppocrv6s-onnx";
  version = "3.7.0";

  dontUnpack = true;
  nativeBuildInputs = [ python ];
  env.OMP_NUM_THREADS = "1";

  buildPhase = ''
    runHook preBuild
    cp ${./ocr_pipeline.py} ocr_pipeline.py
    cp ${./build.py} build.py
    python3 build.py static --det ${detOnnx} --rec ${recOnnx} --out models
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    d=$out/share/ocr/ppocrv6s
    mkdir -p $d $out/share/doc/ppocrv6s-onnx
    cp models/*.onnx $d/
    cp ${detYml} $d/det.yml
    cp ${recYml} $d/rec.yml
    cat > $out/share/doc/ppocrv6s-onnx/SOURCES <<EOF
    PP-OCRv6 small det and rec, ONNX (Apache-2.0, PaddlePaddle, PaddleOCR 3.7.0)
    https://huggingface.co/PaddlePaddle/PP-OCRv6_small_det_onnx (${detRev})
    https://huggingface.co/PaddlePaddle/PP-OCRv6_small_rec_onnx (${recRev})
    Fixed shapes and argmax by build.py static (nixos-nx809j pkgs/npud-ocr-models).
    EOF
    runHook postInstall
  '';

  passthru = { inherit detYml; };

  meta = {
    description = "PP-OCRv6 small text detection and recognition, fixed-shape float ONNX for the phone's CPU";
    homepage = "https://huggingface.co/PaddlePaddle/PP-OCRv6_small_det_onnx";
    license = lib.licenses.asl20;
    platforms = lib.platforms.all;
  };
}
