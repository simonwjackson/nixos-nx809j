# The QNN (NPU) userland: the runtime, the headers, npud, the system tree
# and its Python. `pkgs` must allow these unfree packages
# (../../modules/qnn.nix gives it a package set that does, for them only).
{
  pkgs,
  fastrpc,
  phonewave,
}:
rec {
  # Names the module allows as unfree.
  unfreeNames = [
    "qnn-runtime"
    "qnn-headers"
    "npud"
  ];

  runtime = pkgs.callPackage ./runtime.nix { inherit fastrpc; };
  headers = pkgs.callPackage ./headers.nix { };
  npud = pkgs.callPackage ../phonewave/npud.nix {
    inherit fastrpc;
    qnnHeaders = headers;
    src = phonewave;
  };

  # The system's QNN directory: the runtime's libraries, libcdsprpc beside
  # them, and the skeletons in dsp/ and in lib/dsp, the second directory of
  # libcdsprpc's default DSP search path (for programs started without
  # ADSP_LIBRARY_PATH).
  tree = pkgs.runCommand "nx809j-qnn" { } ''
    mkdir -p $out/lib/qnn $out/lib/dsp $out/share/doc
    for f in ${runtime}/lib/qnn/*.so ${fastrpc}/lib/libcdsprpc.so*; do
      ln -s "$f" $out/lib/qnn/
    done
    ln -s ${runtime}/lib/qnn/dsp $out/lib/qnn/dsp
    for f in ${runtime}/lib/qnn/dsp/*.so; do ln -s "$f" $out/lib/dsp/; done
    ln -s ${runtime}/share/doc/qnn-runtime $out/share/doc/qnn-runtime
  '';

  # The same libraries flat in lib/, for programs.nix-ld.libraries.
  flat = pkgs.runCommand "nx809j-qnn-flat" { } ''
    mkdir -p $out/lib
    for f in ${tree}/lib/qnn/*.so*; do ln -s "$(readlink "$f")" $out/lib/; done
  '';

  # Python with ONNX Runtime and the QNN execution provider (the wheel's
  # onnxruntime_qnn module).
  python = pkgs.python3.withPackages (ps: [
    ps.onnxruntime
    ps.numpy
    (ps.toPythonModule runtime)
  ]);

  # A small convolution network (five 3x3 convolutions, 224x224), made at
  # build time, for the demo.
  demoModel = pkgs.runCommand "nx809j-npu-demo-model.onnx" {
    nativeBuildInputs = [
      (pkgs.python3.withPackages (ps: [
        ps.onnx
        ps.numpy
      ]))
    ];
  } "python3 ${./make-demo-model.py} $out";

  # nx809j-npu-onnx-demo: the model on the HTP through ONNX Runtime's QNN
  # EP, then on the CPU; prints the provider, QNN's HTP profile and both
  # times.
  demo = pkgs.writeShellApplication {
    name = "nx809j-npu-onnx-demo";
    text = ''
      exec ${python}/bin/python3 ${./npu-onnx-demo.py} --model ${demoModel} "$@"
    '';
  };
}
