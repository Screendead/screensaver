#!/usr/bin/env python3
"""How much of its pace each arm makes good in a battle, and how far each corps comes: tells an army that marches from one that dithers.

    tools/vrgpu -- build/battle/battle play --era worldWar --armies 2 --eve 0 --secs 26 --every 1 --corps 2 > trace.txt
    tools/battle/pace.py trace.txt [unit,unit ...]      with units named, their steps second by second as well
"""
import collections, math, re, sys

frames, now = [], {}
came = collections.OrderedDict()
for line in open(sys.argv[1]):
    corps = re.match(r"\s+(\w+ \d+)( horse)?( deep)?: .* at (\d+),(\d+) .*; each (.*)$", line)
    if corps:
        came.setdefault(corps[1] + (corps[2] or ""), []).append((int(corps[4]), int(corps[5])))
        for unit in corps[6].split():
            name, at, to, lag, foe, aims, shape, going, pace = unit.split(":")
            i, arm = re.match(r"(\d+)(\w\w)", name).groups()
            now[int(i)] = dict(arm=arm, at=tuple(map(int, at.split(","))), to=tuple(map(int, to.split(","))), lag=int(lag), foe=int(foe), aims=aims == "1", shape=shape, going=int(going) / 100, pace=int(pace))
    elif "s seen, sun" in line and now:
        frames.append(now)
        now = {}

arms = collections.defaultdict(collections.Counter)
for one, two in zip(frames, frames[1:]):
    for i, u in one.items():
        if i not in two:
            continue
        sums, far, on = arms[u["arm"]], math.dist(u["at"], u["to"]), two[i]
        sums["all"] += 1
        if far < 2:
            sums["stands"] += 1
            continue
        sums["moves"] += 1
        sums["speed"] += math.dist(u["at"], on["at"]) / u["pace"]
        sums["headway"] += (far - math.dist(on["at"], u["to"])) / u["pace"]
        sums["going"] += u["going"]
        sums["mind"] += u["to"] != on["to"] and math.dist(on["at"], u["to"]) > 8
for arm, s in sorted(arms.items()):
    n = max(s["moves"], 1)
    print(f"{arm}  stands {100 * s['stands'] / s['all']:3.0f}%  otherwise {s['speed'] / n:.2f} of its pace, {s['headway'] / n:.2f} towards where it is going, over ground of {s['going'] / n:.2f}; goes elsewhere before it is there {100 * s['mind'] / n:.0f}%")
for name, at in came.items():
    print(f"{name}: {at[0]} -> {at[-1]}, {math.dist(at[0], at[-1]):.0f}")
for i in map(int, sys.argv[2].split(",") if len(sys.argv) > 2 else []):
    print(i, *(f"{f[i]['at']}>{f[i]['to']} lag {f[i]['lag']} foe {f[i]['foe']} {f[i]['shape']}" for f in frames if i in f), sep="\n  ")
