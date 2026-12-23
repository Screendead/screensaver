#!/usr/bin/env python3
"""Checks an operator's path, the .path file `culture clip` writes beside its video: operator_check.py <a.path>...

Each frame is held to limits on how the picture itself moves, whatever the scale: the speed of its fastest corner, and how
fast that corner's velocity changes. OperatorTests holds every tick to the same speed limit on a synthetic world."""
import math, sys

SPEED, CHANGE = 0.16, 0.07      # picture widths a second, and widths a second squared
ASPECT, HZ = 0.6458, 60


def corner(x, y, z):
    return math.hypot(abs(x) + abs(z) / 2, abs(y) + abs(z) / 2 * ASPECT)


def check(path):
    rows = [tuple(map(float, line.split())) for line in open(path)]
    dt = (rows[1][0] - rows[0][0]) / HZ
    # Pan (x, y) and zoom from frame to frame, as fractions of the picture's width a second.
    v = [((b[1] - a[1]) / a[3] / dt, (b[2] - a[2]) / a[3] / dt, math.log(b[3] / a[3]) / dt) for a, b in zip(rows, rows[1:])]
    speed = [corner(*p) for p in v]
    change = [corner(*((q - p) / dt for p, q in zip(a, b))) for a, b in zip(v, v[1:])]
    spans = sorted(r[3] for r in rows)
    fast, sharp = sum(s > SPEED for s in speed), sum(c > CHANGE for c in change)
    print(f'{path}: {len(rows) * dt:.0f} s, spans {spans[0]:.0f} to {spans[-1]:.0f}, half the time under {spans[len(spans) // 2]:.0f}; '
          f'still (under 0.02 widths/s) {100 * sum(s < 0.02 for s in speed) / len(speed):.0f}% of the time')
    print(f'  fastest corner {max(speed):.3f} widths/s (limit {SPEED}), sharpest change {max(change):.3f} widths/s2 (limit {CHANGE}); '
          f'frames over: {fast} and {sharp}')
    return fast + sharp == 0


sys.exit(0 if all([check(p) for p in sys.argv[1:]]) else 1)
