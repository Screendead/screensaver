// Everything men drive, push, ride in, fly and sail, from straight above.

// One of them (Piece, in Sources/StrataCore/Battle/Craft.swift).
struct Piece { float2 at, head, aim; float lift, scale, heat, beat, harm; uint craft, side, flags; };

struct Hull { float4 at [[position]]; float2 p; float2 half_ [[flat]]; float line [[flat]]; float3 ink [[flat]]; float3 skin [[flat]]; float warmth [[flat]]; };
vertex Hull craftVertex(const device Piece* pieces [[buffer(0)]], const device Piece* before [[buffer(1)]], constant Look& v [[buffer(2)]], constant float4* inks [[buffer(3)]], constant float4& shape [[buffer(4)]],
                        uint corner [[vertex_id]], uint i [[instance_id]]) {
    Piece p = pieces[i];
    if (p.craft != as_type<uint>(shape.z) || p.scale <= 0) return { float4(0, 0, -9, 1), 0, 0, 0, 0, 0, 0 };
    const Piece b = before[i];
    if (v.part < 1 && b.craft == p.craft && b.scale > 0) { p.at = mix(b.at, p.at, v.part); p.head = normalize(mix(b.head, p.head, v.part) + 1e-5); }
    const float2 half_ = shape.xy * 0.5 * v.metre * p.scale, q = half_ * float2(corner & 1 ? 1 : -1, corner & 2 ? 1 : -1);
    return { float4(onScreen(p.at + p.head * q.x + float2(-p.head.y, p.head.x) * q.y, v), 0, 1), q, half_, v.line / pixelsPerUnit(v), inkOf(p.side, inks) * 2, daylight(v, v.sun) * 0.2, 0.3f + p.heat };
}
fragment float4 craftFragment(Hull in [[stage_in]], constant Look& v [[buffer(0)]]) {
    const float2 d = in.half_ - abs(in.p);
    return float4(seen(v, min(d.x, d.y) < in.line ? in.ink : float3(0), in.skin, in.warmth), 1);
}
