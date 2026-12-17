# npud's frame-generation weights: fg_rife422_qnn.bin, the DFG422Q1 bundle
# that npud's fg-graph.c reads at each INIT_FG (docs/npu.md). Data, not
# code: it runs on no processor, so it builds on any system with PyTorch
# (the module builds it on `hardware.nx809j.buildSystem`).
#
# denial-gaming's upscaler/tools/export_rife422.py (MIT) makes it:
#   - the Practical-RIFE v4.22-lite checkpoint (MIT), folded and quantized
#     to per-channel INT8 weights;
#   - static activation ranges, calibrated on pans of one reference frame.
# Upstream calibrates with a frame of the game AION 2 that is in no public
# repository. This build uses frame 7000 of Sintel (CC BY 3.0, Blender
# Foundation), scaled to 2818x1200 and cropped to 1920x1200 at the centre
# (./calibration-frame.py). The tool reads 1644x1168 of it.
#
# The checkpoint comes from HolyWu/vs-rife's `model` release, byte for byte
# the train_log/flownet.pkl of the author's Google Drive archive (checked
# 2026-12-17, docs/npu.md). No QNN code or header takes part: the output
# is free.
#
# Reproducible: ./export.py runs PyTorch on one thread, without oneDNN or
# NNPACK, with ATen's generic CPU kernels and one fixed OpenBLAS kernel,
# which take CPU features out of the float sums. Two builds on one system
# give the same file; x86_64 and aarch64 differ in the last bits of some
# activation ranges (docs/npu.md has both hashes).
{
  lib,
  stdenvNoCC,
  fetchurl,
  python3,
  denialGaming,
  practicalRife,
}:
let
  checkpoint = fetchurl {
    name = "flownet_v4.22.lite.pkl";
    url = "https://github.com/HolyWu/vs-rife/releases/download/model/flownet_v4.22.lite.pkl";
    hash = "sha256-j2+5EFup6UZ2LucZCsvKPKHPFBk+uByglV1JL7hVhpI=";
  };
  frame = fetchurl {
    name = "sintel-4k-00007000.png";
    url = "https://media.xiph.org/sintel/sintel-4k-png/00007000.png";
    hash = "sha256-upIhW8svYnbdn/sZznzyjWU5bJIcVquDXiTROu89VNY=";
  };
  python = python3.withPackages (ps: [
    ps.torch
    ps.numpy
    ps.pillow
  ]);
  # One OpenBLAS kernel per architecture, the most portable one.
  blasCore =
    {
      x86_64 = "Prescott";
      aarch64 = "ARMV8";
    }
    .${stdenvNoCC.buildPlatform.parsed.cpu.name}
      or (throw "npud-fg-weights: no fixed OpenBLAS kernel for ${stdenvNoCC.buildPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "npud-fg-weights";
  version = "4.22-lite-unstable-2026-12-09";

  dontUnpack = true;
  nativeBuildInputs = [ python ];

  env = {
    OMP_NUM_THREADS = "1";
    MKL_NUM_THREADS = "1";
    OPENBLAS_NUM_THREADS = "1";
    OPENBLAS_CORETYPE = blasCore;
    ATEN_CPU_CAPABILITY = "default";
  };

  # The tool keeps the frame in HWC memory, so PyTorch picks channels-last
  # kernels; channels-last pixel_shuffle asks cpuinfo about the CPU, which
  # fails in the aarch64 build sandbox (no /sys). Contiguous NCHW works on
  # both systems.
  postPatch = ''
    cp ${denialGaming}/upscaler/tools/export_rife422.py .
    substituteInPlace export_rife422.py --replace-fail \
      '.permute(2, 0, 1).unsqueeze(0).to(device)' \
      '.permute(2, 0, 1).unsqueeze(0).contiguous().to(device)'
  '';

  buildPhase = ''
    runHook preBuild
    python3 ${./calibration-frame.py} ${frame} calib.png
    python3 ${./export.py} export_rife422.py \
      --ckpt ${checkpoint} --ref-img calib.png --out ./fg_rife422_qnn.bin
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 fg_rife422_qnn.bin $out/share/npud/fg_rife422_qnn.bin
    doc=$out/share/doc/npud-fg-weights
    install -Dm644 ${practicalRife}/LICENSE $doc/LICENSE.Practical-RIFE
    install -Dm644 ${denialGaming}/LICENSE $doc/LICENSE.denial-gaming
    cat > $doc/SOURCES <<EOF
    checkpoint  Practical-RIFE v4.22-lite (MIT, Copyright (c) 2021 hzwer)
                ${checkpoint.url}
                sha256 ${checkpoint.outputHash}
    tool        denialwm/denial-gaming upscaler/tools/export_rife422.py (MIT)
    calibration Sintel frame 00007000, 4K PNG
                ${frame.url}
                Copyright (c) Blender Foundation | durian.blender.org
                Creative Commons Attribution 3.0
                https://creativecommons.org/licenses/by/3.0/
    EOF
    runHook postInstall
  '';

  meta = {
    description = "Practical-RIFE v4.22-lite INT8 weights for npud's NPU frame generation (DFG422Q1)";
    homepage = "https://github.com/hzwer/Practical-RIFE";
    # The weights and the tool are MIT; the activation ranges come from a
    # CC BY 3.0 frame (attribution in share/doc). No Qualcomm code.
    license = [
      lib.licenses.mit
      lib.licenses.cc-by-30
    ];
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
}
