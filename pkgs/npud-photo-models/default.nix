# Private use only. Never upload the weights, QNN outputs or phone closure.
{
  lib,
  stdenvNoCC,
  stdenv,
  python3,
  unzip,
  fetchurl,
}:
let
  rev = "6b7c523703ae26e39be4b03774966f8571c7f523";
  source =
    file: sha256:
    (fetchurl {
      url = "https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/${rev}/${file}";
      inherit sha256;
    }).overrideAttrs
      (_: {
        allowSubstitutes = false;
        preferLocalBuild = false;
      });
  vision = source "onnx/vision_model.onnx" "fd6e1402a588279d1723c7534d4bcba5bc0b14b47dfab0e46f8c47b8270d7d40";
  text = source "onnx/text_model.onnx" "3f6571f5bad13a97c469c1622e1cfc4d9aef78b79fdbfcff804ca357bfada8cc";
  vocab = source "vocab.json" "5047b556ce86ccaf6aa22b3ffccfc52d391ea4accdab9c2f2407da5b742d4363";
  merges = source "merges.txt" "9fd691f7c8039210e0fced15865466c65820d09b63988b0174bfe25de299051a";
  wheel = import ../qnn/compiler.nix { inherit fetchurl; };
in
stdenvNoCC.mkDerivation {
  pname = "npud-photo-models";
  version = "clip-vit-base-patch32-qnn2.53-v81";
  dontUnpack = true;
  preferLocalBuild = false;
  allowSubstitutes = false;
  nativeBuildInputs = [
    unzip
    (python3.withPackages (ps: [
      ps.onnx
      ps.onnxruntime
    ]))
  ];
  buildPhase = ''
    runHook preBuild
    unzip -q ${wheel} 'onnxruntime_qnn/*.so' 'onnxruntime_qnn.libs/*' -d wheel
    export LD_LIBRARY_PATH=$PWD/wheel/onnxruntime_qnn:${stdenv.cc.cc.lib}/lib
    export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1
    python3 ${./build.py} vision ${vision}
    python3 ${./build.py} text ${text}
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm444 -t $out/share/npud/models clip-vit-base-patch32-{vision,text}.bin
    install -Dm444 ${vocab} $out/share/denial-photo-search/vocab.json
    install -Dm444 ${merges} $out/share/denial-photo-search/merges.txt
    doc=$out/share/doc/npud-photo-models
    mkdir -p $doc
    unzip -p ${wheel} onnxruntime_qnn/Qualcomm_LICENSE.pdf > $doc/Qualcomm_LICENSE.pdf
    echo 'Xenova/clip-vit-base-patch32 ${rev}, QNN EP 2.9.0, SM8850 HTP v81 FP16' > $doc/SOURCES
    runHook postInstall
  '';
  meta = {
    description = "CLIP ViT-B/32 photo and text encoders for npud on SM8850";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
  };
}
