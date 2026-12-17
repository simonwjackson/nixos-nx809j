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
and RIFE v4.22-lite frame generation over the abstract socket
`@denial-npud`, for denial-gaming's `denial-ffx` layer. The unit is
upstream's (root, groups `fastrpc` and `video`, `/var/cache/npud`,
`/var/lib/npud`). `npud-test WEIGHTS.bin - - 960 540 20` pings it, makes
an FSR 4 session and times runs; FSR 4's 128 KB weights come from a game's
own DLL, and any 131072-byte file works as a test.

Frame generation is off: npud needs `/var/lib/npud/fg_rife422_qnn.bin`,
which `denial-gaming/upscaler/tools/export_rife422.py` makes from the
MIT-licensed Practical-RIFE v4.22-lite checkpoint. The tool calibrates
with `calib.png`, a frame of the game AION 2 that is in no public
repository, and the checkpoint is on Google Drive, not at a stable URL.
A Nix build cannot reproduce the file. Put a file made by the tool at
that path to turn frame generation on.

## Status

`nx809j-npu-status`, as any user, checks the CDSP, the nodes and whether
this user can open them, cdsprpcd, the QNN runtime and
`ADSP_LIBRARY_PATH`, `/usr/lib/qnn`, and pings npud. It exits 1 when a
check fails.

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
