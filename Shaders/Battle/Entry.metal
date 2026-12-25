// The going in, as only a camera sees it (Sources/Strata/Battle/Entry.swift): the ropes that hang from a helicopter and the men who come down them onto the roof, and
// the hole that was blown in a wall. The men are Troop.metal's, limb by limb.

// gait: as gaitOf has it. high: how far above the ground he is, in units, for his place in the picture. size: how many times his size, as he comes nearer the camera.
struct EntryMan { float2 at, along; packed_float3 gait; float high, size, there; uint side, seed; };
vertex Trooper entryManVertex(const device EntryMan* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant float& larger [[buffer(3)]], uint i [[vertex_id]]) {
    const EntryMan m = men[i];
    const float3 own = rand3(uint3(m.seed, 7, 3));
    const float px = pixelsPerUnit(v) * larger * m.size, reach = 4.4;
    return { float4(onScreen(m.at + leanOf(v, m.at, m.high), v), 0, 1), 2 * (reach * px + 1), reach + 1 / px, m.along, coatOf(v, inkOf(m.side, inks)) * (0.55 + 0.9 * own.x), own, 0, px, RIFLES, m.there, 0, 12, -1, float3(m.gait) };
}
vertex Shade entryShadeVertex(const device EntryMan* men [[buffer(0)]], constant Look& v [[buffer(1)]], constant float4* inks [[buffer(2)]], constant float& larger [[buffer(3)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    const EntryMan m = men[i];
    const float px = pixelsPerUnit(v), unit_ = MAN * larger, square = abs(dot(m.along, SUNWARD)), reach = 0.5 * unit_ + 0.6 / px;
    const float4 man = float4(unit_, m.gait.y, 0.02 + abs(m.gait.x) * (1 - square), mix(0.14, 0.27, square) * m.there);
    const float long_ = length(shadowOf(v)) * unit_ * (m.gait.y > 1.5 ? 0.3 : m.gait.y > 0.5 ? 1.1 : 1.76);
    const float2 on = float2(corner & 2 ? long_ + reach : -reach, corner & 1 ? reach : -reach);
    return { float4(onScreen(m.at + leanOf(v, m.at, m.high) + SUNWARD * on.x + float2(-SUNWARD.y, SUNWARD.x) * on.y, v), 0, 1), on, float2(long_, 0), px, man };
}
// On a roof nothing else gathers shadows: his is laid straight onto it.
fragment float4 entryShadeFragment(Shade in [[stage_in]]) { return float4(0, 0, 0, 0.62 * manShade(in) * step(0.01, in.man.w)); }
// A rope, and the line of its shadow where `from` says so.
fragment float4 entryRopeFragment(SpanOut in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float a = saturate((max(in.half_, 0.45 / in.px) - spanOff(in)) * in.px + 0.5) * min(1.0, in.half_ * in.px * 2.2 + 0.25);
    return float4(float3(0.05, 0.045, 0.04) * daylight(v, 0.6) * in.stands, 1) * a * (in.from > 0 ? 0.5 : 0.9);
}
// Where a charge has opened a wall: soot up the wall and over the eaves, the dark of the room behind, and what was the wall thrown out across the street.
struct EntryHole { float4 at [[position]]; float2 on; float px [[flat]]; float seed [[flat]]; float age [[flat]]; };
vertex EntryHole entryHoleVertex(const device float4* holes [[buffer(0)]], constant Look& v [[buffer(1)]], uint corner [[vertex_id]], uint i [[instance_id]]) {
    // xy: the foot of the wall there; then which way is out, as an angle, and since when.
    const float4 h = holes[i];
    const float2 out_ = float2(cos(h.z), sin(h.z)), on = float2(corner & 2 ? 26 : -7, corner & 1 ? 15 : -15);
    return { float4(onScreen(h.xy + out_ * on.x + float2(-out_.y, out_.x) * on.y, v), 0, 1), on, pixelsPerUnit(v), h.x * 0.37 + h.y * 0.11, h.w };
}
fragment float4 entryHoleFragment(EntryHole in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float2 p = in.on;
    const float far = length(p * float2(0.55, 1)), fine = frontGrain(p * 1.7 + in.seed, 131), mid = frontGrain(p * 0.45 + in.seed, 132), come = smoothstep(0.0, 0.5, in.age);
    // The fan of rubble: thick at the wall, and thrown furthest straight out.
    const float fan = smoothstep(1.0, 0.25, far / (4.5 + 5.5 * mid) + 0.25 * step(p.x, 0.0) * -p.x) * come;
    const float lump = step(0.45, fine) * fan, dust = 0.55 * smoothstep(1.0, 0.0, far / (11 + 6 * mid)) * come;
    const float gap = saturate((2.6 - abs(p.y) * (0.8 + 0.5 * mid)) * in.px + 0.5) * saturate((1.5 - abs(p.x + 1.2)) * in.px + 0.5) * come;
    const float3 day = daylight(v, flatOf(v));
    float3 c = mix(float3(0.21, 0.19, 0.165), float3(0.105, 0.075, 0.06), step(0.72, frontGrain(p * 2.9 + in.seed, 133))) * (0.6 + 0.8 * fine) * day;
    float a = max(lump * 0.95, dust * 0.5);
    c = mix(float3(0.19, 0.175, 0.155) * day * (0.8 + 0.4 * mid), c, saturate(lump * 2));
    c = mix(c, float3(0.012) * day, gap);
    return float4(c, 1) * max(a, gap);
}
