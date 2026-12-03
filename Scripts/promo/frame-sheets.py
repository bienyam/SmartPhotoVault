#!/usr/bin/env python3
"""A frame sheet per filmed scene: one frame at every MARK of the clip (0.6 s after the mark, when the screen has
settled), labelled with the mark and its time in the clip. Also writes marks.txt (clip, seconds into the clip, mark).

    frame-sheets.py <clips-dir> <notes-dir>

Reads <notes-dir>/clip-starts.txt ("<clip> <unix start> <test>") and <notes-dir>/logs/<test>.log ("MARK <unix> <label>").
"""
from __future__ import annotations

import os
import re
import subprocess
import sys

from PIL import Image, ImageDraw

clips, notes = sys.argv[1], sys.argv[2]
starts = []
for line in open(os.path.join(notes, "clip-starts.txt")):
    parts = line.split()
    if len(parts) >= 3:
        starts.append((parts[0], float(parts[1]), parts[2]))

out_marks = open(os.path.join(notes, "marks.txt"), "w")
os.makedirs(os.path.join(notes, "frame-sheets"), exist_ok=True)
for clip, start, test in starts:
    video = os.path.join(clips, clip + ".mp4")
    log = os.path.join(notes, "logs", test + ".log")
    if not os.path.exists(video) or not os.path.exists(log):
        continue
    marks, seen = [], set()
    for line in open(log, errors="replace"):
        m = re.match(r"^MARK (\d+\.\d+) (\S+)", line)
        if m and m.group(2) not in seen:
            seen.add(m.group(2))
            marks.append((float(m.group(1)) - start, m.group(2)))
    frames = []
    for offset, label in marks:
        out_marks.write(f"{clip}\t{offset:7.2f}\t{label}\n")
        png = os.path.join(notes, "frame-sheets", f"{clip}-{label}.png")
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-ss", f"{max(0.0, offset + 0.6):.2f}", "-i", video,
                        "-frames:v", "1", "-vf", "scale=360:-1", png], check=False)
        if os.path.exists(png):
            frames.append((png, f"{label} @ {offset:.1f}s"))
    if not frames:
        continue
    w, h = Image.open(frames[0][0]).size
    cols = 6
    rows = (len(frames) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (w + 8), rows * (h + 30)), "white")
    draw = ImageDraw.Draw(sheet)
    for i, (png, text) in enumerate(frames):
        x, y = (i % cols) * (w + 8), (i // cols) * (h + 30)
        sheet.paste(Image.open(png).convert("RGB"), (x + 4, y + 26))
        draw.text((x + 6, y + 6), text, fill="black")
    sheet.save(os.path.join(notes, "frame-sheets", f"{clip}-sheet.jpg"), quality=88)
    print(f"{clip}: {len(frames)} frames")
