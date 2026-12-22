"""Offline FP16 prepare. npud needs one complete graph per encoder."""
import sys
from pathlib import Path

import onnx
import onnxruntime as ort

kind, source = sys.argv[1:]
name = f"clip-vit-base-patch32-{kind}"
model = onnx.load(source)
graph = model.graph
input_node, = graph.input
output_node, = graph.output
shape = {"vision": [1, 3, 224, 224], "text": [1, 77]}[kind]
for node, dims in [(input_node, shape), (output_node, [1, 512])]:
    for dim, size in zip(node.type.tensor_type.shape.dim, dims, strict=True):
        dim.dim_value = size
onnx.save(model, "static.onnx")
del graph, model, input_node, output_node, node

qnn = Path("wheel/onnxruntime_qnn").resolve()
provider = "QNNExecutionProvider"
ort.register_execution_provider_library(provider, str(qnn / "libonnxruntime_providers_qnn.so"))
options = ort.SessionOptions()
options.intra_op_num_threads = 2
options.add_session_config_entry("session.disable_cpu_ep_fallback", "1")
options.add_session_config_entry("ep.context_enable", "1")
options.add_session_config_entry("ep.context_embed_mode", "0")
context = Path(kind + "_ctx.onnx").resolve()
options.add_session_config_entry("ep.context_file_path", str(context))
options.add_provider_for_devices(
    [d for d in ort.get_ep_devices() if d.ep_name == provider],
    {"backend_path": str(qnn / "libQnnHtp.so"), "soc_model": "SM8850",
     "htp_arch": "81", "enable_htp_fp16_precision": "1"},
)
ort.InferenceSession("static.onnx", options)
node, = onnx.load(context).graph.node
if node.op_type != "EPContext":
    raise RuntimeError(f"{kind}: expected a single QNN context")
binary, = Path.cwd().glob(f"{kind}_ctx*.bin")
if not binary.stat().st_size:
    raise RuntimeError(f"{kind}: empty QNN context")
binary.rename(name + ".bin")
