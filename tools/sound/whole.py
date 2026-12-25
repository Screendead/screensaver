#!/usr/bin/env python3
"""Whether a recording comes through the engine whole: tools/sound/whole.py <render.wav> [bank folder]

The workbench's `din` writes render.wav.heard.txt beside its sound: when each single thing begins and where among the bank's samples its take does. For
each one that has two seconds to itself, this sets the render against the take: how much of the energy lies under 200 Hz in each (its weight), how many
dB the loudest sample of its first 10 ms stands over the loudest half second (its clap), and how many ms lie between the moment it was to be heard and
the first sample a tenth as loud as its loudest. Best on one sound alone (`din out.wav --sound cannon`), where nothing else is in the render.
"""
import json, os, subprocess, sys
import numpy as np

render, folder = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "build/sounds"
raw = subprocess.run(["/opt/homebrew/bin/ffmpeg", "-v", "error", "-i", render, "-f", "f32le", "-ac", "1", "-ar", "48000", "-"], capture_output=True).stdout
mix = np.frombuffer(raw, np.float32).astype(float)
takes = {t["first"]: t for t in json.load(open(os.path.join(folder, "bank.json")))["takes"]}
pcm = np.memmap(os.path.join(folder, "bank.pcm"), dtype="<i2", mode="r")
heard = [l.split() for l in open(render + ".heard.txt") if l.strip()]
times = [float(h[0]) for h in heard]

def weight(x):
    power = np.abs(np.fft.rfft(x)) ** 2
    return power[np.fft.rfftfreq(len(x), 1 / 48000) < 200].sum() / (power.sum() + 1e-30)

def clap(x):
    square = np.concatenate([[0], np.cumsum(x ** 2)])
    half = np.sqrt((square[24000:] - square[:-24000]).max() / 24000) if len(x) > 24000 else np.sqrt((x ** 2).mean())
    return 20 * np.log10(np.abs(x[:480]).max() / (half + 1e-12) + 1e-12)

for k, (t, x, y, voice, first) in enumerate(heard):
    t, first = float(t), int(first)
    alone = all(abs(t - other) > 2 for i, other in enumerate(times) if i != k)
    if first not in takes or t < 0 or not alone:
        continue
    take = np.array(pcm[first:first + takes[first]["frames"]], dtype=float) / 32768
    onset = int(np.argmax(np.abs(take) > 0.1 * np.abs(take).max()))
    take = take[onset:][:96000]
    begin = int(round(t * 48000))
    part = mix[begin:begin + len(take)]
    if len(part) < 4800:
        continue
    late = (int(np.argmax(np.abs(part) > 0.1 * np.abs(part).max()))) / 48
    print(f"{voice:9} at {t:6.2f} s: under 200 Hz {100 * weight(take):3.0f}% of the take, {100 * weight(part):3.0f}% of it in the render; "
          f"its first 10 ms {clap(take):+5.1f} dB over its loudest half second in the take, {clap(part):+5.1f} in the render; begins {late:4.1f} ms after its moment")
