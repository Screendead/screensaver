#!/usr/bin/env python3
"""Makes a bank's volleys of arrows: the strings, the flight and the fall, each a take of its own.

    tools/sound/arrows.py <folder that holds a bank> [<out folder>] [--only build/sounds-look/takes]

Reads bank.pcm and bank.json, which it leaves as they are, and writes them again with the volleys to build/sounds/. tools/sound/gather.py does the same with the
bank it has just made, so that a bank made anew from the recordings has them too. A bank that has volleys gets new ones in their place.

  strings   cut from the bank's own loop of them, a stretch for every few bows, dulled, over a low thrum that is noise. 0.7 to 1.1 s
  hiss      arrows in the air. There is no recording of any: it is noise through a band for each arrow, each at its own distance, louder as it nears and lower
            as it goes. 1.3 to 4.4 s, for the score takes one about as long as they fly
  patter    arrows coming down: earth, which is noise and the bank's recordings of spades; and one in nine into wood, from the bank's loop of blows on it

`near` says how many there are: 60 a few bows, 150 a whole unit. The bank may not be passed on, and neither may what is made from it.
"""
import argparse, json, wave
from pathlib import Path
import numpy as np

RATE = 48000
AGES = ["bronze", "antiquity", "medieval"]
# How many seconds a flight lasts from the first string to the last arrow down.
FLIGHTS = [1.3, 1.8, 2.4, 3.2, 4.4]


def shaped(dice, count, low, high, falls=1.0):
    """Noise that lies between two frequencies, and falls away above by `falls` times 6 dB an octave."""
    f = np.fft.rfftfreq(count, 1 / RATE)
    gain = 1 / np.sqrt((1 + (low / np.maximum(f, 1)) ** 4) * (1 + (f / high) ** (2 * falls)))
    x = np.fft.irfft(np.fft.rfft(dice.standard_normal(count)) * gain, count)
    return x / np.sqrt((x * x).mean())


def dulled(x, hz, high=60):
    n = len(x) + 4096
    f = np.fft.rfftfreq(n, 1 / RATE)
    return np.fft.irfft(np.fft.rfft(x, n) / np.sqrt((1 + (f / hz) ** 4) * (1 + (high / np.maximum(f, 1)) ** 6)), n)[:len(x)]


def lay(out, x, at):
    at = int(at)
    n = min(len(x), len(out) - at)
    if n > 0:
        out[at:at + n] += x[:n]


def stretch(dice, loop, seconds, speed):
    """That much of a loop, from anywhere in it, at another speed."""
    at = dice.uniform(0, len(loop)) + np.arange(int(seconds * RATE)) * speed
    return np.interp(at, np.arange(len(loop)), loop, period=len(loop))


def done(x, fade=0.12):
    n = int(fade * RATE)
    x[-n:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, n))
    x[:48] *= np.linspace(0, 1, 48)
    # No arrow stands out of the crowd: what is more than three times as loud as the loudest tenth of a second is turned down softly.
    n = RATE // 10
    c = np.cumsum(np.concatenate([[0.0], x * x]))
    top = 3 * np.sqrt((c[n:] - c[:-n]).max() / n)
    x = np.tanh(x / top) * top
    return np.round(x / np.abs(x).max() * 10 ** (-1 / 20) * 32767).astype("<i2")


def loosed(dice, count, spread):
    """When each of a volley's bows is let go: the most of them soon after the first."""
    when = dice.beta(1.3, 2.6, count) * spread
    return np.sort(when - when.min())


def strings(dice, loop, many):
    spread = dice.uniform(0.35, 0.6) if many < 40 else dice.uniform(0.5, 0.8)
    out = np.zeros(int((spread + 0.4) * RATE))
    for when in loosed(dice, many // 3, spread):
        long = dice.uniform(0.1, 0.2)
        t = np.arange(int(long * RATE)) / RATE
        x = stretch(dice, loop, long, dice.uniform(0.7, 1.25)) * np.minimum(t / 0.004, 1) * np.exp(-t / dice.uniform(0.03, 0.06))
        lay(out, dulled(x, dice.uniform(1100, 2600), 110) * 10 ** (dice.uniform(-9, 0) / 20), when * RATE)
    out /= np.sqrt((out * out).mean())
    # The thrum of the string and the bow's limbs: too many, and each too short, to be a tone.
    low = np.zeros(len(out))
    for when in loosed(dice, many, spread):
        t = np.arange(int(0.16 * RATE)) / RATE
        hz = 150 * 2 ** dice.uniform(-0.7, 0.9)
        lay(low, shaped(dice, len(t), hz * 0.8, hz * 1.25, 2) * np.minimum(t / 0.003, 1) * np.exp(-t / dice.uniform(0.02, 0.045)) * 10 ** (dice.uniform(-10, 0) / 20), when * RATE)
    low /= np.sqrt((low * low).mean())
    return done(out + 0.7 * low)


def flight(dice, many, seconds):
    spread = min(0.8, 0.35 * seconds)
    flies, out = seconds - spread, np.zeros(int((seconds + 0.1) * RATE))
    for when in loosed(dice, many, spread):
        long = flies * dice.uniform(0.92, 1.05)
        t = np.arange(int(long * RATE)) / RATE
        # It goes by at a third to two thirds of its way, some near, the most far off: how near sets how short its rush is and how fast its pitch falls.
        passes, near = long * dice.uniform(0.34, 0.62), flies * 0.11 * 2 ** dice.normal(0, 0.7)
        way = (t - passes) / near
        far = np.sqrt(1 + way * way)
        pitch = 2 ** (-0.62 * way / far - 0.12 * (t - passes) / flies)
        hz = 1500 * 2 ** dice.normal(0, 0.55)
        air = shaped(dice, int(long * RATE * 1.7), hz * 0.62, hz * 1.5, 1.6)
        x = np.interp(np.cumsum(pitch), np.arange(len(air)), air)
        # It shivers as it flies.
        x *= 1 + 0.35 * np.interp(t * dice.uniform(22, 45), np.arange(400), dice.standard_normal(400))
        x *= (1 / far) ** 1.35 * near ** -0.35 * np.minimum(t / 0.12, 1) * np.minimum((long - t) / 0.06, 1)
        lay(out, x, when * RATE)
    return done(out, 0.15)


def falls(dice, spades, wood, many):
    spread = dice.uniform(0.6, 0.9) if many < 40 else dice.uniform(0.85, 1.25)
    out = np.zeros(int((spread + 0.35) * RATE))
    for k, when in enumerate(dice.beta(1.6, 2.4, many) * spread):
        t = np.arange(int(0.2 * RATE)) / RATE
        hz, dies = 190 * 2 ** dice.normal(0, 0.4), dice.uniform(0.025, 0.055)
        x = shaped(dice, len(t), hz * 0.6, hz * 1.6, 2) * np.minimum(t / 0.006, 1) * np.exp(-t / dies)
        x += 0.09 * shaped(dice, len(t), 600, 1800, 2) * np.minimum(t / 0.004, 1) * np.exp(-t / 0.012)
        if k % 3 == 0:
            y = stretch(dice, spades, 0.2, dice.uniform(0.8, 1.2)) * np.minimum(t / 0.006, 1) * np.exp(-t / 0.04)
            x += 0.6 * dulled(y / (np.sqrt((y * y).mean()) + 1e-6), 600, 90)
        if k % 9 == 4:
            y = stretch(dice, wood, 0.2, dice.uniform(0.6, 0.85)) * np.minimum(t / 0.002, 1) * np.exp(-t / 0.03)
            x += 0.35 * dulled(y / (np.sqrt((y * y).mean()) + 1e-6), 900, 120)
        lay(out, x * 10 ** (dice.uniform(-14, 0) / 20), when * RATE)
    return done(out)


def volleys(loops):
    """The takes: what each is, and its samples."""
    dice = np.random.default_rng(1415)
    takes = []
    def add(voice, near, x):
        takes.append(({"voice": voice, "loop": False, "near": near, "eras": AGES, "from": "volley"}, x))
    for near, many, count in ((60, 14, 9), (150, 80, 12)):
        for _ in range(count):
            add("strings", near, strings(dice, loops["strings"][0], many))
        for _ in range(count):
            add("patter", near, falls(dice, loops["digging"][0], loops["patter"][0], max(many * 2 // 3, 12)))
        for seconds in FLIGHTS:
            for _ in range(2 if near == 60 else 4):
                add("hiss", near, flight(dice, many, seconds * dice.uniform(0.93, 1.07)))
    return takes


def rewrite(source, out):
    listing, pcm = json.loads((source / "bank.json").read_text()), np.fromfile(source / "bank.pcm", "<i2")
    cut = lambda t: pcm[t["first"]:t["first"] + t["frames"]]
    old = [t for t in listing["takes"] if t.get("from") != "volley"]
    loops = {}
    for t in old:
        if t.get("loop"):
            loops.setdefault(t["voice"], []).append(cut(t) / 32768)
    for voice in ("strings", "patter", "digging"):
        if voice not in loops:
            raise SystemExit(f"no volleys: the bank in {source} has no loop of {voice} to make them of")
    entries, sounds, first = [], [], 0
    for t, x in [(t, cut(t)) for t in old] + volleys(loops):
        entries.append({**t, "first": first, "frames": len(x)})
        sounds.append(x)
        first += len(x)
    out.mkdir(parents=True, exist_ok=True)
    np.concatenate(sounds).tofile(out / "bank.pcm")
    lines = ",\n  ".join(json.dumps(t, ensure_ascii=False) for t in entries)
    (out / "bank.json").write_text(f'{{"rate": {RATE}, "takes": [\n  {lines}\n]}}\n')
    new = [(t, x) for t, x in zip(entries, sounds) if t.get("from") == "volley"]
    print(f"{len(new)} takes of volleys, {sum(len(x) for _, x in new) / RATE:.0f} s; {len(entries)} takes, {first * 2 / 1e6:.0f} MB in {out}")
    return new


def main():
    a = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    a.add_argument("bank", type=Path)
    a.add_argument("out", type=Path, nargs="?", default=Path(__file__).resolve().parents[2] / "build/sounds")
    a.add_argument("--only", type=Path, help="a folder to write each of the volleys' takes to as a wav, to listen to")
    a = a.parse_args()
    new = rewrite(a.bank, a.out)
    if a.only:
        a.only.mkdir(parents=True, exist_ok=True)
        for k, (t, x) in enumerate(new):
            with wave.open(str(a.only / f"{t['voice']}-{t['near']}-{k:02}.wav"), "wb") as w:
                w.setparams((1, 2, RATE, len(x), "NONE", ""))
                w.writeframes(x.tobytes())


if __name__ == "__main__":
    main()
