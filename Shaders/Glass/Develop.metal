// The picture: what has landed over the last few ticks, each pixel for itself.
struct Look { float headroom; uint encoded; };

kernel void gather(device uint2* ink [[buffer(0)]], constant Moment& m [[buffer(1)]], texture2d<float, access::read_write> sum [[texture(0)]], uint2 id [[thread_position_in_grid]]) {
    const uint i = id.y * uint(m.out.x) + id.x;
    const uint2 v = ink[i];
    ink[i] = 0;
    // Two ticks' light lands at once when they are taken together.
    const float3 fresh = float3(v.x & 0xffffu, v.x >> 16, v.y) * m.gain / m.ticks;
    // Nothing is kept of what a new texture happens to hold.
    sum.write(float4(m.keep > 0 ? mix(fresh, sum.read(id).rgb, m.keep) : fresh, 0), id);
}

static inline float3 toned(float3 c) {
    const float most = max(c.r, max(c.g, c.b)), least = min(c.r, min(c.g, c.b));
    if (most <= 0) return 0;
    // Overlapping colours keep the strongest hue, but for a beam that is truly white.
    const float pale = 1 - least / most;
    const float3 pure = pow(max(c - least * 0.9, 0.0) / (most - least * 0.9), 1.25);
    // Stray light sinks into the black, and white stray light, which would be a grey haze, sinks further.
    const float v = most * most / (most + 0.12) * mix(0.2, 1.0, max(smoothstep(0.1, 0.5, pale), smoothstep(0.35, 1.6, most)));
    return mix(c / most, pure, smoothstep(0.2, 0.55, pale)) * 4 * v / (v + 3);
}
// `out` shows the middle of the sheet at its own size: every pixel as it is, or the mean of those it stands for.
kernel void develop(texture2d<float, access::read> sum [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Look& l [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const float2 whole = float2(sum.get_width(), sum.get_height()), size = float2(out.get_width(), out.get_height());
    const float k = whole.y / size.y;
    const float2 from = float2(id) * k + float2((whole.x - size.x * k) / 2, 0);
    const int n = max(1, int(ceil(k - 0.01)));
    float3 c = 0;
    for (int j = 0; j < n * n; j++) c += toned(sum.read(uint2(clamp(from + (float2(j % n, j / n) + 0.5) * k / n, 0.0, whole - 1))).rgb);
    c = pressed(c / (n * n), l.headroom);
    out.write(float4(l.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
