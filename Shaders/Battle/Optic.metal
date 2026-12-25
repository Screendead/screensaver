// What a fight is seen through (StrataCore's Optic). Whatever is drawn says three things of itself, and the optic picks one of them:
//   ink     its light on the strategist's map: neon on black, linear, up to BRIGHTEST;
//   skin    what the sun shows of it from far above: linear colour with the light of the hour already on it, 1 for white paper at noon;
//   warmth  0 the ground on a cold night, 0.35 the ground at noon, 0.6 a living man, 1 an engine or a barrel just fired, up to BRIGHTEST for fire.
//
// How to draw a thing so that it is right in all three:
//   Its own colour is what the thing is made of (`clothOf` a side's ink for coats, paint and flags; grass 0.06, earth 0.12, stone 0.25, iron 0.05), times `daylight(v, facing)`.
//   `facing` is how squarely it looks at the sun: `flatOf(v)` for whatever lies level, `facingOf(v, slope)` for ground or a roof that rises by `slope` units a unit.
//   Its shadow is never drawn into the picture, where two that overlap would be twice as dark. It goes into the shadow pass (Layer.shade in Layer.swift): one channel, 1 where
//   no sun comes, laid with GPU.Laying.most, and the ground is darkened by it once. It reaches from the foot of the thing to `shadowOf(v)` times its height in units.
//   The camera sets its own exposure at the end (exposureOf), so that a night is dark and still seen: nobody else reckons with it.
//   Whatever is not in the field but on the map of it, a plan, a line, a word, a ring, says `marked(v, ink)` in place of `seen`: its neon, or on the photograph the same colour, muted.
constant uint STRATEGIC = 0, SATELLITE = 1, THERMAL = 2;
// White for what is hot: the cold ground is all but black, men are nearly white, and what is hotter than they are goes on into what the screen has above white.
static inline float3 heatOf(float warmth) { return float3(min(pow(max(warmth, 0.0) * 1.42, 2.4), BRIGHTEST)); }
static inline float3 seen(constant Look& v, float3 ink, float3 skin, float warmth) { return v.optic == STRATEGIC ? ink : v.optic == SATELLITE ? skin : heatOf(warmth); }

// Which way the light travels over the field, always from the upper left. By night it is the moon's.
constant float2 SUNRISE = float2(0.6, 0.8);
// For a camera a fight may have it from another side (Look.sunward).
#define SUNWARD (FED ? v.sunward : SUNRISE)
static inline float heightOf(constant Look& v) { return v.sun > -0.02 ? clamp(v.sun, 0.1, 0.98) : 0.6; }
// How far and which way the shadow falls of a thing one unit high.
static inline float2 shadowOf(constant Look& v) { const float s = heightOf(v); return SUNWARD * min(sqrt(1 - s * s) / s, 5.0); }
// How squarely what lies level, or rises by `slope`, faces the light, 0 to 1.
static inline float flatOf(constant Look& v) { return heightOf(v); }
static inline float facingOf(constant Look& v, float2 slope) { const float s = heightOf(v); return (dot(slope, SUNWARD) * sqrt(1 - s * s) + s) / sqrt(1 + dot(slope, slope)); }
// The light of the hour: what comes from the whole sky, and what the sun or the moon adds on a face square to it.
static inline float3 skylight(constant Look& v) { return mix(float3(0.006, 0.009, 0.020), FED ? float3(0.135, 0.158, 0.195) : float3(0.092, 0.114, 0.152), smoothstep(-0.12, FED ? 0.42 : 0.35, v.sun)); }
static inline float3 sunlight(constant Look& v) {
    return mix(float3(1.0, 0.42, 0.16), float3(1.0, 0.95, 0.86), smoothstep(0.0, 0.5, v.sun)) * smoothstep(-0.02, FED ? 0.15 : 0.32, v.sun) * 0.95 + float3(0.030, 0.042, 0.066) * smoothstep(-0.02, -0.16, v.sun);
}
static inline float3 daylight(constant Look& v, float facing) { return skylight(v) + sunlight(v) * max(facing, 0.0); }
static inline float exposureOf(constant Look& v) { return v.optic == SATELLITE ? 1.5 * pow(max(dot(daylight(v, flatOf(v)), float3(0.3, 0.6, 0.1)), 1e-3), -0.80) * mix(0.8, 1.0, smoothstep(-0.1, 0.15, v.sun)) : 1; }

// For what a camera has as a surface with all its light on it already: by its warmth, stone and paint that throw back more light, and what the sun is on, are the warmer.
static inline float3 felt(constant Look& v, float3 lit, float warmth) {
    const float3 grey = float3(0.3, 0.6, 0.1);
    return v.optic == SATELLITE ? lit : heatOf(warmth * (0.70 + 1.1 * saturate(dot(lit, grey) / max(dot(daylight(v, 0.6), grey), 1e-4))));
}

// How far the top of a thing `high` units high is moved from its foot in the camera's picture: away from what lies straight under it, so that it shows a side.
static inline float2 leanOf(constant Look& v, float2 at, float high) { return FED ? (at - v.center) * high / (1.8 * v.span.x) : float2(0); }

// That side, of a house: how far along the wall and up it, how squarely it faces the light, and which house it is.
struct Flank { float4 at [[position]]; float2 on; float light [[flat]]; uint own [[flat]]; };
// Plaster and stone, with windows.
static inline float3 flankOf(float2 on, float high, uint own, float px) {
    const float3 u = rand3(uint3(own, 8, 8));
    const float2 w = float2(abs(fract(on.x / 4.3) - 0.5) * 4.3, abs(fract(on.y / 7.0) - 0.5) * 7.0);
    const float pane = saturate((0.75 - w.x) * px + 0.5) * saturate((1.3 - w.y) * px + 0.5);
    return mix(mix(float3(0.26, 0.235, 0.20), float3(0.17, 0.155, 0.14), u.x) * (0.85 + 0.3 * u.y), float3(0.03), 0.8 * pane) * mix(0.75, 1.0, saturate(on.y / 4));
}

// A side's ink as dyed cloth or paint: what it reflects.
static inline float3 clothOf(float3 ink) {
    const float3 hue = ink / max(max(ink.r, max(ink.g, ink.b)), 1e-3);
    return mix(float3(dot(hue, float3(0.33))), hue, 0.80) * 0.40 + 0.012;
}
// The same as the camera sees it: wool and linen that have been out in all weathers, and still so bright that from a height a body of men has the colour of its coats.
static inline float3 coatOf(constant Look& v, float3 ink) {
    if (!FED) return clothOf(ink);
    const float3 hue = ink / max(max(ink.r, max(ink.g, ink.b)), 1e-3);
    return mix(mix(float3(dot(hue, float3(0.33))), hue, 0.72) * 0.34, float3(0.125, 0.105, 0.080), 0.20);
}
static inline float3 marked(constant Look& v, float3 ink) {
    if (v.optic == STRATEGIC) return ink;
    const float top = max(max(ink.r, max(ink.g, ink.b)), 1e-3);
    const float3 hue = ink / top;
    return mix(float3(dot(hue, float3(0.33))), hue, 0.72) * (0.30 + 0.5 * saturate(top / 3)) / exposureOf(v);
}
