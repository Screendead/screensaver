#!/usr/bin/env python3
"""What fights sound like, as a picture and in numbers: a spectrogram for each wav, one under the other, with what the workbench wrote beside it of when each sound began.

    tools/sound/look.py <out.png> <label>=<a.wav> [<label>=<b.wav> ...] [--voices strings,hiss,patter]

Under each picture's label stand how loud its bands are, in dB, and how much they come and go: the standard deviation of their level over the seconds, which is
little in a sound that never stops. Then, for each voice named, how alike the sounds of it are that follow each other: the correlation of what is heard in the
first second of one and of the next, by band and hundredth of a second. 1 is the same again. Sounds begun together count once.
"""
import argparse, subprocess
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

RATE, HOP, SIZE = 48000, 480, 2048
BANDS = [(80, 300), (300, 1000), (1000, 3000), (3000, 8000)]
COLOURS = {"strings": (255, 190, 60), "hiss": (90, 220, 255), "patter": (140, 255, 120)}


def sound(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32)


def heard(path):
    x = sound(path)
    frames = np.lib.stride_tricks.sliding_window_view(np.pad(x, SIZE // 2), SIZE)[::HOP] * np.hanning(SIZE)
    return np.abs(np.fft.rfft(frames, axis=1)) ** 2 / (SIZE * 0.375 * SIZE / 2)


def begins(path, voice):
    beside = Path(str(path) + ".heard.txt")
    return sorted(float(l.split()[0]) for l in beside.read_text().splitlines() if l.split()[3] == voice) if beside.exists() else []


def alike(p, whens):
    """In third-octave bands: the shape of each sound's first second, without how loud it is."""
    f = np.fft.rfftfreq(SIZE, 1 / RATE)
    edges = 100 * 2 ** (np.arange(22) / 3)
    bands = np.log10(np.stack([p[:, (f >= a) & (f < b)].sum(1) for a, b in zip(edges, edges[1:])], 1) + 1e-9)
    whens = [w for k, w in enumerate(whens) if k == 0 or w - whens[k - 1] > 0.3]
    pieces = [bands[int(w * 100):int(w * 100) + 100] for w in whens if w > 0 and w * 100 + 100 < len(bands)]
    pieces = [q - q.mean() for q in pieces]
    return [float((a * b).sum() / np.sqrt((a * a).sum() * (b * b).sum())) for a, b in zip(pieces, pieces[1:])]


def comes_again(path):
    """The most any stretch of the sound is the same, wave for wave, as what is heard more than a second later: a loop's round, or a take played twice."""
    x = sound(path)[::3]
    s = np.fft.rfft(x, 2 * len(x))
    s /= np.convolve(np.abs(s), np.ones(401) / 401, "same") + 1e-9
    r = np.fft.irfft(np.abs(s) ** 2)[:len(x) * 3 // 4]
    k = RATE // 3 + int(np.argmax(np.abs(r[RATE // 3:])))
    return abs(r[k]) / r[0] * len(x) / (len(x) - k), k * 3 / RATE


def main():
    a = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    a.add_argument("out", type=Path)
    a.add_argument("wavs", nargs="+")
    a.add_argument("--voices", default="strings,hiss,patter")
    a = a.parse_args()
    f, rows = np.fft.rfftfreq(SIZE, 1 / RATE), []
    wide, tall = 1600, 380
    for item in a.wavs:
        label, path = item.split("=", 1)
        p = heard(path)
        said = []
        for low, high in BANDS:
            level = 10 * np.log10(p[:, (f >= low) & (f < high)].sum(1) + 1e-10)
            tenths = level[:len(level) // 10 * 10].reshape(-1, 10).mean(1)
            said.append(f"{low}-{high} Hz {10 * np.log10((10 ** (level / 10)).mean()):.0f} +-{tenths.std():.1f}")
        rows_at = np.geomspace(80, 12000, tall)[::-1]
        picture = p[:, np.searchsorted(f, rows_at).clip(0, len(f) - 1)].T
        shown = np.clip((10 * np.log10(picture + 1e-12) + 85) / 55, 0, 1)
        shown = shown[:, (np.arange(wide) * shown.shape[1] / wide).astype(int)]
        colour = np.stack([np.clip(shown * 2.2 - 0.5, 0, 1), np.clip(shown * 1.8 - 0.8, 0, 1) * 0.9 + 0.05, np.clip(0.15 + shown * 1.2 - np.clip(shown * 2 - 1.2, 0, 1), 0, 1)], -1)
        im = Image.new("RGB", (wide + 60, tall + 78), (12, 12, 16))
        im.paste(Image.fromarray((colour * 255).astype(np.uint8)), (60, 40))
        d = ImageDraw.Draw(im)
        d.text((60, 4), f"{label}    " + "    ".join(said), fill=(230, 230, 230), font_size=16)
        for hz in (100, 300, 1000, 3000, 10000):
            d.text((6, 32 + int(np.argmin(np.abs(rows_at - hz)))), f"{hz}", fill=(180, 180, 180), font_size=14)
        long = len(p) / 100
        for s in range(0, int(long) + 1, 5):
            d.text((60 + s / long * wide, tall + 58), f"{s} s", fill=(180, 180, 180), font_size=14)
        same, later = comes_again(path)
        print(f"{label}: " + "; ".join(said) + f"; at most {same:.2f} of it comes again, {later:.1f} s later")
        for v in a.voices.split(","):
            whens = begins(path, v)
            for w in whens:
                d.line([(60 + w / long * wide, tall + 40), (60 + w / long * wide, tall + 54)], fill=COLOURS.get(v, (255, 255, 255)), width=3)
            r = alike(p, whens)
            if r:
                print(f"  {v}: {len(whens)} begun; one is like the next by {np.mean(r):.2f} (at most {max(r):.2f}); {np.diff(whens).min():.2f} to {np.diff(whens).max():.2f} s apart")
        rows.append(im)
    whole = Image.new("RGB", (wide + 60, sum(r.height for r in rows)))
    y = 0
    for r in rows:
        whole.paste(r, (0, y))
        y += r.height
    whole.save(a.out)


if __name__ == "__main__":
    main()
