// The strips of light, added up: lasers a pixel for a pixel, point lights at half the size and soft lights at a quarter, since they have no
// detail finer than that.

struct Kind { uint which; float coarse; };      // coarse: the picture's pixels to one of the target's
struct Beam { float4 at [[position]]; float2 q; uint i [[flat]]; };
static inline float widthOf(device const Strip& s, float t) { return abs(s.wide + s.widens * t) + abs(s.fan + s.fans * t); }
static inline float4 placed(constant Moment& m, float2 p) { return float4(p.x / m.sheet.x * 2 - 1, 1 - p.y / m.sheet.y * 2, 0, 1); }

vertex Beam stripVertex(device const Strip* strips [[buffer(0)]], constant Moment& m [[buffer(1)]], constant Kind& k [[buffer(2)]], uint v [[vertex_id]], uint n [[instance_id]]) {
    const uint i = k.which * ROOM + n;
    device const Strip& s = strips[i];
    const float px = k.coarse / m.fine, t = v & 1 ? s.far + px : -px, wide = max(widthOf(s, 0), widthOf(s, s.far)) * (k.which == SOFT ? 1 : 0.5) + px, side = v & 2 ? wide : -wide;
    return { placed(m, s.at + s.way * t + float2(-s.way.y, s.way.x) * side), float2(t, side), i };
}
// The strips of a beam lie edge to edge, and over the width of a pixel they add up to all of it, however thin they are.
fragment float4 stripFragment(Beam b [[stage_in]], device const Strip* strips [[buffer(0)]], constant Moment& m [[buffer(1)]], constant Kind& k [[buffer(2)]]) {
    device const Strip& s = strips[b.i];
    const float px = k.coarse / m.fine, w = max(widthOf(s, clamp(b.q.x, 0.0, s.far)), 1e-4), off = abs(b.q.y);
    const float cover = k.which == SOFT ? saturate(1 - off / max(w, px)) / max(w, px) : clamp((px + w) / 2 - off, 0.0, min(px, w)) / (px * w);
    return float4(hueOf(s.hue) * s.power * exp(-max(b.q.x, 0.0) / FADES) * cover * saturate(b.q.x / px + 0.5) * saturate((s.far - b.q.x) / px + 0.5), 0);
}

struct Whole { float4 at [[position]]; float2 uv; };
vertex Whole washVertex(uint v [[vertex_id]]) { const float2 p = float2((v << 1) & 2, v & 2); return { float4(p * float2(2, -2) + float2(-1, 1), 0, 1), p }; }
constexpr sampler smooth(filter::linear, address::clamp_to_edge);
static inline float3 spread(texture2d<float> t, float2 uv) {
    const float2 e = 0.75 / float2(t.get_width(), t.get_height());
    return 0.25 * (t.sample(smooth, uv + e) + t.sample(smooth, uv - e) + t.sample(smooth, uv + e * float2(1, -1)) + t.sample(smooth, uv - e * float2(1, -1))).rgb;
}
fragment float4 washFragment(Whole w [[stage_in]], texture2d<float> points [[texture(0)]], texture2d<float> softs [[texture(1)]]) { return float4(spread(points, w.uv) + spread(softs, w.uv), 0); }
