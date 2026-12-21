# The NPU

The NPU is the CDSP, a Hexagon v81 DSP with its tensor unit (HTP). Three
options make it a native part of the system:

| Option | Default | What |
| --- | --- | --- |
| `npu.enable` | on | the CDSP's FastRPC (Qualcomm fastrpc 1.0.10, cdsprpcd), `nx809j-npu-status` |
| `npu.users` | `[ ]` | users who may use the NPU (group `fastrpc`) |
| `npu.qnn.enable` | off | Qualcomm's QNN runtime system-wide; accepts Qualcomm's licence |
| `npu.qnn.python` | on | Python 3 with ONNX Runtime and its QNN EP, `nx809j-npu-onnx-demo` |
| `npu.npud.enable` | `npu.qnn.enable` | Phonewave's npud, the NPU daemon for games |
| `npu.npud.frameGeneration.enable` | off | npud's RIFE frame generation: builds its weights with PyTorch |
| `npu.npud.ocrModels.enable` | off | PP-OCRv6 small as context binaries for npud (OCR on the NPU), float models for the CPU; unfree |
| `npu.npud.ocrModels.cpuFallback` | on | ONNX Runtime's `libonnxruntime.so` in the system profile, for OCR on the CPU |

```nix
hardware.nx809j.npu = {
  qnn.enable = true;
  users = [ "alice" ];
};
```

A user added to `npu.users` gets the group at the next login.

## The QNN runtime

Qualcomm ships the QNN runtime (QAIRT 2.53) on PyPI, inside
`onnxruntime-qnn` 2.9.0 ([pkgs/qnn/runtime.nix](../pkgs/qnn/runtime.nix)):
`libQnnHtp`, `libQnnHtpPrepare`, `libQnnSystem`, the HTP stubs and the
Hexagon skeletons for v68 to v85, `libQnnGpu`, `libGenie`, and ONNX
Runtime's QNN execution provider. The full QAIRT SDK needs a Qualcomm
login; this wheel does not.

| Path | What |
| --- | --- |
| `/run/current-system/sw/lib/qnn` | the ARM libraries and `libcdsprpc.so` |
| `/run/current-system/sw/lib/qnn/dsp`, `/run/current-system/sw/lib/dsp` | the Hexagon skeletons |
| `/usr/lib/qnn` | a link to the first (systemd-tmpfiles), the path upstream software such as npud expects |

`ADSP_LIBRARY_PATH` (separator `;`) names the skeleton directories in
every login session (`environment.sessionVariables`, which the user
manager also reads) and every system service (systemd's
`DefaultEnvironment`). ONNX Runtime's QNN EP sets the variable to an empty
value when it is unset, so the default search path alone is not enough.
A program that opens `libQnnHtp.so` by bare name needs the path or
`/usr/lib/qnn` on its library path; with `programs.nix-ld` on, the module
adds the libraries to nix-ld.

### Licence

The QNN libraries are under Qualcomm's licence (`Qualcomm_LICENSE.pdf`, in
the package's `share/doc/qnn-runtime`); the ONNX Runtime parts are MIT.
The QNN headers that npud builds with come from Qualcomm's public
repository [qualcomm/geniex-qairt-plugin](https://github.com/qualcomm/geniex-qairt-plugin/tree/main/qnn-api),
which carries them verbatim from the QAIRT SDK under the SDK's licence.
All three packages (`qnn-runtime`, `qnn-headers`, `npud`) are unfree.
`npu.qnn.enable` accepts the licence: the module builds them from a
package set that allows exactly those three. Do not put them, or a system
that holds them, in a binary cache.

### ONNX Runtime on the NPU

```python
import onnxruntime as ort, onnxruntime_qnn

ort.register_execution_provider_library("QNNExecutionProvider", onnxruntime_qnn.get_library_path())
npu = [d for d in ort.get_ep_devices()
       if d.ep_name == "QNNExecutionProvider" and d.device.type == ort.OrtHardwareDeviceType.NPU]
so = ort.SessionOptions()
so.add_provider_for_devices(npu, {"backend_type": "htp"})
session = ort.InferenceSession("model.onnx", so)
```

The QNN EP is a plugin library (ONNX Runtime 1.24 or newer), so a
program registers it before it names it. `nx809j-npu-onnx-demo` runs a
small convolution network this way, with CPU fallback off, then on the
CPU, and reads QNN's profile to show that the HTP ran it.

## npud

Phonewave's npud ([pkgs/phonewave/npud.nix](../pkgs/phonewave/npud.nix),
[modules/npud.nix](../modules/npud.nix)) serves FSR 4.1.1 INT8 upscaling
and RIFE v4.22-lite frame generation, for denial-gaming's `denial-ffx`
layer and Gamescope, and prebuilt context binaries for other clients
(protocol 3, OCR models below). The unit is upstream's (root, groups `fastrpc` and
`video`, `/var/cache/npud`, `/var/lib/npud`, `/run/npud`). npud takes its
folders and files as options (`--cache`, `--qnn`, `--fg-weights`,
`--socket`, `--socket-group`, `--models`); it reads no `NPUD_*` variables since
Phonewave 2a2450f8. Only the clients, `npud-test` and `npud-ctx-test`, read `NPUD_SOCKET`.
`npud-test WEIGHTS.bin - - 960 540 20` pings it, makes an FSR 4 session
and times runs; FSR 4's 128 KB weights come from a game's own DLL, and any
131072-byte file works as a test.

npud serves the same protocol on two sockets:

| Socket | Who may connect | For |
| --- | --- | --- |
| `@denial-npud` (abstract) | any local user | clients outside a sandbox |
| `/run/npud/socket`, `0660 root:fastrpc` | root and `npu.users` | clients in a sandbox that blocks abstract sockets |

Korri's nested sandbox scopes abstract sockets with Landlock, so a game
there gets `EPERM` on `@denial-npud`; Gamescope tries `/run/npud/socket`
first. A proxy between the sockets does not work: npud passes its
dma-bufs with `SCM_RIGHTS`. The path socket comes from the integration
fork [recompithecus/phonewave](https://github.com/recompithecus/phonewave)
(branch `local/npud-socket-path`, upstream issue
[denialwm/phonewave#63](https://github.com/denialwm/phonewave/issues/63)).
npud sets the group and mode after bind; `RuntimeDirectory=npud` makes
`/run/npud` (`0755`; the socket's mode decides who connects). If the bind
fails, npud logs it and serves `@denial-npud` only.
`NPUD_SOCKET=/run/npud/socket npud-test ...` tests the path.

### Frame generation

```nix
hardware.nx809j.npu = {
  qnn.enable = true;
  npud.frameGeneration.enable = true;
};
```

npud's frame generation needs `fg_rife422_qnn.bin` (4,892,468 bytes, a
`DFG422Q1` bundle). The option builds it
([pkgs/npud-fg-weights](../pkgs/npud-fg-weights/default.nix)) on
`hardware.nx809j.buildSystem` and starts npud with `--fg-weights` and
the store path; npud reads that path before
`/var/lib/npud/fg_rife422_qnn.bin`. `nix build .#npud-fg-weights` builds
it alone. The default is off: the build needs PyTorch on the build
machine (a 2.1 GiB closure, from cache.nixos.org).

The file is free, and a binary cache may hold it: no QNN code or header
takes part. Its inputs:

| Input | Source | Licence |
| --- | --- | --- |
| `export_rife422.py` | [denialwm/denial-gaming](https://github.com/denialwm/denial-gaming/blob/0e53d3e92265606780ae21e83dfde11f93b99c5d/upscaler/tools/export_rife422.py), flake input | MIT |
| Practical-RIFE v4.22-lite checkpoint | [HolyWu/vs-rife release `model`](https://github.com/HolyWu/vs-rife/releases/download/model/flownet_v4.22.lite.pkl), sha256 `8f6fb9105ba9e946762ee7190acbca3ca1cf14193eb81ca0955d492fb8558692` | MIT |
| calibration frame | Sintel frame 7000, [media.xiph.org](https://media.xiph.org/sintel/sintel-4k-png/00007000.png), sha256 `ba92215bcb2f6276dd9ffb19ce7cf28d65396c921c56ab835e24d13aef3d54d6` | CC BY 3.0 |

- **Licence of the weights.** Practical-RIFE's README, "Trained Model"
  ([hzwer/Practical-RIFE](https://github.com/hzwer/Practical-RIFE/blob/bbfd2ea90910789a860ea3e2b32a240cd577b75e/README.md)):
  "The content of these links is under the same MIT license as this
  project." The project's LICENSE is MIT, "Copyright (c) 2021 hzwer". The
  package installs it in `share/doc/npud-fg-weights`.
- **The mirror is the author's file.** The README's 4.22.lite link is a
  Google Drive archive (file `1Smy6gY7BkS_RzCjPCbMEy-TsX8Ma5B0R`, a zip
  of `train_log/`, sha256
  `5e123e7a9951940e607353906167a903443be4303ac091d6c6a35a43e35cf840`).
  Its `train_log/flownet.pkl` and vs-rife's `flownet_v4.22.lite.pkl` are
  byte-identical (both sha256 `8f6fb910…8692`, 21,429,303 bytes; checked
  2026-12-17). The build fetches the mirror, which has a stable URL.
- **Calibration.** Upstream calibrates the activation ranges with a frame
  of the game AION 2 that is in no public repository. This build uses
  Sintel frame 7000 ("Copyright (c) Blender Foundation |
  durian.blender.org", Creative Commons Attribution 3.0, per
  media.xiph.org's README), scaled to 2818x1200 and cropped to 1920x1200.
  The weights do not depend on the frame; only the 96 activation ranges
  do. The tool's check on the frame: 45.63 dB PSNR for the INT8 graph at
  832x576 (47.10 dB in FP32).
- **Reproducible.** The build runs PyTorch on one thread, without oneDNN
  or NNPACK, with ATen's generic CPU kernels and one fixed OpenBLAS
  kernel. Two builds give the same file on each system: x86_64 twice on
  one machine, aarch64 on two machines. The two systems differ in 153 of
  the 192 range floats (at most 8e-6 relative); the weights are
  identical.

| Build system | sha256 of `fg_rife422_qnn.bin` |
| --- | --- |
| x86_64-linux | `40e496af65bb6f2e55a5f18610e19c5b847cc1a4b4705adbd8c0bbf3feed9081` |
| aarch64-linux | `4c4e51a49ee26daeff0eb8baefedb8d33626a7899d92b43c4c92f27a7047818e` |

Without the option, a file made by the tool at
`/var/lib/npud/fg_rife422_qnn.bin` also turns frame generation on.

### OCR models

```nix
hardware.nx809j.npu = {
  qnn.enable = true;
  npud.ocrModels.enable = true;
};
```

npud's protocol 3 runs prebuilt QNN context binaries for other clients
(`CTX_LOAD`, `CTX_RUN`, `CTX_UNLOAD`; Phonewave branch
`local/npud-context-binary`, `services/dsp/npud/npud-proto.h`). It loads
them only from the directories that `--models` names. The option builds
PP-OCRv6 small for the phone's HTP and starts npud with
`--models .../share/npud/models`:

| Model name | Input | Outputs | Quantisation |
| --- | --- | --- | --- |
| `ppocrv6s-det-1216x2688-a8w8` | `x` float [1,3,2688,1216] | `fetch_name_0` float [1,1,2688,1216] | a8w8, HTP optimisation mode 3 |
| `ppocrv6s-rec-320-a16w8` | `x` float [8,3,48,320] | `idx` int64 [8,40], `conf` float [8,40] | a16w8 |
| `ppocrv6s-rec-800-a16w8` | `x` float [4,3,48,800] | `idx`, `conf` [4,100] | a16w8 |
| `ppocrv6s-rec-1600-a16w8` | `x` float [2,3,48,1600] | `idx`, `conf` [2,200] | a16w8 |

Two packages ([pkgs/npud-ocr-models](../pkgs/npud-ocr-models)):

- `ppocrv6s-onnx` (free, [onnx.nix](../pkgs/npud-ocr-models/onnx.nix)):
  PaddlePaddle's ONNX exports from Hugging Face by revision and hash,
  made fixed-shape (`build.py static`). In the system profile as
  `/run/current-system/sw/share/ocr/ppocrv6s`: `det-1216x2688.onnx`,
  `rec-{320,800,1600}.onnx` (the same names and shapes as the context
  binaries), `det.yml` and `rec.yml` (the dictionary). With
  `cpuFallback`, `/run/current-system/sw/lib/libonnxruntime.so` (ONNX
  Runtime 1.27.1) runs them on the CPU.
- `npud-ocr-models` (unfree, [default.nix](../pkgs/npud-ocr-models/default.nix)):
  static QDQ quantisation, then ONNX Runtime's QNN EP 2.9.0 (QNN 2.53,
  the x86_64 wheel) compiles each model offline for `soc_model` SM8850,
  `htp_arch` 81 (`build.py qnn`). It builds on an x86_64 builder whatever
  `buildSystem` is, in about 2 minutes. The output is made by
  Qualcomm's compiler: never put it in a binary cache.

Calibration uses public images only: Denial's ten screenshots
(`denialwm/denial` `assets/screenshots` at `15b033b`) and twelve
synthetic phone screens ([synth.py](../pkgs/npud-ocr-models/synth.py),
DejaVu fonts). On asama (2026-12-21), against the float model on the
CPU, the word agreement of 7 test images was 0.821, against 0.823 for the
phase 1 set calibrated on personal screenshots. The build is not
bit-reproducible: two builds of the same inputs gave different context
binaries.

`npud-ctx-test ppocrv6s-rec-320-a16w8 20` loads a model, prints its
tensors and times 20 runs (`NPUD_SOCKET` names a filesystem socket).

## Status

`nx809j-npu-status`, as any user, checks the CDSP, the nodes and whether
this user can open them, cdsprpcd, the QNN runtime and
`ADSP_LIBRARY_PATH`, `/usr/lib/qnn`, and pings npud on `@denial-npud`
and on `/run/npud/socket` (a user outside group `fastrpc` fails the
second with `Permission denied`). For frame
generation it finds the weights npud would load (`--fg-weights`, then
`/var/lib/npud`, then `/usr/share/npud`) and checks their header. It
exits 1 when a check fails.

`fastrpc-healthcheck` (upstream's) now looks for the firmware in
`/run/current-system/firmware`, so it calls the CDSP Online. Its PD
columns still say No: it compares build IDs of the firmware and the stock
shells, and the stock shells carry none. Unsigned processes work
(`fastrpc_test -U 1`, the QNN HTP).

## What the mainline driver lacks

linux-perpetua's fastrpc adds a DSP-side DMA-handle map
(`FASTRPC_DMA_HANDLE_REVERSE_RPC_CAP`); without it, `fastrpc_test`'s
hap_example fails its HAP_mem part (`0x4e`). The QNN HTP does not need
it: ONNX Runtime's QNN EP and npud (which registers dma-bufs with
`remote_register_buf`) both run on the mainline driver.
