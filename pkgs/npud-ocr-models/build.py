"""Build PP-OCRv6 small for OCR on the phone: fixed-shape float models (the
CPU engine) and QNN HTP context binaries for npud, offline (x86_64).

usage: build.py static --det DET.onnx --rec REC.onnx --out DIR
       build.py qnn --static DIR --det-yml DET.yml --qnn QNN_DIR
                    [--soc SM8850] [--arch 81] --out OUT_DIR CALIB_IMAGE...

Steps, as the phase 1 study measured them on asama (the "best" set):
  1. fixed shapes: detector 1x3x2688x1216; recognisers 8x3x48x320,
     4x3x48x800 and 2x3x48x1600 with argmax/max on the class axis;
  2. calibration tensors from the images through the float models (CPU);
  3. static QDQ: detector a8w8, recognisers a16w8 (8-bit weights);
  4. context binaries with ONNX Runtime's QNN EP (offline HTP prepare):
     graph optimisation mode 3 for the detector only.
`static` does step 1 (DIR/det.onnx, DIR/rec_<W>.onnx, the phase 1 names
that denial-ocr's CPU entry reads); `qnn`
does steps 2-4 and writes OUT_DIR/<name>.bin, the raw QNN context binaries
npud's CTX_LOAD reads, and OUT_DIR/<name>.json with each graph's inputs
and outputs.
"""
import argparse
import glob
import json
import os
import shutil
import tempfile

import cv2
import numpy as np
import onnx
import onnx.version_converter
import onnxruntime as ort
from onnxruntime.quantization import CalibrationDataReader, QuantType, quantize
from onnxruntime.quantization.execution_providers.qnn import get_qnn_qdq_config, qnn_preprocess_model

import ocr_pipeline as P

ort.set_default_logger_severity(3)
DET_HW = (2688, 1216)
REC_BUCKETS = [(320, 8), (800, 4), (1600, 2)]


def cpu_session(path):
    so = ort.SessionOptions()
    so.intra_op_num_threads = 1  # same float sums on every build
    return ort.InferenceSession(path, so, providers=["CPUExecutionProvider"])


def make_static(src, dst, dims, argmax):
    """Fixed input shape, ONNX shape inference, then ORT constant folding."""
    m = onnx.load(src)
    keep = m.graph.input[0]
    del m.graph.input[1:]
    if m.ir_version < 4:
        m.ir_version = 4
    for d, v in zip(keep.type.tensor_type.shape.dim, dims):
        d.ClearField("dim_param")
        d.dim_value = v
    for o in m.graph.output:
        o.type.tensor_type.ClearField("shape")
    if argmax:
        g = m.graph
        probs = g.output[0].name
        g.node.extend([
            onnx.helper.make_node("ArgMax", [probs], ["idx"], axis=2, keepdims=0),
            onnx.helper.make_node("ReduceMax", [probs], ["conf"], axes=[2], keepdims=0),
        ])
        del g.output[:]
        g.output.extend([
            onnx.helper.make_tensor_value_info("idx", onnx.TensorProto.INT64, None),
            onnx.helper.make_tensor_value_info("conf", onnx.TensorProto.FLOAT, None),
        ])
    m = onnx.shape_inference.infer_shapes(m)
    tmp = dst + ".in.onnx"
    onnx.save(m, tmp)
    so = ort.SessionOptions()
    so.intra_op_num_threads = 1
    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_BASIC
    so.optimized_model_filepath = dst
    ort.InferenceSession(tmp, so, providers=["CPUExecutionProvider"])
    os.remove(tmp)
    onnx.save(onnx.shape_inference.infer_shapes(onnx.load(dst)), dst)


class Reader(CalibrationDataReader):
    def __init__(self, name, tensors):
        self.it = iter([{name: t} for t in tensors])

    def get_next(self):
        return next(self.it, None)


def calib_tensors(det_path, det_params, images):
    det = cpu_session(det_path)
    name = det.get_inputs()[0].name
    buckets = [w for w, _ in REC_BUCKETS]
    det_t, rec_t = [], {w: [] for w in buckets}
    for path in images:
        img = cv2.imread(path, cv2.IMREAD_COLOR)
        x, scale = P.det_preprocess(img, *DET_HW)
        det_t.append(x)
        prob = det.run(None, {name: x})[0][0, 0]
        for quad, _ in P.det_postprocess(prob, scale, img.shape[:2], det_params):
            crop, _ = P.crop_quad(img, quad)
            w = P.pick_bucket(crop, buckets)
            rec_t[w].append(P.rec_preprocess(crop, w)[0])
    return det_t, rec_t


def quant(src, dst, tensors, act):
    up, pre = dst + ".op13.onnx", dst + ".pre.onnx"
    m = onnx.load(src)
    if max(o.version for o in m.opset_import if o.domain in ("", "ai.onnx")) < 13:
        m = onnx.version_converter.convert_version(m, 13)  # ReduceMax on 8/16-bit ints
    onnx.save(m, up)
    if not qnn_preprocess_model(up, pre):
        shutil.copy(up, pre)
    os.remove(up)
    name = cpu_session(pre).get_inputs()[0].name
    cfg = get_qnn_qdq_config(pre, Reader(name, tensors), activation_type=act,
                             weight_type=QuantType.QUInt8)
    quantize(pre, dst, cfg)
    os.remove(pre)


def rec_batches(crops, w, bsz):
    out = []
    for k in range(0, max(len(crops), bsz), bsz):
        b = np.zeros((bsz, 3, P.REC_H, w), np.float32)
        chunk = crops[k:k + bsz]
        if chunk:
            b[:len(chunk)] = np.stack(chunk)
        out.append(b)
    return out[:64]


def context_binary(qnn, model, out_dir, name, soc, arch, opt3):
    if not context_binary.registered:
        ort.register_execution_provider_library("QNNExecutionProvider", f"{qnn}/libonnxruntime_providers_qnn.so")
        context_binary.registered = True
    devs = [d for d in ort.get_ep_devices() if d.ep_name == "QNNExecutionProvider"]
    tmp = tempfile.mkdtemp()
    ctx = os.path.join(tmp, name + "_ctx.onnx")
    so = ort.SessionOptions()
    so.add_session_config_entry("session.disable_cpu_ep_fallback", "1")
    so.add_session_config_entry("ep.context_enable", "1")
    so.add_session_config_entry("ep.context_embed_mode", "0")
    so.add_session_config_entry("ep.context_file_path", ctx)
    opts = {"backend_path": f"{qnn}/libQnnHtp.so", "soc_model": soc, "htp_arch": arch}
    if opt3:
        opts["htp_graph_finalization_optimization_mode"] = "3"
    so.add_provider_for_devices(devs, opts)
    ort.InferenceSession(model, so)
    bins = glob.glob(os.path.join(tmp, "*.bin"))
    assert len(bins) == 1, bins
    shutil.copy(bins[0], os.path.join(out_dir, name + ".bin"))
    m = onnx.load(model)

    def io(vs):
        return [{"name": v.name, "dims": [d.dim_value for d in v.type.tensor_type.shape.dim]} for v in vs]
    with open(os.path.join(out_dir, name + ".json"), "w") as f:
        json.dump({"name": name, "inputs": io(m.graph.input), "outputs": io(m.graph.output)}, f, indent=1)
    shutil.rmtree(tmp)
    print(name, os.path.getsize(os.path.join(out_dir, name + ".bin")), flush=True)


context_binary.registered = False


def det_name():
    return "det.onnx"


def cmd_static(a):
    """The fixed-shape float models: the CPU engine runs these as they are."""
    os.makedirs(a.out, exist_ok=True)
    make_static(a.det, os.path.join(a.out, det_name()), [1, 3, *DET_HW], False)
    for w, bsz in REC_BUCKETS:
        make_static(a.rec, os.path.join(a.out, f"rec_{w}.onnx"), [bsz, 3, P.REC_H, w], True)


def cmd_qnn(a):
    """Calibrate on the float models, quantise, compile for the HTP."""
    os.makedirs(a.out, exist_ok=True)
    work = tempfile.mkdtemp()
    det_f = os.path.join(a.static, det_name())
    det_t, rec_t = calib_tensors(det_f, P.load_det_params(a.det_yml), a.images)
    print("calibration:", len(det_t), "screens,", {w: len(v) for w, v in rec_t.items()}, "lines", flush=True)
    det_q = os.path.join(work, "det-q.onnx")
    quant(det_f, det_q, det_t, QuantType.QUInt8)
    context_binary(a.qnn, det_q, a.out, f"ppocrv6s-det-{DET_HW[1]}x{DET_HW[0]}-a8w8", a.soc, a.arch, True)
    for w, bsz in REC_BUCKETS:
        rec_q = os.path.join(work, f"rec_{w}-q.onnx")
        crops = rec_t[w] or rec_t[REC_BUCKETS[0][0]]
        quant(os.path.join(a.static, f"rec_{w}.onnx"), rec_q, rec_batches(crops, w, bsz), QuantType.QUInt16)
        context_binary(a.qnn, rec_q, a.out, f"ppocrv6s-rec-{w}-a16w8", a.soc, a.arch, False)
    shutil.rmtree(work)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("static")
    for k in ("--det", "--rec", "--out"):
        s.add_argument(k, required=True)
    q = sub.add_parser("qnn")
    for k in ("--static", "--det-yml", "--qnn", "--out"):
        q.add_argument(k, required=True)
    q.add_argument("--soc", default="SM8850")
    q.add_argument("--arch", default="81")
    q.add_argument("images", nargs="+")
    a = ap.parse_args()
    if a.cmd == "static":
        cmd_static(a)
    else:
        cmd_qnn(a)


if __name__ == "__main__":
    main()
