// The powder's record layouts for PowderTests, built against Shaders/ at test time. Never part of the app's library.
#include "Powder/Powder.metal"

#define SIZE(T) int(sizeof(T))
#define AT(T, f) int(__builtin_offsetof(T, f))

// In PowderTests.layouts' order.
kernel void probeLayouts(device int* out [[buffer(0)]]) {
    const int v[] = {
        SIZE(Blast), AT(Blast, force), SIZE(Moment), AT(Moment, draught), AT(Moment, behind), AT(Moment, out), AT(Moment, widest), AT(Moment, focal), AT(Moment, dt), AT(Moment, span), AT(Moment, fine), AT(Moment, stir),
        AT(Moment, tick), AT(Moment, turn), AT(Moment, blasts), AT(Moment, blast),
        SIZE(Ball), AT(Ball, axis), AT(Ball, drift), AT(Ball, facing), AT(Ball, aside), AT(Ball, plane), AT(Ball, jets), AT(Ball, grit), AT(Ball, gain), AT(Ball, spread), AT(Ball, lumps), AT(Ball, seed), AT(Ball, count), AT(Ball, slot),
        SIZE(Level), AT(Level, coarser), AT(Level, at), AT(Level, below), AT(Level, odd), SIZE(Look), AT(Look, headroom), AT(Look, encoded), SIZE(Ink), SIZE(Grain),
        GRID.x, GRID.y, GRID.z, int(1 / CELL),
    };
    for (uint i = 0; i < sizeof(v) / sizeof(int); i++) out[i] = v[i];
}
