#!/usr/bin/env python3
"""Convert baked height maps (assets/textures/<set>_height.png) into
tangent-space normal maps (<set>_normal.png) with wrap-around Sobel
gradients, so the maps tile seamlessly. Run after bake_textures.py:

    python3 tools/blender/height_to_normal.py [strength]

Strength is per-set: strong relief for stone/paving, gentler for
metal, subtle for cloth/leather.
"""
import os
import sys

import numpy as np
from PIL import Image

BASE = os.path.dirname(os.path.abspath(__file__))
TEX_DIR = os.path.normpath(os.path.join(BASE, "..", "..", "assets", "textures"))
HEIGHT_DIR = os.path.join(BASE, "heights")

STRENGTH = {
    "stone": 2.2,
    "stone1k": 2.2,
    "metal": 1.4,
    "metal1k": 1.4,
    "paving": 2.4,
    "cloth": 0.9,
    "leather": 1.1,
}


def convert(set_name: str, strength: float) -> None:
    src = os.path.join(HEIGHT_DIR, "%s_height.png" % set_name)
    dst = os.path.join(TEX_DIR, "%s_normal.png" % set_name)
    h = np.asarray(Image.open(src).convert("L"), dtype=np.float32) / 255.0
    # Sobel gradients with wraparound (the maps are tileable).
    gx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1))
    gx += 2.0 * (np.roll(np.roll(h, -1, axis=0), -1, axis=1) - np.roll(np.roll(h, -1, axis=0), 1, axis=1)) * 0.0
    # Full 3x3 Sobel, wraparound on both axes.
    tl = np.roll(np.roll(h, 1, axis=0), 1, axis=1)
    tc = np.roll(h, 1, axis=0)
    tr = np.roll(np.roll(h, 1, axis=0), -1, axis=1)
    ml = np.roll(h, 1, axis=1)
    mr = np.roll(h, -1, axis=1)
    bl = np.roll(np.roll(h, -1, axis=0), 1, axis=1)
    bc = np.roll(h, -1, axis=0)
    br = np.roll(np.roll(h, -1, axis=0), -1, axis=1)
    dx = (tr + 2 * mr + br) - (tl + 2 * ml + bl)
    dy = (bl + 2 * bc + br) - (tl + 2 * tc + tr)
    nx = -dx * strength
    ny = dy * strength  # image rows run downward; Godot expects +Y up in UV
    nz = np.ones_like(h)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    out = np.empty((h.shape[0], h.shape[1], 3), dtype=np.uint8)
    out[..., 0] = np.clip((nx * inv * 0.5 + 0.5) * 255.0, 0, 255)
    out[..., 1] = np.clip((ny * inv * 0.5 + 0.5) * 255.0, 0, 255)
    out[..., 2] = np.clip((nz * inv * 0.5 + 0.5) * 255.0, 0, 255)
    Image.fromarray(out, "RGB").save(dst)
    print("NORMAL", dst, os.path.getsize(dst))


def main() -> None:
    for set_name, s in STRENGTH.items():
        convert(set_name, s)
    print("ALL NORMALS DONE")


if __name__ == "__main__":
    main()
