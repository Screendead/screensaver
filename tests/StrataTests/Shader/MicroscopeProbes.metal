// The microscope's record layouts for MicroscopeTests, built against Shaders/ at test time. Never part of the app's library.
#include "Microscope/Microscope.metal"

#define SIZE(T) int(sizeof(T))
#define AT(T, f) int(__builtin_offsetof(T, f))

// In MicroscopeTests.layouts' order.
kernel void probeLayouts(device int* out [[buffer(0)]]) {
    const int v[] = {
        SIZE(View), AT(View, out), AT(View, line), AT(View, fade), AT(View, headroom), AT(View, encoded),
        SIZE(Mote), SIZE(Drift), AT(Drift, seed), AT(Drift, crowd), AT(Drift, glow),
        SIZE(Waves), AT(Waves, push), AT(Waves, time), AT(Waves, seed),
        SIZE(Trail), AT(Trail, cool), AT(Trail, ticks), AT(Trail, floor), SIZE(Light), AT(Light, toe),
        SIZE(Rules), AT(Rules, spread), AT(Rules, thinAt), AT(Rules, feed), AT(Rules, mutation), AT(Rules, sigma), AT(Rules, swirl), AT(Rules, squeeze), AT(Rules, seed),
        SIZE(Genome) / 4, AT(Genome, mind) / 4, AT(Genome, make) / 4, AT(Genome, appetite) / 4, AT(Genome, hears) / 4,
        SIZE(Rates), AT(Rates, feed), AT(Rates, zeal), AT(Rates, girth), AT(Rates, copy0), AT(Rates, crowd), AT(Rates, seed),
        SIZE(Laws), AT(Laws, touch), AT(Laws, shy), AT(Laws, mutation), AT(Laws, cool), AT(Laws, cellsX), AT(Laws, seed),
        SIZE(Ink), AT(Ink, steps), AT(Ink, strokes),
        SIZE(Molecule), SIZE(Strain) / 4, AT(Strain, badge) / 4, AT(Strain, haste) / 4, AT(Strain, bite) / 4,
        SIZE(Blur), SIZE(Bump), AT(Bump, at), AT(Bump, r), SIZE(Slip), SIZE(Spore),
    };
    for (uint i = 0; i < sizeof(v) / sizeof(int); i++) out[i] = v[i];
}
