// The sheet of glass, a map of which crack runs through each unit square of it, and the light in it. Its own unit is a 1117th of its height.
constant uint PIECES = 16384;               // Cracks.most
constant uint LIFE = 420;                   // ticks from one sending out of a photon to the next: Pane.life
constant float CLOSING = 0.5;               // Cracks.closing
constant int PATCH = 6;                     // units a side of the patches the light is added up in: Pane.patch

// A piece of a crack (Pane.Shard). Times are seconds since: negative, it is still to come.
struct Shard {
    packed_float2 a, b;
    float young;                            // since it broke; -1 for none
    float full[2];                          // since the melt reached either end
    float gap, wedge, pitch, along, force;  // Cracks.Piece
};
struct Lamp { float2 at; float way, wide, hue, band, share, power; };
struct Moment {
    float2 out, sheet;                      // the picture in pixels, the sheet in its units
    float fine;                             // pixels a unit
    float gain, keep;                       // of what is fresh; of what was there a tick ago
    uint tick, ticks, lamps;
    Lamp lamp[8];
    float4 blow[4];                         // where a blow fell, seconds since, and whether there was one
};
// `way` is a unit vector in two snorm16s; `mark` is the piece last met in 14 bits and the hue in 16 above them.
struct Photon { float2 at; uint way, mark; };

// 0 is red, 650 nm, and 1 violet, 410 nm; the colours between are bent towards neon.
static inline float3 hueOf(float l) {
    const float3 c[7] = { float3(1, 0, .16), float3(1, .26, 0), float3(1, .82, 0), float3(.08, 1, .1), float3(0, .85, 1), float3(.06, .16, 1), float3(.62, 0, 1) };
    const float k = saturate(l) * 6;
    const int i = min(int(k), 5);
    return mix(c[i], c[i + 1], k - i);
}
// The sound of a blow runs out through the sheet in a ring, and rings on behind its front for `tail` units. z: how strongly it is passing
// here; xy: which way is away from the front.
static inline float3 sound(constant Moment& m, float2 at, float tail) {
    float3 s = 0;
    for (int i = 0; i < 4; i++) {
        const float4 b = m.blow[i];
        if (b.w <= 0) continue;
        const float2 d = at - b.xy;
        const float r = length(d), x = r - 430 * b.z, k = (x > 0 ? exp(-x * x / 81) : exp(x / tail)) * exp(-b.z * 0.45) * smoothstep(0.0, 30.0, r);
        if (k > s.z) s = float3(d / max(r, 1e-3) * sign(x), k);
    }
    return s;
}
// Light lands on the picture as whole numbers, three of 16 bits in two words.
static inline void drop(device atomic_uint* ink, constant Moment& m, int2 p, float3 c, float dice) {
    if (any(p < 0) || any(p >= int2(m.out))) return;
    const uint3 v = uint3(c + dice);
    const uint i = (uint(p.y) * uint(m.out.x) + uint(p.x)) * 2, had = atomic_load_explicit(&ink[i], memory_order_relaxed);
    // Such a pixel is as bright as can be, and takes no more: red would run over into green. Many land at once, so it stops well short.
    if ((had & 0xffffu) >= 0x4000u || had >= 0x40000000u) return;
    atomic_fetch_add_explicit(&ink[i], v.r | v.g << 16, memory_order_relaxed);
    if (v.b) atomic_fetch_add_explicit(&ink[i + 1], v.b, memory_order_relaxed);
}
kernel void wipe(device uint4* what [[buffer(0)]], uint i [[thread_position_in_grid]]) { what[i] = 0; }
