"""Runs an ONNX model on the NPU (QNN HTP) through ONNX Runtime's QNN
execution provider, then on the CPU, and compares them.

CPU fallback is off for the NPU session (session.disable_cpu_ep_fallback),
so the session fails unless QNN takes every node. QNN's own profile
(basic level) shows the HTP's accelerator time."""
import argparse
import csv
import os
import sys
import tempfile
import time

import numpy as np
import onnxruntime as ort
import onnxruntime_qnn

ap = argparse.ArgumentParser()
ap.add_argument("--model", required=True)
ap.add_argument("--runs", type=int, default=50)
args = ap.parse_args()

ort.set_default_logger_severity(3)
ort.register_execution_provider_library(onnxruntime_qnn.get_ep_name(), onnxruntime_qnn.get_library_path())
npus = [
    d
    for d in ort.get_ep_devices()
    if d.ep_name == onnxruntime_qnn.get_ep_name() and d.device.type == ort.OrtHardwareDeviceType.NPU
]
if not npus:
    sys.exit("no QNN NPU device")
print(f"onnxruntime {ort.__version__}, onnxruntime-qnn {onnxruntime_qnn.__version__}"
      f" (QNN {onnxruntime_qnn.build_and_package_info.qnn_version})")
print(f"ADSP_LIBRARY_PATH={os.environ.get('ADSP_LIBRARY_PATH', '(unset)')}")

prof = os.path.join(tempfile.mkdtemp(prefix="npu-demo-"), "qnn-profile.csv")
so = ort.SessionOptions()
so.add_session_config_entry("session.disable_cpu_ep_fallback", "1")
so.add_provider_for_devices(npus, {"backend_type": "htp", "profiling_level": "basic", "profiling_file_path": prof})
t0 = time.perf_counter()
npu = ort.InferenceSession(args.model, so)
print(f"NPU session: {npu.get_providers()} (made in {(time.perf_counter() - t0) * 1000:.0f} ms)")
cpu = ort.InferenceSession(args.model, providers=["CPUExecutionProvider"])

inp = npu.get_inputs()[0]
x = np.random.default_rng(1).standard_normal(inp.shape).astype(np.float32)


def bench(sess):
    sess.run(None, {inp.name: x})
    t = time.perf_counter()
    for _ in range(args.runs):
        y = sess.run(None, {inp.name: x})[0]
    return y, (time.perf_counter() - t) / args.runs * 1000


y_npu, ms_npu = bench(npu)
y_cpu, ms_cpu = bench(cpu)
del npu  # writes the profile
print(f"NPU (QNN HTP): {ms_npu:.2f} ms/run")
print(f"CPU:           {ms_cpu:.2f} ms/run ({ms_cpu / ms_npu:.1f}x the NPU)")
err = float(np.abs(y_npu - y_cpu).max())
print(f"max |NPU - CPU| = {err:.4f} (output max {float(np.abs(y_cpu).max()):.2f}; the HTP runs FP16)")

acc = [r for r in csv.reader(open(prof)) if len(r) > 6 and r[6] == "Accelerator (execute) time"]
threads = [r for r in csv.reader(open(prof)) if len(r) > 6 and r[6] == "Number of HVX threads used"]
if not acc:
    sys.exit("QNN profile has no HTP accelerator time: the HTP did not run")
us = sorted(int(r[2]) for r in acc)
print(f"QNN profile: {len(acc)} HTP executions, accelerator time median {us[len(us) // 2]} us,"
      f" HVX threads {threads[0][2] if threads else '?'}")
