#!/usr/bin/env python3
"""A bank with the takes left out that Jack has heard and turned down, and their like: tools/sound/sift.py <bank folder> <out folder>

The samples stay where they are: the new folder's bank.pcm is a link to the old one, and its bank.json lists fewer takes. What is left out: takes that are
thin, clicky or far (a musket from 50 m or more, a volley from 60 m, a machine gun from 100 m), the sources he named, and beside the Browning no other
machine gun of its wars. For as long as the bank itself still holds them; once whoever cuts it leaves them out, this leaves out nothing.
"""
import json, os, sys

source, out = sys.argv[1], sys.argv[2]
bank = json.load(open(os.path.join(source, "bank.json")))

def turned_down(t):
    voice, near, origin, wars = t["voice"], t.get("near", 3), t.get("from", ""), set(t.get("eras") or [])
    if voice == "musket":
        return near >= 50 or "Close - MS Decoded" in origin
    if voice == "musketry":
        return near >= 60 and not t.get("loop")
    if voice == "rattle":
        return near >= 100 or "MG 42" in origin or "warfare_t2_mg" in origin or "Warehouse" in origin or (wars & {"greatWar", "worldWar"} and "Browning" not in origin)
    if voice == "blast":
        return " and " in origin
    if voice == "bomb":
        return origin in ("Explosion 8", "BigExplosion02")
    return False

kept = [t for t in bank["takes"] if not turned_down(t)]
os.makedirs(out, exist_ok=True)
link = os.path.join(out, "bank.pcm")
if os.path.lexists(link):
    os.remove(link)
os.symlink(os.path.abspath(os.path.join(source, "bank.pcm")), link)
json.dump({"rate": bank["rate"], "takes": kept}, open(os.path.join(out, "bank.json"), "w"))
print(f"{len(kept)} of {len(bank['takes'])} takes kept")
