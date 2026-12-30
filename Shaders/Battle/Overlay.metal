// The map's plans and words over a camera's finished picture (Sources/Strata/Battle/Overlay.swift): beside the footage and no part of it, so no lens, grain or weather touches them.

fragment float4 overlayFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], texture2d<float> sheet [[texture(0)]]) {
    const int2 at = int2(in.at.xy), last = int2(v.out) - 1;
    const float4 c = sheet.read(uint2(at));
    // Daylight swallows a thin bright line that has nothing dark beside it.
    const int r = max(int(round(1.5 * v.line)), 1);
    float near = 0;
    for (int k = 0; k < 8; k++) {
        const int2 o = int2(k < 3 ? -1 : k < 5 ? 0 : 1, k < 3 ? k - 1 : k < 5 ? (k - 3) * 2 - 1 : k - 6) * r;
        const float4 s = sheet.read(uint2(clamp(at + o, int2(0), last)));
        near = max(near, s.a * smoothstep(0.02, 0.2, max(s.r, max(s.g, s.b))));
    }
    // What the map leaves out behind its words is only held down here. And the map's own dimmest ink would be lost on a field: here nothing is under half a white, or far over one.
    const float most = max(c.r, max(c.g, c.b)), b = most / max(c.a, 1e-3), ink = smoothstep(0.02, 0.2, b);
    const float3 hue = c.rgb / max(most, 1e-3);
    float3 light = mix(hue, float3(1), 0.12) * (0.5 + 1.0 * smoothstep(0.1, 3.0, b)) * ink * c.a;
    float a = max(c.a * mix(0.5, 1.0, ink), 0.6 * near);
    const float there = lit(v);
    light = shown(light, v.headroom) * there;
    return float4(v.encoded ? linearToSRGB(saturate(light)) : light, a * there);
}
