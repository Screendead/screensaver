#!/usr/bin/env python3
"""Whether a burst is heard in the frame it is seen in: tools/sound/sync.py clip.mp4 [count]

The workbench's `clip` writes clip.mp4.heard.txt beside its film: for every gun and burst it gave a sound, the second its sound begins at and where on the
field it is. For the first `count` (ten) bursts that have nothing else bright near them just before, this finds the first frame in which the picture there
turns bright, and says how many thousandths of a second lie between that frame's time and the sound. A frame is shown for 1000 / fps ms: at 60 frames a
second the picture itself is 17 ms coarse.
"""
import subprocess, sys
import numpy as np

FFMPEG, FFPROBE = "/opt/homebrew/bin/ffmpeg", "/opt/homebrew/bin/ffprobe"
clip, count = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 10
w, h, rate = subprocess.run([FFPROBE, "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,r_frame_rate", "-of", "csv=p=0", clip],
                            capture_output=True, text=True).stdout.strip().split(",")
w, h, fps = int(w), int(h), eval(rate)
# Half size is enough to see a burst by, and a quarter of the memory.
if w > 1000:
    w, h = w // 2, h // 2
raw = subprocess.run([FFMPEG, "-v", "error", "-i", clip, "-vf", f"scale={w}:{h}", "-f", "rawvideo", "-pix_fmt", "gray", "-"], capture_output=True).stdout
frames = np.frombuffer(raw, np.uint8).reshape(-1, h, w)
heard = [l.split() for l in open(clip + ".heard.txt") if l.strip()]
late, done = [], 0
for t, x, y, voice, *_ in heard:
    if voice not in ("blast", "bomb", "magazine", "crash") or done >= count:
        continue
    t, x, y = float(t), float(x), float(y)
    # The field fills the picture but for a narrow margin; a burst is a few dozen pixels wide.
    cx, cy, r = int((0.5 + (x - 0.5) * 0.985) * w), int((0.5 + (y - 0.5) * 0.985) * h), max(w // 60, 8)
    k = int(round(t * fps))
    if k < 12 or k + 12 >= len(frames) or cx < r or cy < r or cx + r >= w or cy + r >= h:
        continue
    light = frames[k - 12:k + 12, cy - r:cy + r, cx - r:cx + r].reshape(24, -1).astype(float)
    bright = (light > 200).sum(axis=1)
    before = bright[:8]
    # Something else was bursting there already: no telling which is which.
    if before.max() > 6:
        continue
    first = next((i for i in range(8, 24) if bright[i] > before.max() + 12), None)
    if first is None:
        continue
    seen = (k - 12 + first) / fps
    late.append((t - seen) * 1000)
    done += 1
    print(f"{voice:8} at {x:.2f}, {y:.2f}: heard at {t:7.3f} s, first bright in the frame at {seen:7.3f} s: the sound is {late[-1]:+5.0f} ms after it")
if late:
    print(f"{len(late)} bursts: the sound between {min(late):+.0f} and {max(late):+.0f} ms after the first bright frame, {np.mean(late):+.0f} on average; a frame lasts {1000 / fps:.0f} ms")
else:
    print("no burst could be told apart")
