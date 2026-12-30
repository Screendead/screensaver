// The picture: what each pixel's nearest grain is painted with.
struct Ink { float4 tones[8]; };                // two ramps of four tones, linear light: in shadow, half lit, lit, burning
struct Look { float fade, headroom; uint encoded; };

kernel void wipe(device uint4* frame [[buffer(0)]], uint i [[thread_position_in_grid]]) { frame[i] = 0; }

// Light as the screen can show it: as it is up to nearly white, and beyond that pressed into what room the screen has above white. Its
// hue is kept, so on a screen with no room a flash is its own neon at its fullest, and never pales.
static inline float3 pressed(float3 c, float room) {
    const float brightest = 4, knee = 0.8, most = max(c.r, max(c.g, c.b));
    if (most <= knee) return c;
    const float x = (min(most, brightest) - knee) / (room - knee), X = (brightest - knee) / (room - knee);
    return c * (knee + (room - knee) * x * (1 + x / (X * X)) / (1 + x)) / most;
}

kernel void develop(device const uint* frame [[buffer(0)]], device const Ink* inks [[buffer(1)]], constant Look& l [[buffer(2)]], texture2d<float, access::write> out [[texture(0)]],
                    uint2 id [[thread_position_in_grid]]) {
    const uint w = frame[id.y * out.get_width() + id.x];
    float3 c = 0;
    if (w != 0) {
        const float at[5] = { 0, 0.17, 0.42, 0.72, 1 }, t = float(w & 255u) / 255;
        device const float4* tones = &inks[(w >> 9) & 127u].tones[(w >> 8 & 1u) * 4];
        const int k = t > at[3] ? 3 : t > at[2] ? 2 : t > at[1] ? 1 : 0;
        c = mix(k ? tones[k - 1].rgb : 0, tones[k].rgb, (t - at[k]) / (at[k + 1] - at[k])) * l.fade;
        c = pressed(c, l.headroom);
    }
    out.write(float4(l.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
