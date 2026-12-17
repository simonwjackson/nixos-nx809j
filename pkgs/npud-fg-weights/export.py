"""export.py SCRIPT ARGS...: run denial-gaming's export_rife422.py so that
its output is the same on every build.

The tool's activation ranges are float32 minima and maxima of PyTorch
convolutions, so a different summation order changes their last bits.
This runs PyTorch on one thread and without oneDNN (whose kernels follow
the CPU); the derivation also fixes ATen's CPU kernels
(ATEN_CPU_CAPABILITY=default) and OpenBLAS's (OPENBLAS_CORETYPE).
"""
import runpy
import sys

import torch

torch.set_num_threads(1)
torch.set_num_interop_threads(1)
torch.backends.mkldnn.enabled = False
torch.backends.nnpack.set_flags(False)

script = sys.argv[1]
sys.argv = [script] + sys.argv[2:]
runpy.run_path(script, run_name="__main__")
