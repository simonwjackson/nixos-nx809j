"""Writes a small ONNX convolution network to argv[1]: five 3x3
convolutions with ReLU on a 1x3x224x224 input, fixed random weights."""
import sys

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper

rng = np.random.default_rng(0)
nodes, inits = [], []
prev, cin = "x", 3
for i, cout in enumerate([32, 64, 64, 64, 32]):
    w = (rng.standard_normal((cout, cin, 3, 3)) * 0.1).astype(np.float32)
    inits += [
        numpy_helper.from_array(w, f"w{i}"),
        numpy_helper.from_array(np.zeros(cout, np.float32), f"b{i}"),
    ]
    nodes.append(helper.make_node("Conv", [prev, f"w{i}", f"b{i}"], [f"c{i}"], pads=[1, 1, 1, 1]))
    nodes.append(helper.make_node("Relu", [f"c{i}"], [f"r{i}"]))
    prev, cin = f"r{i}", cout
graph = helper.make_graph(
    nodes,
    "nx809j-npu-demo",
    [helper.make_tensor_value_info("x", TensorProto.FLOAT, [1, 3, 224, 224])],
    [helper.make_tensor_value_info(prev, TensorProto.FLOAT, [1, cin, 224, 224])],
    inits,
)
model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)])
model.ir_version = 9
onnx.checker.check_model(model)
onnx.save(model, sys.argv[1])
