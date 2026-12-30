// The glass's record layouts and its optics for GlassTests, built against Shaders/ at test time. Never part of the app's library.
#include "Glass/Glass.metal"

#define SIZE(T) int(sizeof(T))
#define AT(T, f) int(__builtin_offsetof(T, f))

// In GlassTests.layouts' order.
kernel void probeLayouts(device int* out [[buffer(0)]]) {
    const int v[] = {
        SIZE(Shard), AT(Shard, b), AT(Shard, young), AT(Shard, full), AT(Shard, gap), AT(Shard, wedge), AT(Shard, pitch), AT(Shard, along), AT(Shard, force),
        SIZE(Lamp), AT(Lamp, way), AT(Lamp, hue), AT(Lamp, share), AT(Lamp, power),
        SIZE(Moment), AT(Moment, sheet), AT(Moment, fine), AT(Moment, gain), AT(Moment, keep), AT(Moment, tick), AT(Moment, ticks), AT(Moment, lamps), AT(Moment, lamp), AT(Moment, blow),
        SIZE(Look), AT(Look, encoded), SIZE(Photon), int(PIECES), int(LIFE), PATCH, int(CLOSING * 100),
    };
    for (uint i = 0; i < sizeof(v) / sizeof(int); i++) out[i] = v[i];
}

constant Moment onePixel = { float2(1) };
// A photon's light on the only pixel there is, each of them at once.
kernel void probeDrop(device const float4* light [[buffer(0)]], device atomic_uint* ink [[buffer(1)]], uint i [[thread_position_in_grid]]) { drop(ink, onePixel, 0, light[i].rgb, 0.5); }

struct Meeting { float4 way; float gap, wedge, pitch, wet, hue, chance, order, pad; };
// What becomes of a photon that meets an upright crack, one for each meeting.
kernel void probeMeet(device const Meeting* in [[buffer(0)]], device float2* out [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    const Meeting q = in[i];
    Shard s;
    s.a = float2(0, -5); s.b = float2(0, 5); s.young = 9; s.full[0] = s.full[1] = -1;
    s.gap = q.gap; s.wedge = q.wedge; s.pitch = q.pitch; s.along = 0; s.force = 1;
    out[i] = meet(normalize(q.way.xy), q.hue, s, float2(0.5, 0.5), q.wet, float3(q.chance, q.order, 0));
}
