#!/usr/bin/env python3
"""Makes the battlefield's bank of recorded sounds from the table beside this file.

    tools/sound/gather.py <folder that holds the Sonniss GDC bundles> [<out folder>] [--voices cannon,musket]

Writes bank.pcm (16-bit mono, 48 kHz, take after take) and bank.json (what is where) to build/sounds/. The recordings may be used in one's own
projects but not passed on as sounds, so neither they nor the bank are ever committed. The volleys of arrows are no rows of the table: arrows.py makes them of
the loops of strings, patter and digging that this has cut.

A row of takes.json:
  voice, near, eras, loop    as in the bank: a case of Voice, metres from the source, the ages it belongs to (left out: all), whether it goes round
  make                       which gun it is a shot of: a battery's shots are all of one make, and the makes of a voice stand here from the heaviest to the
                             lightest. If not said, the recording it is from
  file, from, to             the recording, below the folder of bundles, and what is taken of it, in seconds. In a loop the last `cross` seconds are not
                             heard by themselves: they are laid over its beginning
  channel                    a channel's number, or mid: the mean of the first two
  speed                      played slower (below 1) and so deeper: a pistol becomes a cannon
  high, low                  what is cut off below and above, in Hz: 25 and nothing if not said
  fade                       seconds the end of a single sound takes to die away
  rise                       seconds the beginning of a single sound takes to come up, where it is cut out of the middle of something
  even                       the level is held steady, over about this many seconds
  crest                      dB its peaks may stand above its mean level: what stands higher is turned down, softly, for as long as it does
  cross                      seconds of a loop's seam: 1 if not said
  parts                      instead of one recording several, laid over each other: each its own file, from, to, channel, speed, high, low, rise and fade,
                             and `at`, how many seconds in, and how loud: `dB` over what it was recorded at, or `peak`, where its peak is to stand
  drive                      dB it is driven into its own ceiling, softly: a part, or all the parts together but those marked `over`. It gives a deep sound
                             the overtones that small loudspeakers can still make. All together they then peak at 0 dB, and what is `over` stands on that
  ceiling                    dB the whole is driven into a last soft ceiling, `over` and all
  now                        what comes before the blow is cut off: it begins a millisecond before it
  strew                      the parts are thrown about a loop at random, a great many of them, wherever they fall, so that it has no seam: `seconds` long,
                             `each` of them a second, their `speed`, `dB` and `low` between two bounds (the soft ones are the dull ones: they are far off),
                             `seed` for another throw of the same. Not in a loop: a volley. The first at once, the most of them soon after it, the last
                             by `seconds`, and all their tails after that
  dies                       [until, by], in seconds: left alone until the one, 40 dB under its peak by the other and 60 soon after, in one falling line. It ends
                             where nothing more is heard of it
  off                        left out of the bank
  good                       somebody listened to it and it is good, whatever the rule says

The rule (`judge`) is what twenty-one takes, listened to one by one, taught about a shot or a burst. Its clap: the loudest twentieth of a second stands 6 to
35 dB over the half second after it; below that it is a roar with no blow in it, above that a click with nothing behind it. In a burst every round must fall
away before the next, by 31 dB. And it is there at once: no more than 10 ms from the first of it to half its height. Its weight, what lies in 60 to 300 Hz
against 1 to 8 kHz, is told beside them; the best liked, a Browning at 5 m, has 12 dB.
"""
import argparse, json, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from pathlib import Path
import numpy as np
import arrows

RATE = 48000
LEAD = 0.25
JUDGED = "musket cannon gun rifle round rattle mortar blast bomb".split()


@lru_cache(None)
def shape(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=sample_rate,channels", "-of", "csv=p=0", str(path)],
                         capture_output=True, text=True, check=True).stdout
    return [int(v) for v in out.strip().split(",")[:2]]


def cut(folder, row):
    """A recording as it will be heard: resampled, filtered, one channel."""
    x = heard(folder, *[row.get(k) for k in ("file", "channel", "from", "to", "speed", "high", "low")])
    if "drive" in row and "parts" not in row:
        x = driven(x, row["drive"])
    return x * (10 ** (row["peak"] / 20) / np.abs(x).max() if "peak" in row else 10 ** (row.get("dB", 0) / 20))


def driven(x, dB):
    top = np.abs(x).max()
    return np.tanh(x / top * 10 ** (dB / 20)) * top


# Many of the great throngs are made of the same pieces.
@lru_cache(300)
def heard(folder, file, channel, start, end, speed, high, low):
    path, speed = folder / file, speed or 1
    seconds = (end - start) / speed
    rate, channels = shape(path)
    lead = min(LEAD, start)
    chain = [f"asetrate={round(rate * speed)}"] if speed != 1 else []
    chain += [f"aresample={RATE}:filter_size=64:phase_shift=10:cutoff=0.96"] + [f"highpass=f={high or 25}"] * 2
    chain += [f"lowpass=f={low}"] * 2 if low else []
    raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{start - lead:.4f}", "-t", f"{lead + seconds * speed + 0.05:.4f}", "-i", str(path), "-map", "0:a:0",
                          "-af", ",".join(chain), "-f", "f32le", "-c:a", "pcm_f32le", "-"], capture_output=True, check=True).stdout
    x = np.frombuffer(raw, np.float32).reshape(-1, channels).astype(np.float64)
    x = x[:, :2].mean(1) if channel == "mid" else x[:, channel]
    first, count = round(lead / speed * RATE), round(seconds * RATE)
    if len(x) < first + count - RATE // 10:
        raise ValueError(f"{path.name} ends before {start + seconds * speed:.2f} s")
    x = x[first:first + count]
    return np.pad(x, (0, count - len(x)))


def faded(x, row):
    n, m = min(round(row.get("fade", 0.1) * RATE), len(x)), min(round(row.get("rise", 0.0015) * RATE), len(x))
    x[:m] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, m))
    x[-n:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, n))
    return x


def strewn(folder, row):
    s = row["strew"]
    around = row.get("loop", False)
    dice, size, count = np.random.default_rng(s.get("seed", 1)), round(s["seconds"] * RATE), round(s["seconds"] * s["each"])
    # Every part as loud as the rest: how near each falls is for the dice to say.
    parts = [faded(cut(folder, p), p) for p in row["parts"]]
    parts = [p / rms(p, 0.05) * 10 ** (r.get("dB", 0) / 20) for p, r in zip(parts, row["parts"])]
    if not around:
        size += round(max(len(p) for p in parts) / s.get("speed", [1, 1])[0])
    out, order = np.zeros(size), []
    for k in range(count):
        order = order or list(dice.permutation(len(parts)))
        x, speed, far = parts[order.pop()], dice.uniform(*s.get("speed", [1, 1])), dice.uniform()
        x = np.interp(np.arange(int((len(x) - 1) / speed)) * speed, np.arange(len(x)), x)
        if "low" in s:
            near, dull = s["low"][1], s["low"][0]
            n = len(x) + 2048
            x = np.fft.irfft(np.fft.rfft(x, n) / (1 + (np.fft.rfftfreq(n, 1 / RATE) / (near * (dull / near) ** far)) ** 2), n)[:len(x)]
        x = x * 10 ** ((s["dB"][1] + (s["dB"][0] - s["dB"][1]) * far) / 20)
        when = (k + dice.uniform()) / count * size if around else min(k, 1) * dice.beta(1.3, 2.2) * s["seconds"] * RATE
        np.add.at(out, (int(when) + np.arange(len(x))) % size, x)
    return out if around else out[:np.flatnonzero(np.abs(out) > np.abs(out).max() * 3e-4)[-1] + 1]


def smooth(x, n, mode):
    c = np.cumsum(np.pad(x, (n // 2 + 1, n - n // 2 - 1), mode=mode))
    return (c[n:] - c[:-n])[:len(x)] / n


def pressed(x, crest, mode):
    """Peaks held at `crest` dB over the mean level: from 5 ms before one to 60 ms after it."""
    n = round(0.005 * RATE)
    blocks = np.abs(np.pad(x, (0, -len(x) % n))).reshape(-1, n).max(1)
    near = np.max([np.roll(blocks, k) for k in range(-1, 13)], axis=0)
    turn = np.minimum(1, np.sqrt((x * x).mean()) * 10 ** (crest / 20) / (near + 1e-12))
    return x * smooth(np.repeat(turn, n)[:len(x)], 2 * n, mode)


def rms(x, seconds):
    """The loudest stretch of that length."""
    n = min(round(seconds * RATE), len(x))
    c = np.cumsum(np.concatenate([[0.0], x * x]))
    return float(np.sqrt((c[n:] - c[:-n]).max() / n))


def take(folder, row):
    if "strew" in row:
        x = strewn(folder, row)
    elif "parts" in row:
        parts = [(round(p.get("at", 0) * RATE), cut(folder, p)) for p in row["parts"]]
        if not row.get("loop"):
            parts = [(at, faded(x, p)) for (at, x), p in zip(parts, row["parts"])]
        size = (min if row.get("loop") else max)(at + len(x) for at, x in parts)
        laid = lambda over: sum((np.pad(x, (at, size))[:size] for (at, x), p in zip(parts, row["parts"]) if bool(p.get("over")) == over), np.zeros(size))
        x = laid(False)
        if "drive" in row:
            x = driven(x / np.abs(x).max(), row["drive"])
        x = x + laid(True)
        if "ceiling" in row:
            x = np.tanh(x * 10 ** (row["ceiling"] / 20))
    else:
        x = cut(folder, row)
    mode = "wrap" if "strew" in row else "reflect"
    if "even" in row:
        level = np.sqrt(smooth(x * x, round(row["even"] * RATE), mode) + 1e-12)
        x = x * np.clip(np.median(level) / level, 0.2, 5)
    if "crest" in row:
        x = pressed(pressed(x, row["crest"], mode), row["crest"], mode)
    if row.get("loop") and "strew" not in row:
        n = round(row.get("cross", 1) * RATE)
        t = np.linspace(0, np.pi / 2, n)
        head, tail, rise, fall = x[:n], x[-n:], np.sin(t), np.cos(t)
        # Where the two are alike they add up to more than equal power allows for.
        alike = float((head * tail).sum() / np.sqrt((head ** 2).sum() * (tail ** 2).sum() + 1e-20))
        x = np.concatenate([(head * rise + tail * fall) / np.sqrt(1 + 2 * alike * rise * fall), x[n:-n]])
    elif not row.get("loop"):
        if row.get("now"):
            x = x[max(int(np.argmax(np.abs(x) > np.abs(x).max() * 0.12)) - RATE // 1000, 0):]
        if "dies" in row:
            x = damped(x, *row["dies"])
            row = {**row, "fade": 0.08}
        x = faded(x, {**row, "rise": 0.0005} if row.get("now") else row)
    if row.get("loop"):
        # Small pieces cut short add up to something that leans to one side. Taken out as of a ring, so that the seam holds.
        f = np.fft.rfftfreq(len(x), 1 / RATE)
        x = np.fft.irfft(np.fft.rfft(x) * f ** 4 / np.sqrt(f ** 8 + 25.0 ** 8), len(x))
    x *= 10 ** (-1 / 20) / np.abs(x).max()
    return np.round(x * 32767).astype("<i2")


def level(x, seconds):
    n = round(seconds * RATE)
    c = np.cumsum(np.concatenate([[0.0], x * x]))
    return 10 * np.log10(np.maximum(c[n:] - c[:-n], 0) / n + 1e-12)


def damped(x, until, by):
    """As if the air took it faster: the loss begins gently and then grows by so many dB a second, no more of them than it takes."""
    n, t = round(0.02 * RATE), np.maximum(np.arange(len(x)) / RATE - until, 0)
    line, top = t * t / (t + 0.15), 20 * np.log10(np.abs(x[:round(until * RATE)]).max())
    marks = [(round(when * RATE), top - under) for when, under in ((by, 40), (until + 1.4 * (by - until), 60)) if round(when * RATE) + n < len(x)]
    rings = lambda k: any(level(x * 10 ** (-k * line / 20), 0.02)[at:].max() > limit for at, limit in marks)
    if rings(0):
        least, most = 0.0, 400.0
        for _ in range(16):
            k = (least + most) / 2
            least, most = (k, most) if rings(k) else (least, k)
        x = x * 10 ** (-most * line / 20)
    heard = np.flatnonzero(level(x, 0.02) > top - 60)
    return x[:min(heard[-1] + round(0.09 * RATE), len(x))]


def between(x, low, high):
    n = len(x) + 4096
    f = np.fft.rfftfreq(n, 1 / RATE)
    return np.fft.irfft(np.fft.rfft(x, n) / np.sqrt((1 + (low / np.maximum(f, 1e-3)) ** 8) * (1 + (f / high) ** 8)), n)[:len(x)]


def judge(voice, x):
    """What is wrong with a shot, a burst or an explosion, if anything; and its weight, its clap (or the fall between rounds) and its wait."""
    s = between(x, 120, 14000)
    quick, slow = level(s, 0.005), level(s, 0.05)
    top = quick[:2 * RATE].max()
    begins = int(np.argmax(quick > top - 20))
    wait = (int(np.argmax(quick > top - 6)) - begins) / RATE * 1000
    blow = x[max(begins - RATE // 1000, 0):][:round(0.15 * RATE)]
    weight = 10 * np.log10(((between(blow, 60, 300) ** 2).sum() + 1e-12) / ((between(blow, 1000, 8000) ** 2).sum() + 1e-12))
    rounds, gap, k = [], round(0.05 * RATE), begins
    if voice == "rattle":
        while k + gap < len(quick):
            at = k + int(np.argmax(quick[k:k + gap]))
            if quick[at] > top - 10:
                rounds.append(at)
                k = at + gap
            else:
                k += gap // 2
        falls = [quick[a] - quick[a:b].min() for a, b in zip(rounds, rounds[1:])]
        clap = float(np.median(falls)) if falls else 0.0
        wrong = [] if clap >= 31 else ["its rounds run together"]
    else:
        at = int(np.argmax(slow[:2 * RATE]))
        after = s[at + RATE // 10:at + RATE // 2]
        clap = float(slow[at] - 10 * np.log10((after ** 2).mean() + 1e-12)) if len(after) > RATE // 100 else 60.0
        wrong = ["no blow in it"] if clap < 6 else ["a click with nothing behind it"] if clap > 35 else []
    return wrong + (["late"] if wait > 10 else []), weight, clap, wait


def main():
    a = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    a.add_argument("bundles", type=Path)
    a.add_argument("out", type=Path, nargs="?", default=Path(__file__).resolve().parents[2] / "build/sounds")
    a.add_argument("--voices", help="only these, with commas between them")
    a.add_argument("--all", action="store_true", help="tell what the rule finds in every take, not only in those that break it")
    a = a.parse_args()
    rows = json.loads(Path(__file__).with_name("takes.json").read_text())
    rows = [r for r in rows if not r.get("off")]
    if a.voices:
        rows = [r for r in rows if r["voice"] in a.voices.split(",")]
    with ThreadPoolExecutor(4) as pool:
        sounds = list(pool.map(lambda r: take(a.bundles, r), rows))
    a.out.mkdir(parents=True, exist_ok=True)
    first, takes = 0, []
    for row, s in zip(rows, sounds):
        loop = row.get("loop", False)
        entry = {"voice": row["voice"], "first": first, "frames": len(s), "loop": loop, "near": row["near"]}
        if "eras" in row:
            entry["eras"] = row["eras"]
        entry["gain"] = round(-18 - 20 * float(np.log10(rms(s / 32768, 0.5 if loop else 0.05))), 1)
        entry["from"] = Path(row["file"] if "file" in row else row["parts"][0]["file"]).stem + (f" and {len(row['parts']) - 1} more" if "parts" in row else "")
        if "make" in row:
            entry["make"] = row["make"]
        takes.append(entry)
        first += len(s)
    (a.out / "bank.pcm").write_bytes(b"".join(s.tobytes() for s in sounds))
    lines = ",\n  ".join(json.dumps(t, ensure_ascii=False) for t in takes)
    (a.out / "bank.json").write_text(f'{{"rate": {RATE}, "takes": [\n  {lines}\n]}}\n')
    for k, (row, s) in enumerate(zip(rows, sounds)):
        if row["voice"] in JUDGED:
            wrong, weight, clap, wait = judge(row["voice"], s / 32768)
            if a.all or wrong and not row.get("good"):
                print(f"{row['voice']}[{sum(r['voice'] == row['voice'] for r in rows[:k])}] weight {weight:.0f} clap {clap:.0f} wait {wait:.0f} ms",
                      ", ".join(wrong) or "right", "(good, as heard)" if row.get("good") else "")
    for v in dict.fromkeys(t["voice"] for t in takes):
        of = [t for t in takes if t["voice"] == v]
        print(f"{v:12} {len(of):3} takes  {sum(t['frames'] for t in of) / RATE:6.1f} s  {min(t['near'] for t in of)} to {max(t['near'] for t in of)} m")
    print(f"{len(takes)} takes, {first / RATE / 60:.1f} minutes, {first * 2 / 1e6:.0f} MB in {a.out}")
    if {"strings", "patter", "digging"} <= {t["voice"] for t in takes if t["loop"]}:
        arrows.rewrite(a.out, a.out)


if __name__ == "__main__":
    main()
