// The table of what each side has left (Sources/Strata/Battle/Legend.swift, whose Mark and Laid these mirror): its signs, and the sheet it is written on as it lies on the picture.

struct LegendMark { float2 at; float4 bar; float round_, light; };
struct LegendSign { float4 at [[position]]; float2 on; float4 bar [[flat]]; float round_ [[flat]]; float3 ink [[flat]]; };
vertex LegendSign legendMarkVertex(constant LegendMark* marks [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4& ink [[buffer(2)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const LegendMark m = marks[i];
    const float px = pixelsPerUnit(v), reach = max(max(m.bar.x, m.bar.y), max(m.bar.z, m.bar.w)) * px + 3;
    const float2 on = (float2(corner & 1, corner >> 1) * 2 - 1) * reach;
    return { float4(onScreen(m.at + on / px, v), 0, 1), on, select(max(m.bar * px, 0.5), float4(0), m.bar <= 0), m.round_ * px, ink.rgb * m.light };
}
fragment float4 legendMarkFragment(LegendSign in [[stage_in]]) {
    float d = inBar(in.on, in.bar.xy, min(in.round_, min(in.bar.x, in.bar.y)));
    if (in.bar.z > 0) d = min(d, inBar(in.on, in.bar.zw, 0));
    // Dark all round, as its letters have it.
    const float a = saturate(0.5 - d);
    return float4(in.ink * a, max(a, saturate(2.5 - d)));
}

struct LegendLaid { float2 corner, size; };
struct LegendSheet { float4 at [[position]]; };
vertex LegendSheet legendVertex(constant LegendLaid& laid [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]]) {
    const float2 at = laid.corner + float2(corner & 1, corner >> 1) * laid.size;
    return { float4((at / v.out - 0.5) * float2(2, -2), 0, 1) };
}
fragment float4 legendFragment(LegendSheet in [[stage_in]], constant LegendLaid& laid [[buffer(0)]], constant Look& v [[buffer(1)]], texture2d<float> sheet [[texture(0)]]) {
    const float2 on = in.at.xy - laid.corner;
    float4 c = sheet.read(uint2(on));
    // On a photograph paler, and never brighter than its white.
    if (v.optic != STRATEGIC) { const float most = max(c.r, max(c.g, c.b)); c.rgb = mix(c.rgb, float3(most), 0.5) * 0.85 / max(most, 1.0); }
    // What it lies on is a little darker, with no edge to it.
    const float2 rim = smoothstep(0.0, 0.16, on / laid.size) * smoothstep(0.0, 0.16, 1 - on / laid.size);
    c.a = max(c.a, (v.optic == STRATEGIC ? 0.55 : 0.42) * rim.x * rim.y);
    c *= v.dawn;
    const float3 light = shown(c.rgb, v.headroom);
    return float4(v.encoded ? linearToSRGB(saturate(light)) : light, c.a);
}
