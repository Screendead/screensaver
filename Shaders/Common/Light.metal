// Light as the screen can show it: as it is up to nearly white, and beyond that pressed into what room the screen has above white,
// its hue kept. What will not fit turns towards white instead.
constant float BRIGHTEST = 4;
static inline float3 shown(float3 c, float room) {
    const float most = max(c.r, max(c.g, c.b)), knee = 0.8;
    if (most <= knee) return c;
    const float x = (min(most, BRIGHTEST) - knee) / (room - knee), X = (BRIGHTEST - knee) / (room - knee);
    const float to = knee + (room - knee) * x * (1 + x / (X * X)) / (1 + x);
    return mix(c * to / most, to, 0.6 * smoothstep(1.6, BRIGHTEST, most) * (1 - to / most));
}

// A flat round point `radius` pixels wide either side, solid, so it hides what it lies on and nothing mixes; one too small for the
// pixels is thinner instead, or it would wink as it crossed them.
struct Speck { float4 at [[position]]; float box [[point_size]]; float radius [[flat]]; float4 ink [[flat]]; };
// `ndc`: where it is on the target. No radius, no speck.
static inline Speck speckAt(float2 ndc, float radius, float3 ink) {
    const float drawn = max(radius, 0.8);
    return { float4(ndc, radius > 0 ? 0 : -9, 1), 2 * drawn + 2, drawn, float4(ink, pow(radius / drawn, 2)) };
}
fragment float4 speckFragment(Speck in [[stage_in]], float2 p [[point_coord]]) {
    const float a = in.ink.a * saturate(in.radius + 0.5 - length(p - 0.5) * (2 * in.radius + 2));
    return float4(in.ink.rgb * a, a);
}
