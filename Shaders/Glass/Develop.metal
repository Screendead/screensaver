// The picture as a screen can show it.
struct Look { float fade, headroom; uint encoded; };

static inline float3 toned(float3 c) {
    const float most = max(c.r, max(c.g, c.b)), least = min(c.r, min(c.g, c.b));
    if (most <= 0) return 0;
    // Where colours lie over each other the strongest keeps its hue, and dim ones never come to grey; but a bright beam that is truly white stays white.
    const float pale = 1 - least / most, dim = 1 - smoothstep(0.15, 0.6, most);
    const float3 pure = pow(max(c - least * 0.75, 0.0) / (most - least * 0.75), 1.5);
    // Stray light sinks into the black.
    const float v = most * most / (most + 0.02);
    return mix(c / most, pure, max(smoothstep(0.2, 0.55, pale), dim)) * mix(1.0, 0.45 + 0.55 * smoothstep(0.0, 0.5, pale), dim) * 4 * v / (v + 3);
}
// `out` shows the middle of the sheet at its own size: every pixel as it is, or the mean of those it stands for.
kernel void develop(texture2d<float, access::read> sum [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Look& l [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const float2 whole = float2(sum.get_width(), sum.get_height()), size = float2(out.get_width(), out.get_height());
    const float k = whole.y / size.y;
    const float2 from = float2(id) * k + float2((whole.x - size.x * k) / 2, 0);
    const int n = max(1, int(ceil(k - 0.01)));
    float3 c = 0;
    for (int j = 0; j < n * n; j++) c += toned(sum.read(uint2(clamp(from + (float2(j % n, j / n) + 0.5) * k / n, 0.0, whole - 1))).rgb);
    c = pressed(c * l.fade / (n * n), l.headroom);
    out.write(float4(l.encoded ? linearToSRGB(saturate(c)) : c, 1), id);
}
