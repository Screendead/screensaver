#!/usr/bin/env python3
"""Judges WAVs that nobody here can listen to: tools/sound/judge.py [--pictures] [--sheet out.png] a.wav b.wav ...

For each: loudness (EBU R 128, integrated, range, true peak), crest factor, what a laptop's speakers keep of it (the level lost with everything under 120 Hz
taken away), where its energy lies, the largest step between two samples (a click is a step far above the rest), how periodic its loudness is at the
battle's eight ticks a second and at any rate from 2 to 40 a second, how far its spectrum changes from one second to the next (0: a loop or a drone); and
its character: where the middle of its spectrum lies, how many sounds begin in a second, how far the quietest second is under the loudest, each also with
everything under 180 Hz taken away, as a laptop's speakers give it.
With --pictures, a spectrogram over a waveform beside each WAV, as <name>.png; with --sheet, all of them one under another in one picture, smaller.
A spectrogram runs from 40 Hz at the bottom to 20 kHz at the top, an octave every tenth of its height or so, with lines at 100 Hz, 1 kHz and 10 kHz and a
tick every second; black is 90 dB under full scale.
"""
import re, struct, subprocess, sys, wave, zlib
import numpy as np

FFMPEG = "/opt/homebrew/bin/ffmpeg"

def read(path):
    with wave.open(path) as w:
        n, width, ch, rate = w.getnframes(), w.getsampwidth(), w.getnchannels(), w.getframerate()
        raw = np.frombuffer(w.readframes(n), dtype=np.uint8).reshape(-1, width)
    x = np.zeros(len(raw), dtype=np.int32)
    for k in range(width):
        x |= raw[:, k].astype(np.int32) << (8 * k)
    x = (x << (32 - 8 * width)) >> (32 - 8 * width)
    return (x / float(1 << (8 * width - 1))).reshape(-1, ch), rate

def db(v):
    return 20 * np.log10(max(float(v), 1e-12))

def loudness(path):
    out = subprocess.run([FFMPEG, "-nostats", "-i", path, "-filter_complex", "ebur128=peak=true", "-f", "null", "-"], capture_output=True, text=True).stderr
    tail = out[out.rfind("Summary:"):]
    def number(label):
        m = re.search(label + r":\s+(-?[\d.]+|-inf)", tail)
        return float(m.group(1)) if m and m.group(1) != "-inf" else float("-inf")
    return number("I"), number("LRA"), number("Peak")

def character(mono, rate):
    """Where the middle of its spectrum lies, in Hz; how many sounds begin in a second; and how many dB the quietest second is under the loudest."""
    power = np.abs(np.fft.rfft(mono)) ** 2
    f = np.fft.rfftfreq(len(mono), 1 / rate)
    centroid = float((f * power).sum() / (power.sum() + 1e-30))
    # A sound begins where what there is above 1.5 kHz, a shot's crack or a blow's edge, stands 7 dB over the loudest of the 30 ms before it in a stretch
    # of 5 ms, is no fainter than 35 dB under the loudest of all, and the last one began at least 40 ms ago.
    size, hop = 256, 128
    frames = np.lib.stride_tricks.sliding_window_view(mono, size)[::hop] * np.hanning(size)
    spectrum = np.abs(np.fft.rfft(frames, axis=1)) ** 2
    edge = int(1500 / (rate / size))
    high = 10 * np.log10(spectrum[:, edge:].sum(axis=1) + 1e-12)
    floor, onsets, last = high.max() - 35, 0, -100
    for i in range(12, len(high)):
        if high[i] > floor and high[i] > high[i - 12:i - 1].max() + 7 and i - last > 15:
            onsets, last = onsets + 1, i
    # Seconds that begin every tenth of a second, the first and the last half second left out: they fade.
    step = rate // 10
    squares = np.concatenate([[0], np.cumsum(mono ** 2)])
    starts = range(rate // 2, len(mono) - rate - rate // 2, step)
    seconds = [10 * np.log10((squares[k + rate] - squares[k]) / rate + 1e-12) for k in starts]
    return centroid, onsets / (len(mono) / rate), (max(seconds) - min(seconds)) if seconds else 0


def judge(path, pictures):
    x, rate = read(path)
    mono = x.mean(axis=1)
    peak, rms = np.abs(x).max(), np.sqrt((x ** 2).mean())
    spec = np.fft.rfft(mono)
    f = np.fft.rfftfreq(len(mono), 1 / rate)
    power = np.abs(spec) ** 2
    total = power.sum() + 1e-30
    bands = [(0, 60), (60, 250), (250, 2000), (2000, 8000), (8000, 24000)]
    share = [100 * power[(f >= a) & (f < b)].sum() / total for a, b in bands]
    kept = db(np.sqrt(power[f >= 120].sum() / total))
    step = np.abs(np.diff(x, axis=0)).max()
    # Loudness in steps of 5 ms, and how like itself it is when shifted.
    hop = rate // 200
    env = np.sqrt((mono[: len(mono) // hop * hop].reshape(-1, hop) ** 2).mean(axis=1))
    env = env - np.convolve(env, np.ones(200) / 200, mode="same")
    def like(lag):
        a, b = env[:-lag], env[lag:]
        return float((a * b).sum() / (np.sqrt((a * a).sum() * (b * b).sum()) + 1e-30))
    tick = like(25)
    lags = range(5, 101)
    worst = max(lags, key=like)
    # How far the spectrum of one second is from that of the next, in dB over a third-octave picture: a loop does not move.
    edges = 50 * 2 ** (np.arange(0, 28) / 3)
    seconds = []
    for k in range(len(mono) // rate):
        p = np.abs(np.fft.rfft(mono[k * rate:(k + 1) * rate] * np.hanning(rate))) ** 2
        ff = np.fft.rfftfreq(rate, 1 / rate)
        seconds.append([10 * np.log10(p[(ff >= a) & (ff < b)].sum() + 1e-12) for a, b in zip(edges[:-1], edges[1:])])
    moves = float(np.mean(np.abs(np.diff(np.array(seconds), axis=0)))) if len(seconds) > 1 else 0
    i, lra, tp = loudness(path)
    print(f"{path}")
    print(f"  {len(mono) / rate:.1f} s   {i:.1f} LUFS   range {lra:.1f} LU   true peak {tp:.1f} dB   crest {db(peak / (rms + 1e-12)):.1f} dB   first {db(np.abs(x[0]).max()):.0f} dB   last {db(np.abs(x[-1]).max()):.0f} dB")
    print(f"  under 60 Hz {share[0]:.0f}%   60-250 {share[1]:.0f}%   250-2k {share[2]:.0f}%   2k-8k {share[3]:.0f}%   over 8k {share[4]:.0f}%   without what is under 120 Hz: {kept:.1f} dB")
    print(f"  largest step {db(step):.1f} dB   loudness like itself 125 ms on: {tick:.2f}; most at {worst * 5} ms: {like(worst):.2f}   spectrum moves {moves:.1f} dB a second")
    c, o, d = character(mono, rate)
    # As a laptop's speakers give it: nothing under 180 Hz.
    high = np.fft.rfft(mono)
    high[np.fft.rfftfreq(len(mono), 1 / rate) < 180] = 0
    lc, lo, ld = character(np.fft.irfft(high, len(mono)), rate)
    print(f"  middle of the spectrum {c:.0f} Hz   {o:.1f} sounds begin a second   the quietest second {d:.1f} dB under the loudest   |   without what is under 180 Hz: {lc:.0f} Hz, {lo:.1f} a second, {ld:.1f} dB")
    if pictures:
        png(picture(x, rate), re.sub(r"\.wav$", "", path) + ".png")

def picture(x, rate, width=1500, height=420, strip=70):
    """The spectrogram of a sound over its waveform, as rows of RGB bytes."""
    mono = x.mean(axis=1)
    rows = height
    hz = 40 * (20000 / 40) ** (np.arange(rows + 1) / rows)
    img = np.zeros((rows, width))
    # Long windows for what is low, short ones for what is high, where the ear tells times apart better.
    for size, low, high in ((8192, 0, 300), (2048, 300, 2500), (512, 2500, 30000)):
        pad = np.concatenate([np.zeros(size // 2), mono, np.zeros(size // 2)])
        starts = (np.arange(width) * (len(mono) / width)).astype(int)
        frames = np.stack([pad[s:s + size] for s in starts]) * np.hanning(size)
        mag = np.abs(np.fft.rfft(frames, axis=1)) / (size / 4)
        f = np.fft.rfftfreq(size, 1 / rate)
        for r in range(rows):
            if hz[r] < low or hz[r] >= high:
                continue
            a, b = np.searchsorted(f, hz[r]), max(np.searchsorted(f, hz[r + 1]), np.searchsorted(f, hz[r]) + 1)
            img[rows - 1 - r] = mag[:, a:b].max(axis=1)
    level = np.clip((20 * np.log10(img + 1e-9) + 90) / 90, 0, 1)
    # Black through violet and red to pale yellow.
    stops = np.array([[0, 0, 0], [40, 10, 90], [140, 30, 110], [230, 80, 60], [252, 180, 60], [252, 250, 200]], dtype=float)
    at = level * (len(stops) - 1)
    i = np.minimum(at.astype(int), len(stops) - 2)
    rgb = stops[i] + (stops[i + 1] - stops[i]) * (at - i)[..., None]
    for mark in (100, 1000, 10000):
        r = rows - 1 - int(np.log(mark / 40) / np.log(20000 / 40) * rows)
        rgb[r, ::4] = np.maximum(rgb[r, ::4], 90)
    for sec in range(1, int(len(mono) / rate) + 1):
        c = min(int(sec * rate / len(mono) * width), width - 1)
        rgb[-8:, c] = 255
    wavepart = np.zeros((strip, width, 3))
    span = max(len(mono) // width, 1)
    peaks = np.abs(mono[: span * width].reshape(width, span)).max(axis=1) if len(mono) >= width else np.zeros(width)
    for c in range(width):
        h = int(min(peaks[c], 1) * (strip // 2 - 1))
        wavepart[strip // 2 - h: strip // 2 + h + 1, c] = 235
    return np.concatenate([rgb, wavepart]).astype(np.uint8)

def png(rgb, path):
    h, w, _ = rgb.shape
    raw = b"".join(b"\x00" + rgb[r].tobytes() for r in range(h))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))

flags, args, sheet, k = ("--pictures", "--sheet"), [], None, 1
while k < len(sys.argv):
    if sys.argv[k] == "--sheet":
        sheet, k = sys.argv[k + 1], k + 1
    elif sys.argv[k] != "--pictures":
        args.append(sys.argv[k])
    k += 1
if not args:
    print(__doc__)
for p in args:
    judge(p, "--pictures" in sys.argv)
if sheet:
    png(np.concatenate([picture(*read(p), width=1300, height=230, strip=36) for p in args]), sheet)
