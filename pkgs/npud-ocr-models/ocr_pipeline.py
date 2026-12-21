"""PP-OCR pre- and post-processing for fixed-shape (static) models.

The NPU (QNN HTP) needs static shapes, so the detector runs at one input
size and the recogniser at a few fixed widths ("buckets"). Everything here
is numpy/OpenCV on the CPU; only the two networks run on the NPU.

Output per line: text, score, the line quad in image pixels, and word quads
derived from the CTC time steps (Markup's redaction needs word boxes).
"""
from dataclasses import dataclass, field

import cv2
import numpy as np
import pyclipper
import yaml


# ---------- model metadata ----------

def load_rec_dict(yml_path):
    """CTC classes: blank, the dictionary, then a space (PaddleOCR's order)."""
    with open(yml_path, encoding="utf-8") as f:
        meta = yaml.safe_load(f)
    chars = [str(c) for c in meta["PostProcess"]["character_dict"]]
    return ["<blank>"] + chars + [" "]


def load_det_params(yml_path):
    with open(yml_path, encoding="utf-8") as f:
        post = yaml.safe_load(f)["PostProcess"]
    return {
        "thresh": float(post["thresh"]),
        "box_thresh": float(post["box_thresh"]),
        "unclip_ratio": float(post["unclip_ratio"]),
    }


# ---------- detection ----------

DET_MEAN = np.array([0.485, 0.456, 0.406], np.float32)
DET_STD = np.array([0.229, 0.224, 0.225], np.float32)


def det_preprocess(img_bgr, det_h, det_w):
    """Fit the image into det_h x det_w (keep aspect, pad bottom/right)."""
    h, w = img_bgr.shape[:2]
    scale = min(det_h / h, det_w / w)
    nh, nw = max(1, round(h * scale)), max(1, round(w * scale))
    resized = img_bgr if (nh, nw) == (h, w) else cv2.resize(img_bgr, (nw, nh), interpolation=cv2.INTER_AREA)
    canvas = np.zeros((det_h, det_w, 3), np.float32)
    canvas[:nh, :nw] = (resized.astype(np.float32) / 255.0 - DET_MEAN) / DET_STD
    return canvas.transpose(2, 0, 1)[None], scale


def _mini_box(contour):
    rect = cv2.minAreaRect(contour)
    pts = sorted(cv2.boxPoints(rect).tolist(), key=lambda p: p[0])
    left = sorted(pts[:2], key=lambda p: p[1])
    right = sorted(pts[2:], key=lambda p: p[1])
    box = np.array([left[0], right[0], right[1], left[1]], np.float32)  # tl tr br bl
    return box, min(rect[1])


def _box_score(prob, box):
    h, w = prob.shape
    xmin = int(np.clip(np.floor(box[:, 0].min()), 0, w - 1))
    xmax = int(np.clip(np.ceil(box[:, 0].max()), 0, w - 1))
    ymin = int(np.clip(np.floor(box[:, 1].min()), 0, h - 1))
    ymax = int(np.clip(np.ceil(box[:, 1].max()), 0, h - 1))
    mask = np.zeros((ymax - ymin + 1, xmax - xmin + 1), np.uint8)
    shifted = box.copy()
    shifted[:, 0] -= xmin
    shifted[:, 1] -= ymin
    cv2.fillPoly(mask, shifted.reshape(1, -1, 2).astype(np.int32), 1)
    return cv2.mean(prob[ymin:ymax + 1, xmin:xmax + 1], mask)[0]


def _unclip(box, ratio):
    poly_area = cv2.contourArea(box)
    length = cv2.arcLength(box, True)
    if length == 0:
        return None
    distance = poly_area * ratio / length
    off = pyclipper.PyclipperOffset()
    off.AddPath(box.astype(np.int64).tolist(), pyclipper.JT_ROUND, pyclipper.ET_CLOSEDPOLYGON)
    out = off.Execute(distance)
    return np.array(out[0], np.float32) if out else None


def det_postprocess(prob, scale, img_hw, params, min_size=3, max_candidates=3000):
    """DB post-processing (PaddleOCR's DBPostProcess, quad mode)."""
    bitmap = (prob > params["thresh"]).astype(np.uint8)
    contours, _ = cv2.findContours(bitmap, cv2.RETR_LIST, cv2.CHAIN_APPROX_SIMPLE)
    H, W = img_hw
    boxes = []
    for contour in contours[:max_candidates]:
        box, sside = _mini_box(contour)
        if sside < min_size:
            continue
        score = _box_score(prob, box)
        if score < params["box_thresh"]:
            continue
        grown = _unclip(box, params["unclip_ratio"])
        if grown is None:
            continue
        box, sside = _mini_box(grown.reshape(-1, 1, 2))
        if sside < min_size + 2:
            continue
        box = box / scale
        box[:, 0] = np.clip(box[:, 0], 0, W - 1)
        box[:, 1] = np.clip(box[:, 1], 0, H - 1)
        boxes.append((box, float(score)))
    # reading order: top to bottom, then left to right on the same row
    boxes.sort(key=lambda b: (round(b[0][0, 1] / 10), b[0][0, 0]))
    return boxes


# ---------- recognition ----------

REC_H = 48


def crop_quad(img_bgr, quad):
    """Warp the quad to an upright rectangle (PaddleOCR's rotate crop)."""
    w = int(max(np.linalg.norm(quad[0] - quad[1]), np.linalg.norm(quad[2] - quad[3])))
    h = int(max(np.linalg.norm(quad[0] - quad[3]), np.linalg.norm(quad[1] - quad[2])))
    w, h = max(w, 1), max(h, 1)
    dst = np.array([[0, 0], [w, 0], [w, h], [0, h]], np.float32)
    m = cv2.getPerspectiveTransform(quad.astype(np.float32), dst)
    crop = cv2.warpPerspective(img_bgr, m, (w, h), borderMode=cv2.BORDER_REPLICATE, flags=cv2.INTER_CUBIC)
    rotated = h / w >= 1.5
    if rotated:
        crop = np.rot90(crop)
    return crop, rotated


def pick_bucket(crop, buckets):
    need = REC_H * crop.shape[1] / crop.shape[0]
    for b in buckets:
        if need <= b:
            return b
    return buckets[-1]


def rec_preprocess(crop, width):
    """Height 48, width as the aspect asks up to `width`, zero-pad the rest."""
    h, w = crop.shape[:2]
    nw = min(width, max(1, int(np.ceil(REC_H * w / h))))
    resized = cv2.resize(crop, (nw, REC_H), interpolation=cv2.INTER_LINEAR).astype(np.float32)
    out = np.zeros((3, REC_H, width), np.float32)
    out[:, :, :nw] = ((resized / 255.0 - 0.5) / 0.5).transpose(2, 0, 1)
    return out, nw


@dataclass
class Line:
    text: str
    score: float
    quad: list
    words: list = field(default_factory=list)


def ctc_decode(idx, conf, classes):
    """Greedy CTC over per-step argmax/max, keeping each character's time
    step (for word boxes)."""
    chars, steps, scores = [], [], []
    prev = -1
    for t, (i, c) in enumerate(zip(idx, conf)):
        if i != prev and i != 0:
            chars.append(classes[i] if i < len(classes) else "")
            steps.append(t)
            scores.append(float(c))
        prev = i
    return chars, steps, scores


def words_from_steps(chars, steps, T, used_w, width, quad, rotated):
    """Split on spaces; map each word's time span back onto the line quad.

    Time step t covers x in [t, t+1) * width / T of the padded input; the
    text occupies [0, used_w). u in [0, 1] runs along the line quad.
    """
    if rotated:
        return []  # vertical text: line box only
    stride = width / T
    words, cur = [], []
    for ch, t in zip(chars + [" "], steps + [None]):
        if ch == " " or t is None:
            if cur:
                words.append(cur)
            cur = []
        else:
            cur.append((ch, t))
    q = np.asarray(quad, np.float32)
    out = []
    for w in words:
        x0 = max(0.0, (w[0][1] - 1.5) * stride)
        x1 = min(float(used_w), (w[-1][1] + 1.5) * stride)
        u0, u1 = x0 / used_w, min(1.0, x1 / used_w)
        top0, top1 = q[0] + u0 * (q[1] - q[0]), q[0] + u1 * (q[1] - q[0])
        bot0, bot1 = q[3] + u0 * (q[2] - q[3]), q[3] + u1 * (q[2] - q[3])
        out.append({"text": "".join(c for c, _ in w),
                    "quad": np.round([top0, top1, bot1, bot0], 1).tolist()})
    return out
