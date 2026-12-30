// The glass's record layouts and its optics for GlassTests, built against Shaders/ at test time. Never part of the app's library.
#include "Glass/Glass.metal"

#define SIZE(T) int(sizeof(T))
#define AT(T, f) int(__builtin_offsetof(T, f))

// In GlassTests.layouts' order.
kernel void probeLayouts(device int* out [[buffer(0)]]) {
    const int v[] = {
        SIZE(Shard), AT(Shard, b), AT(Shard, young), AT(Shard, full), AT(Shard, heading), AT(Shard, lean), AT(Shard, open), AT(Shard, gap), AT(Shard, wedge), AT(Shard, pitch), AT(Shard, along), AT(Shard, force), AT(Shard, tree),
        SIZE(Lamp), AT(Lamp, way), AT(Lamp, wide), AT(Lamp, hue), AT(Lamp, band), AT(Lamp, power), AT(Lamp, spread), AT(Lamp, kind), AT(Lamp, rays), AT(Lamp, first), AT(Lamp, hues),
        SIZE(Moment), AT(Moment, sheet), AT(Moment, fine), AT(Moment, dt), AT(Moment, lamps), AT(Moment, rays), AT(Moment, lamp),
        SIZE(Strip), SIZE(Kind), AT(Kind, coarse), SIZE(Look), AT(Look, headroom), AT(Look, encoded),
        int(PIECES), int(ROOM), BLOCK, int(CLOSING * 100), int(LASER), int(POINT), int(SOFT),
    };
    for (uint i = 0; i < sizeof(v) / sizeof(int); i++) out[i] = v[i];
}

// A ray that comes in at `angle` to an upright crack that bends, `off` units across its beam, whose rays go apart by `widens` a unit.
struct Meeting { float angle, gap, wedge, pitch, wet, hue, bend, widens, off, step; int order; float gone; };
struct Leaving { float back, passes; float mirrored[2], passed[2], widens[2], fans, pad; };
// What becomes of it, one for each meeting: how much is turned back, whether there is a way through, and which way each part leaves and how fast its strip widens.
kernel void probeMeet(device const Meeting* in [[buffer(0)]], device Leaving* out [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    const Meeting q = in[i];
    const float a = q.angle + q.widens * q.off;
    Ray r = { 0, float2(cos(a), sin(a)), 1, q.widens, 0, 0, 1, 0, q.gone };
    Face f = { float2(0, 1), float2(-1, 0), q.bend, q.gap, q.wedge, q.pitch, q.wet, standing(q.gone) };
    // The part of the crack that this ray meets is `off` across the beam away, and turned by so much.
    const float turn = M_PI_2_F + q.bend * q.off * footing(f, float2(cos(q.angle), sin(q.angle)));
    f.along = float2(cos(turn), sin(turn));
    const Ray m = mirrored(r, f);
    const bool on = passed(r, f, q.hue, q.step, q.order);
    out[i] = { turned(f, meeting(f, float2(cos(a), sin(a))).x, q.hue), on ? 1.0f : 0.0f, { m.way.x, m.way.y }, { r.way.x, r.way.y }, { m.widens, r.widens }, r.fans, 0 };
}
