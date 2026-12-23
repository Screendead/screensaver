#!/usr/bin/env python3
"""Checks an operator's path (the .path file `clip` writes beside its video): operator_check.py <a.path>...

Every tick is held to limits on how the picture itself moves, whatever the scale: the speed of its fastest corner, and how
fast that corner's velocity changes. Prints the shots with the time each was held."""
import math, sys

SPEED, CHANGE = 0.16, 0.07      # picture widths a second, and widths a second squared
ASPECT, HZ = 0.6458, 60


def check(path):
    rows, shots = [], []
    for line in open(path):
        w = line.split()
        if w[0] == '#':
            shots.append((int(w[1]), w[2], float(w[3])))
        else:
            rows.append((int(w[0]), *map(float, w[1:4])))
    # Pan (x, y) and zoom of each tick, as fractions of the picture's width.
    v = [((b[1] - a[1]) / a[3] * HZ, (b[2] - a[2]) / a[3] * HZ, math.log(b[3] / a[3]) * HZ) for a, b in zip(rows, rows[1:])]
    corner = lambda x, y, z: math.hypot(abs(x) + abs(z) / 2, abs(y) + abs(z) / 2 * ASPECT)
    speed = [corner(*p) for p in v]
    change = [corner(*((q - p) * HZ for p, q in zip(a, b))) for a, b in zip(v, v[1:])]
    spans = [r[3] for r in rows]
    fast, sharp = sum(s > SPEED for s in speed), sum(c > CHANGE for c in change)
    print(f'{path}: {len(rows) / HZ:.0f} s, {len(shots)} shots, spans {min(spans):.0f}-{max(spans):.0f}')
    print(f'  fastest corner {max(speed):.3f} widths/s (limit {SPEED}), sharpest change {max(change):.3f} widths/s2 (limit {CHANGE});'
          f' ticks over: {fast} and {sharp}')
    print(f'  still (under 0.02 widths/s) {100 * sum(s < 0.02 for s in speed) / len(speed):.0f}% of the time')
    for (n, kind, span), end in zip(shots, [s[0] for s in shots[1:]] + [rows[-1][0]]):
        print(f'  {n / HZ:7.1f} s  {kind:<9} span {span:4.0f}  until the next move {(end - n) / HZ:5.1f} s')
    return fast + sharp == 0


sys.exit(0 if all([check(p) for p in sys.argv[1:]]) else 1)
