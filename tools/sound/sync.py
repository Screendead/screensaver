#!/usr/bin/env python3
"""Whether what is heard lines up with what is seen: tools/sound/sync.py clip.mp4 [least size in points, 6]

The workbench's `clip` writes clip.mp4.heard.txt beside its film: for every single thing it gave a sound, the second of the film its sound begins at,
where on the field it is, what it is, its take, how large it is drawn in points of a picture 1728 wide, and how many dB under full scale its loudest
sample is. This holds that against the film itself, and says three things.

Of the bursts at least so large: in which frame the picture where each is first turns bright, and how many ms lie between the beginning of that frame
and the sound. A burst is found if, within four frames either side of its sound, the disc it is drawn in gains bright points (a thirtieth of it, two at
least) from one frame to the next; the first such frame is taken, which another burst close by and just before can be.

How loud goes with how large: for the bursts by size, how loud their loudest sample is to be, and how loud the film's sound is in the 15 ms after
each begins.

How far the sound falls between big hits: for each burst within 6 dB of the loudest that has a fifth of a second to the next such, how far the
loudest 20 ms of the film's sound just after it stand over the quietest 20 ms before the next.
"""
import subprocess, sys
import numpy as np

FFMPEG, FFPROBE = "/opt/homebrew/bin/ffmpeg", "/opt/homebrew/bin/ffprobe"
clip, least = sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 6
w, h, rate = subprocess.run([FFPROBE, "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,r_frame_rate", "-of", "csv=p=0", clip],
                            capture_output=True, text=True).stdout.strip().split(",")[:3]
full, fps = int(w), eval(rate)
# Half size is enough to see a burst by, and a quarter of the memory.
w, h = (int(w) // 2, int(h) // 2) if int(w) > 1000 else (int(w), int(h))
raw = subprocess.run([FFMPEG, "-v", "error", "-i", clip, "-vf", f"scale={w}:{h}", "-f", "rawvideo", "-pix_fmt", "gray", "-"], capture_output=True).stdout
frames = np.frombuffer(raw, np.uint8).reshape(-1, h, w)
sound = np.frombuffer(subprocess.run([FFMPEG, "-v", "error", "-i", clip, "-f", "f32le", "-ac", "1", "-ar", "48000", "-"], capture_output=True).stdout, np.float32).astype(float)
heard = [l.split() for l in open(clip + ".heard.txt") if l.strip()]
bursts = sorted((float(t), float(x), float(y), float(size), float(level)) for t, x, y, voice, take, size, level in heard if voice in ("blast", "bomb", "magazine", "crash") and float(t) >= 0.2)

def db(x):
    return 20 * np.log10(max(x, 1e-9))

late, lost, crowded = [], 0, 0
for t, x, y, size, level in bursts:
    if size < least:
        continue
    # One that another burst touches, a fifth of a second before it or less, cannot be told from that one.
    if any(0 <= t - u[0] <= 0.2 and (u[1], u[2]) != (x, y) and np.hypot((u[1] - x) * 1728, (u[2] - y) * 1116) < 2 * (size + u[3]) for u in bursts):
        crowded += 1
        continue
    # The field fills the picture; a burst's fire is drawn to about twice its size.
    cx, cy, r = int(x * w), int(y * h), max(int(2 * size * w / 1728), 3)
    k = int(round(t * fps))
    if k < 5 or k + 5 >= len(frames) or cx < r or cy < r or cx + r >= w or cy + r >= h:
        continue
    patch = frames[k - 5:k + 5, cy - r:cy + r + 1, cx - r:cx + r + 1].reshape(10, -1)
    rise = np.diff((patch >= 200).sum(axis=1))
    first = np.nonzero(rise >= max(2, patch.shape[1] // 30))[0]
    if not len(first):
        lost += 1
        continue
    late.append((t - (k - 4 + int(first[0])) / fps) * 1000)
late = np.array(late)
if len(late):
    print(f"bursts of {least:.0f} points and more: {len(late) + lost + crowded}, of which {crowded} touch one just before them; of the others {len(late)} found in the picture, {lost} not; of those found the sound begins within 40 ms of the frame in {100 * (abs(late) <= 40).mean():.0f}%, "
          f"within 20 ms in {100 * (abs(late) <= 20).mean():.0f}%; in the middle {np.median(late):+.0f} ms after it, from {late.min():+.0f} to {late.max():+.0f}; a frame lasts {1000 / fps:.0f} ms")
else:
    print(f"no burst of {least:.0f} points and more could be found in the picture ({lost} looked for)")

print("how loud goes with how large:")
sizes = np.array([b[3] for b in bursts])
for a, b in ((0, 4), (4, 6), (6, 9), (9, 13), (13, 17), (17, 99)):
    these = [u for u in bursts if a <= u[3] < b]
    if not these:
        continue
    said = np.array([u[4] for u in these])
    there = np.array([db(np.abs(sound[int(u[0] * 48000):int(u[0] * 48000) + 720]).max()) for u in these if int(u[0] * 48000) + 720 < len(sound)])
    print(f"  {a:2} to {b:2} points: {len(these):4} bursts, to be {np.median(said):+5.1f} dB in the middle ({said.min():+5.1f} to {said.max():+5.1f}); the film's sound just after each {np.median(there):+5.1f} dB")

top = max(b[4] for b in bursts) if bursts else 0
big = [b[0] for b in bursts if b[4] >= top - 6]
square = np.concatenate([[0], np.cumsum(sound ** 2)])
def level(a, b):
    a, b = int(a * 48000), int(b * 48000)
    span = square[a + 960:b + 1] - square[a:b - 959]
    return (10 * np.log10(span.max() / 960 + 1e-12), 10 * np.log10(span.min() / 960 + 1e-12)) if len(span) > 0 else None
falls = []
for a, b in zip(big, big[1:]):
    if b - a < 0.2 or int(b * 48000) >= len(sound):
        continue
    hit, rest = level(a, a + 0.1), level(a + 0.1, b)
    if hit and rest:
        falls.append(hit[0] - rest[1])
if falls:
    falls = np.array(falls)
    print(f"between big hits ({len(big)} within 6 dB of the loudest, {len(falls)} with a fifth of a second to the next): the sound falls by {np.median(falls):.0f} dB in the middle, "
          f"by {np.percentile(falls, 10):.0f} dB or more nine times in ten")
