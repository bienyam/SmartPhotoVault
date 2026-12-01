#!/usr/bin/env python3
"""Makes a seeded photo phone-sized: long side 4032 and a fine, sensor-like grain, so the file is
about 2.6-4.5 MB like a real iPhone photo (the app assumes 3.5 MB per photo). EXIF is kept.

The grain is per-pixel at full size. The app's checks read a 360-pixel copy drawn at 128 pixels, where
the grain averages out: on test images it moved the sharpness score by under 3 and the average light
by under 1.5 (blur threshold 40, dark threshold 14), so it doesn't change which group a photo lands in.

    grain.py <file.jpg> [<file.jpg> ...]
"""
from __future__ import annotations

import io
import os
import sys

import numpy as np
from PIL import Image

LO, HI = 2_600_000, 4_500_000


def encode(base: np.ndarray, sigma: float, exif: bytes | None, seed: int) -> bytes:
    rng = np.random.default_rng(seed)
    noisy = base + rng.normal(0.0, sigma, base.shape[:2]).astype(np.float32)[..., None] if sigma > 0 else base
    out = Image.fromarray(np.clip(noisy, 0, 255).astype(np.uint8))
    buf = io.BytesIO()
    out.save(buf, "JPEG", quality=92, exif=exif or b"")
    return buf.getvalue()


def fix(path: str) -> None:
    im = Image.open(path)
    exif = im.info.get("exif")
    im = im.convert("RGB")
    w, h = im.size
    scale = 4032 / max(w, h)
    if abs(scale - 1) > 0.01:
        im = im.resize((round(w * scale), round(h * scale)), Image.LANCZOS)
    base = np.asarray(im, dtype=np.float32)
    seed = abs(hash(os.path.basename(path))) % (2**32)
    data = b""
    for sigma in (7.0, 11.0, 15.0):
        data = encode(base, sigma, exif, seed)
        if len(data) >= LO:
            break
    if len(data) > HI:
        data = encode(base, 4.0, exif, seed)
    with open(path, "wb") as f:
        f.write(data)
    print(f"{os.path.basename(path)} {len(data)}")


if __name__ == "__main__":
    for p in sys.argv[1:]:
        try:
            fix(p)
        except Exception as e:  # one bad file must not stop the seed
            print(f"{p} skipped: {e}", file=sys.stderr)
