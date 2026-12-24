// What a fight is seen through (StrataCore's Optic). Whatever is drawn says three things of itself, and the optic picks one of them:
//   ink     its light on the strategist's map: neon on black, linear, up to BRIGHTEST;
//   skin    what the sun shows of it from far above: linear colour with the light of the hour already on it, 1 for white paper at noon;
//   warmth  0 the ground on a cold night, 0.35 the ground at noon, 0.6 a living man, 1 an engine or a barrel just fired, up to BRIGHTEST for fire.
constant uint STRATEGIC = 0, SATELLITE = 1, THERMAL = 2;
static inline float3 heatOf(float warmth) { return float3(pow(max(warmth, 0.0), 1.6)); }
static inline float3 seen(constant Look& v, float3 ink, float3 skin, float warmth) { return v.optic == STRATEGIC ? ink : v.optic == SATELLITE ? skin : heatOf(warmth); }
// Which way the light travels over the field, always from the upper left, and how far and which way the shadow falls of a thing one unit high.
constant float2 SUNWARD = float2(0.6, 0.8);
static inline float2 shadowOf(constant Look& v) { const float s = clamp(v.sun, 0.12, 0.98); return SUNWARD * min(sqrt(1 - s * s) / s, 5.0) * smoothstep(-0.02, 0.06, v.sun); }
// The light of the hour on a face that looks up, and on one turned `facing` to the sun, -1 to 1: warm and low at the day's ends, blue and faint by night.
static inline float3 daylight(constant Look& v, float facing) {
    const float up = smoothstep(-0.08, 0.35, v.sun);
    const float3 sun = mix(float3(1.0, 0.45, 0.18), float3(1.0, 0.96, 0.88), smoothstep(0.0, 0.5, v.sun)) * smoothstep(-0.02, 0.25, v.sun), sky = mix(float3(0.012, 0.018, 0.035), float3(0.16, 0.20, 0.28), up);
    return sky + sun * max(facing, 0.0) * 0.85;
}
