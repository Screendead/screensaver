// The sea of a naval battle, and the land about it. Its waves are those a steady wind raises, each going at the speed of its length.

// FleetChart.Water. long: from crest to crest, in units; cells: of the net of depths.
struct FleetWater { float2 size, wind; float clock, long_; float2 cells; float metre; uint era; float2 over; };
constant uint SEA_NET = 256;

// What each wave has come to by now: in xy the slope across and up, as one number each of a pair; in zw the height, and how sharp the crest is.
kernel void fleetWaves(texture2d<float> first [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant float4& wave [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    const float2 k = float2(int2(id) - int2(id.x < SEA_NET / 2 ? 0 : SEA_NET, id.y < SEA_NET / 2 ? 0 : SEA_NET)) * 6.2831853 / wave.x;
    const float4 h0 = first.read(id);
    const float turn = sqrt(wave.z * length(k)) * wave.y, c = cos(turn), s = sin(turn);
    const float2 h = float2(h0.x * c - h0.y * s, h0.x * s + h0.y * c) + float2(h0.z * c + h0.w * s, h0.w * c - h0.z * s);
    out.write(float4(k.x * float2(-h.y, h.x) - k.y * h, h + length(k) * float2(-h.y, h.x)), id);
}
// All waves of a line added up, by halves of halves.
kernel void fleetFold(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant uint& down [[buffer(0)]], uint line [[thread_position_in_grid]]) {
    float4 one[SEA_NET], two[SEA_NET];
    thread float4* a = one;
    thread float4* b = two;
    for (uint i = 0; i < SEA_NET; i++) a[i] = in.read(down ? uint2(line, i) : uint2(i, line));
    for (uint n = SEA_NET, s = 1; n > 1; n /= 2, s *= 2) {
        const uint m = n / 2;
        for (uint p = 0; p < m; p++) {
            const float t = 6.2831853 * p / n, c = cos(t), d = sin(t);
            for (uint q = 0; q < s; q++) {
                const float4 x = a[q + s * p], y = a[q + s * (p + m)], z = x - y;
                b[q + s * 2 * p] = x + y;
                b[q + s * (2 * p + 1)] = float4(z.x * c - z.y * d, z.x * d + z.y * c, z.z * c - z.w * d, z.z * d + z.w * c);
            }
        }
        thread float4* const t = a; a = b; b = t;
    }
    for (uint i = 0; i < SEA_NET; i++) out.write(a[i], down ? uint2(line, i) : uint2(i, line));
}

constexpr sampler fleetNet(filter::linear, mip_filter::linear, address::repeat);
// The sea's surface at a place: its slope, its height, how sharp its crest. Three nets that do not repeat together.
static inline float4 fleetSwell(texture2d<float> coarse, texture2d<float> fine, float2 at, constant FleetWater& w) {
    const float2 t = float2(0.8829, 0.4695), q = float2(dot(at, t), dot(at, float2(-t.y, t.x)));
    const float4 a = coarse.sample(fleetNet, at / (w.long_ * 9)), b = coarse.sample(fleetNet, q / (w.long_ * 14.3) + 0.37), c = fine.sample(fleetNet, at / (w.long_ * 2.9));
    return float4(a.xy * 0.8 + float2(b.x * t.x - b.y * t.y, b.x * t.y + b.y * t.x) * 0.55 + c.xy * 0.55, a.z + b.z * 1.4, a.w + 0.5 * b.w + 0.4 * c.w);
}
static inline float fleetNoise(float2 p, uint seed, int octaves) {
    float sum = 0, a = 0.5;
    for (int i = 0; i < octaves; i++) { sum += a * lattice(p, seed + i); p = float2(p.x * 1.6 + p.y * 1.2, p.y * 1.6 - p.x * 1.2) + 17.3; a *= 0.5; }
    return sum;
}

fragment float4 fleetSeaFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]], constant FleetWater& w [[buffer(1)]], constant float4* inks [[buffer(2)]],
                                 texture2d<float> depths [[texture(0)]], texture2d<float> coarse [[texture(1)]], texture2d<float> fine [[texture(2)]]) {
    const float2 at = v.center + (in.at.xy / v.out - 0.5) * v.span;
    const float px = pixelsPerUnit(v);
    const float3 bed = slopeAt(depths, at, w.size);
    const float deep = bed.x, steep = max(length(bed.yz), 1e-5), shore = deep / steep * px;
    if (v.optic == STRATEGIC) {
        // A chart: the shore, lines of equal depth that thin out to the deep, and the land by its heights.
        float3 c = 0;
        if (deep > 0) {
            const float level = deep / 0.14, k = round(level), off = (level - k) * 0.14 / steep * px;
            if (k == 1 || k == 2 || k == 4) c = float3(0.012, 0.10, 0.23) * inked(off, v.line * (k == 1 ? 0.26 : 0.16)) * (k == 1 ? 1.2 : k == 2 ? 0.8 : 0.5) * smoothstep(0.0002, 0.0012, steep) * smoothstep(1.0, 2.6, 0.14 / steep * px / v.line);
            // The shallows are stippled, as they are on every chart.
            const float2 cell = float2(6.5), g = at / cell + float2(0, 0), id = floor(g);
            const float3 u = rand3(uint3(uint2(int2(id) + 512), 61));
            const float2 dot_ = (id + 0.2 + 0.6 * u.xy) * cell;
            c += float3(0.03, 0.22, 0.30) * saturate(0.34 * v.line + 0.5 - distance(at, dot_) * px) * smoothstep(0.16, 0.04, deep) * step(0.004, deep) * 0.9;
            // The swell goes by as rows of grains that light up as each crest passes under them.
            const float2 net = float2(9.5), n = floor(at / net);
            const float3 r = rand3(uint3(uint2(int2(n) + 512), 62));
            const float2 grain = (n + 0.15 + 0.7 * r.xy) * net;
            const float4 sea = fleetSwell(coarse, fine, grain, w);
            const float crest = smoothstep(0.15, 1.6, sea.z / (w.long_ * 0.022)) * smoothstep(0.05, 0.3, deep);
            c += mix(float3(0.02, 0.10, 0.24), float3(0.05, 0.26, 0.40), r.z) * crest * saturate(0.36 * v.line + 0.5 - distance(at, grain) * px);
        } else {
            const float high = -deep, level = high / 0.13, k = round(level), off = (level - k) * 0.13 / steep * px;
            const float facing = dot(-bed.yz / steep, SUNWARD * -1);
            c = mix(float3(0.17, 0.10, 0.035), float3(0.30, 0.20, 0.10), saturate(high)) * inked(off, v.line * 0.17) * mix(0.35, 1.25, smoothstep(-0.7, 0.8, facing)) * step(0.5, k) * smoothstep(1.0, 2.6, 0.13 / steep * px / v.line);
        }
        c = max(c, float3(0.34, 0.42, 0.40) * inked(shore, 0.42 * v.line));
        c = max(c, float3(0.10, 0.16, 0.17) * inked(shore - 3.2 * v.line, 0.16 * v.line) * step(0.0, deep));
        // Degrees, as small crosses.
        const float2 deg = (fract(at / 216 + 0.5) - 0.5) * 216, ad = abs(deg);
        const float cross_ = max(inked(deg.x * px, 0.16 * v.line) * step(ad.y, 4.0), inked(deg.y * px, 0.16 * v.line) * step(ad.x, 4.0));
        c = max(c, float3(0.10, 0.13, 0.17) * cross_);
        return float4(c, 1);
    }

    const float2 uv = (at - w.size / 2) / w.size.x;
    const float el = max(v.sun, 0.03);
    const float3 sunFrom = normalize(float3(-SUNWARD * sqrt(1 - min(el * el, 0.98)), el));
    const float3 light = daylight(v, saturate(v.sun));
    // Land.
    const float high = -deep;
    const float grit = deep < 0.4 ? fleetNoise(at / 5.5, 311, 3) : 0.5;
    float3 land = 0;
    float warm = 0.30;
    if (deep < 0.02) {
        const float rough = fleetNoise(at / 38, 301, 4);
        const float2 lean = -bed.yz * 26 + (float2(fleetNoise(at / 13 + float2(0.35, 0), 321, 3), fleetNoise(at / 13 + float2(0, 0.35), 321, 3)) - fleetNoise(at / 13, 321, 3)) * 3.4 * smoothstep(0.03, 0.2, high);
        const float3 n = normalize(float3(-lean, 1));
        const float scrub = smoothstep(0.40, 0.56, fleetNoise(at / 21, 331, 4) - 0.25 * smoothstep(0.5, 1.4, high));
        const float3 sand = mix(float3(0.42, 0.34, 0.22), float3(0.52, 0.44, 0.31), grit), earth = mix(float3(0.21, 0.165, 0.10), float3(0.30, 0.25, 0.165), rough), green = mix(float3(0.045, 0.065, 0.025), float3(0.10, 0.115, 0.045), grit);
        const float3 rock = mix(float3(0.24, 0.22, 0.20), float3(0.36, 0.34, 0.31), grit);
        land = mix(sand, mix(earth, green, scrub), smoothstep(0.03, 0.10, high + 0.05 * (rough - 0.5)));
        land = mix(land, rock, smoothstep(0.8, 1.5, length(lean)) * smoothstep(0.05, 0.15, high) * 0.7);
        // Crowns of single trees, each with its shadow.
        const float2 cell = float2(5.2), id = floor(at / cell);
        const float3 u = rand3(uint3(uint2(int2(id) + 700), 63));
        const float2 tree = (id + 0.25 + 0.5 * u.xy) * cell;
        const float r = (0.9 + 1.3 * u.z) * step(0.35, u.z) * smoothstep(0.10, 0.17, high) * step(u.x, scrub * 0.9 + 0.1);
        const float shade = saturate((r - distance(at, tree + shadowOf(v) * r * 0.8)) * px + 0.5);
        land *= 1 - 0.55 * shade;
        land = mix(land, float3(0.035, 0.055, 0.02) * (0.7 + 0.9 * saturate(dot(at - tree, -SUNWARD) / max(r, 0.1) * 0.5 + 0.5)), saturate((r - distance(at, tree)) * px + 0.5));
        land *= daylight(v, saturate(dot(n, sunFrom))) * 1.05;
        warm = 0.25 + 0.05 * scrub + 0.05 * grit + 0.12 * saturate(dot(n, sunFrom)) - 0.04 * saturate((r - distance(at, tree)) * px + 0.5);
    }
    if (deep <= 0) return float4(seen(v, 0, land * mix(0.62, 1.0, smoothstep(0.0, 0.02, high)), warm), 1);

    // Water. Wind lies on it in patches; where it does the sea is dark and rough.
    const float2 blow = normalize(w.wind), along = float2(dot(at, blow), dot(at, float2(-blow.y, blow.x)));
    const float gust = smoothstep(0.32, 0.68, fleetNoise(float2(along.x / 210 - v.time * 0.035, along.y / 120), 341, 3));
    const float4 sea = fleetSwell(coarse, fine, at, w);
    // Short waves are lost in the lee and near the shore, where they turn to run in.
    const float open = smoothstep(0.0, 0.22, deep) * 0.75 + 0.25;
    const float2 slope = sea.xy * open * mix(0.62, 1.15, gust);
    if (v.optic == THERMAL) {
        const float face = dot(slope, float2(0.5, 0.86));
        return float4(heatOf(0.055 + 0.05 * smoothstep(0.35, 0.0, deep) + face * 0.075 + 0.012 * gust + 0.05 * smoothstep(0.02, 0.0, deep)), 1);
    }
    // What the light brings back from below: green and pale over sand, blue from the deep.
    const float fathoms = deep * deep * 10 + deep * 3.4;
    const float3 lost = exp(-fathoms * float3(2.3, 0.52, 0.46));
    const float weed = deep < 0.7 ? smoothstep(0.42, 0.62, fleetNoise(at / 30, 351, 4)) : 0;
    const float3 floor_ = mix(float3(0.46, 0.42, 0.30), float3(0.10, 0.12, 0.07), weed * smoothstep(0.02, 0.10, deep) * 0.75) * (0.85 + 0.3 * grit);
    float3 c = floor_ * lost * 0.72 + float3(0.006, 0.034, 0.058) * (1 - lost) * (1.0 + 0.25 * (lattice(at / 170, 361) - 0.5));
    // Ripples focus the sun on a shallow floor.
    c *= 1 + 0.9 * (sea.w / 0.35) * smoothstep(0.25, 0.03, deep) * 0.35;
    const float3 toSun = sunFrom;
    c *= light * (1 + 1.5 * dot(slope, -toSun.xy)) * mix(1.06, 0.92, gust);
    // The sky in it, and the sun: broken into glitter wherever a face is turned just so, most where the eye looks towards him.
    const float3 eye = normalize(float3(-uv * 0.85, 1)), n = normalize(float3(-slope * 1.25, 1));
    const float graze = pow(1 - saturate(dot(n, eye)), 5.0);
    const float3 sky = mix(float3(0.02, 0.03, 0.06), float3(0.42, 0.58, 0.80), smoothstep(-0.05, 0.4, v.sun));
    c += sky * (0.020 + 0.98 * graze) * (0.9 + 1.6 * dot(slope, float2(-0.6, -0.8)));
    const float3 halfway = normalize(toSun + eye);
    const float2 want = -halfway.xy / halfway.z, ripple = fine.sample(fleetNet, at / (w.long_ * 0.61)).xy, off = want + slope * 1.1 + ripple * 1.3;
    const float spread = mix(0.010, 0.020, gust), glint = exp(-dot(off, off) / spread) / spread;
    // The small waves nobody can see one by one lie as a sheen over the half of it that is nearer the sun.
    c += mix(float3(1.0, 0.55, 0.28), float3(0.75, 0.88, 1.0), smoothstep(0.1, 0.5, v.sun)) * smoothstep(-0.01, 0.2, v.sun) * exp(-dot(want, want) / 0.11) * (0.55 + 0.75 * gust) * (1 + 2.2 * dot(slope, float2(-0.6, -0.8))) * 0.34 * open;
    c += mix(float3(1.0, 0.55, 0.28), float3(0.92, 0.97, 1.0), smoothstep(0.1, 0.5, v.sun)) * smoothstep(-0.01, 0.2, v.sun) * min(glint, 40.0) * 0.0045;
    // Crests that break where the wind is strong, and the surf.
    float foam = smoothstep(1.15, 1.7, sea.w / 0.34 * (0.25 + 0.95 * gust)) * open * 0.75;
    if (foam > 0) foam *= smoothstep(0.40, 0.60, fleetNoise(at / max(w.long_ * 0.075, 0.8), 371, 3));
    if (deep < 0.085) {
        const float run = deep * 46 + 0.8 * fleetNoise(at / 26, 381, 3), beat = fract(run + v.time * 0.09), wash = smoothstep(0.75, 1.0, beat) * smoothstep(0.085, 0.012, deep) + smoothstep(0.012, 0.0, deep) * 0.9;
        foam = saturate(foam + wash * smoothstep(0.30, 0.52, fleetNoise(at / 4.2, 391, 3)));
    }
    c = mix(c, float3(0.86, 0.90, 0.92) * light, max(foam * 0.85, 0.0));
    return float4(mix(c, land, smoothstep(0.012, 0.0, deep) * 0.6), 1);
}

// Light over all of it as it comes and goes.
fragment float4 fleetVeilFragment(Whole in [[stage_in]], constant Look& v [[buffer(0)]]) {
    return smoothstep(0.0, 1.0, v.dawn) * (1 - smoothstep(0.1, 1.0, v.dusk));
}
