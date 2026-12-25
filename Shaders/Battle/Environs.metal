// The land about a place under siege, and the yard within it, as a camera sees them (siegeLand, for the plate of Scape.metal): what a household and its fields leave on the
// ground in two hundred years, and an army of twenty thousand in three days. Ground.environs tells where, as pairs of numbers: 0 the place's middle; 1 the way its besieger
// lies; 2 how far its outer wall is from its middle, and its inner ward's from 3, the ward's; 4 to 7 its two gates, each with the way it looks, nothing if it has no second;
// 8 the inner gate; 9 the middle of the besieger's lines, 10 the way they look, 11 how wide and how deep they are; 12 how many stretches the outer wall has; 13 whether water
// lies before it, and half how thick it is; from 14 the two ends of each stretch.
constant uint SIEGE_ENDS = 14;

// How a place lies to the outer wall: how far outside it, less than nothing within; which stretch is nearest, how far along it and how long it is; the way it runs, and the way in.
struct SiegeLie { float off, along, long_; float2 way, in_; uint stretch; };
static SiegeLie siegeLie(float2 p, constant float2* e) {
    SiegeLie l = { 1e4, 0, 0, 0, 0, 0 };
    bool inside = false;
    for (uint i = 0; i < uint(e[12].x); i++) {
        const float2 a = e[SIEGE_ENDS + 2 * i], b = e[SIEGE_ENDS + 2 * i + 1], ab = b - a;
        const float long_ = length(ab), t = saturate(dot(p - a, ab) / (long_ * long_)), d = distance(p, a + ab * t);
        if (d < l.off) { const float2 n = float2(-ab.y, ab.x) / long_; l = SiegeLie{ d, t * long_, long_, ab / long_, dot(n, e[0] - a) > 0 ? n : -n, i }; }
        if ((a.y > p.y) != (b.y > p.y) && p.x < ab.x * (p.y - a.y) / ab.y + a.x) inside = !inside;
    }
    if (inside) l.off = -l.off;
    return l;
}
// How far a place is from a line.
static inline float offLine(float2 p, float2 a, float2 b) { const float2 ab = b - a; return distance(p, a + ab * saturate(dot(p - a, ab) / max(dot(ab, ab), 1e-6))); }
// What stands in a plot of a grid, if anything does: where a place is from its middle, and three numbers of its own.
struct SiegeLot { float2 o; float3 u; };
static inline SiegeLot siegeLot(float2 q, float2 apart, float stray, uint seed) {
    const float2 g = floor(q / apart);
    const float3 u = rand3(uint3(uint(int(g.x) + 8192), uint(int(g.y) + 8192), seed));
    return { q - (g + 0.5 + stray * (u.xy - 0.5)) * apart, u };
}
// How much of a pixel a box fills; and for how much of its way a box that is moved by `c` lies over a place, which is its shadow if `c` is where its top's falls.
static inline float boxOver(float2 o, float2 half_, float px) { const float2 d = (half_ - abs(o)) * px + 0.5; return saturate(d.x) * saturate(d.y); }
static inline float sweptOver(float2 o, float2 c, float2 half_) {
    float lo = 0, hi = 1;
    for (int k = 0; k < 2; k++) {
        if (abs(c[k]) > 1e-4) { const float a = (o[k] - half_[k]) / c[k], b = (o[k] + half_[k]) / c[k]; lo = max(lo, min(a, b)); hi = min(hi, max(a, b)); } else if (abs(o[k]) > half_[k]) return 0;
    }
    return max(hi - lo, 0.0);
}
static inline float boxShade(float2 o, float2 half_, float2 c, float px) { return saturate(sweptOver(o, c, half_) * length(c) * px); }

// What the land is made of there (from Scape.metal's Country).
struct SiegeEarth { float3 soil, sand, dry, lush, leaf; float turn; bool arid; };

// `open`: how far the ground is neither wood nor water nor steep; `wild`: nobody farms it already; `hollow`: how much higher it lies than the ground about it, in units. What it changes: what the ground reflects, how much of the sun is kept off
// it, which way it slopes where something stands on it, and how rough it is.
static void siegeLand(float2 at, constant float2* e, SiegeEarth g, constant Look& v, float open, float wild, float hollow, thread float3& skin, thread float& shade, thread float2& slope, thread float2& lumps) {
    const float2 hold = e[0], out_ = e[1], side = float2(-out_.y, out_.x), c1 = shadowOf(v);
    const float reach = e[2].x, px = pixelsPerUnit(v), thick = e[13].y, far = distance(at, hold);
    const float fine = lattice(at / 0.9, 331), mid = lattice(at / 6, 332), broad = lattice(at / 47, 333), grey = dot(skin, float3(0.3, 0.6, 0.1));
    SiegeLie l = { 1e4, 0, 0, 0, 0, 0 };
    if (far < reach * 1.3 + 220) l = siegeLie(at, e);
    // Earth that feet and wheels have laid bare: paler than the ground where it is dry, browner where it is not.
    const float3 bare = g.arid ? mix(float3(grey), skin, 0.92) * 1.22 : mix(g.soil * 1.05, g.sand * 0.8, 0.35 + 0.3 * broad);
    const float3 thatch = float3(0.235, 0.20, 0.14), shingle = float3(0.14, 0.128, 0.112), canvas = float3(0.40, 0.375, 0.32), wood = float3(0.115, 0.092, 0.07), straw = float3(0.36, 0.30, 0.165);
    float worn = 0, road = 0;
    float4 thing = 0;                   // what stands there, and how much of the pixel is its
    float2 tilt = 0;

    // The besieger's lines: along the way they look, and across.
    const float2 cf = e[10], ct = float2(-cf.y, cf.x), camp = float2(dot(at - e[9], cf), dot(at - e[9], ct));
    const float cw = e[11].x * 0.5, lain = smoothstep(cw + 30, cw - 25, abs(camp.y) + 50 * (broad - 0.5)) * smoothstep(-250.0, -190.0, camp.x + 30 * (broad - 0.5)) * smoothstep(120.0, 50.0, camp.x + 50 * (broad - 0.5));
    if (l.off > thick) {
        // The fields of the place: furlongs of long strips, each tilled by another hand, stubble beside fallow beside what is still green.
        if (l.off > 44 && wild > 0.5) {
            const float turn = g.turn + 0.6, cs = cos(turn), sn = sin(turn);
            const float2 w = at + 46 * (float2(lattice(at / 260, 341), lattice(at / 260, 342)) - 0.5), q = float2(w.x * cs + w.y * sn, w.y * cs - w.x * sn);
            const float2 size = float2(196, 124), cell = floor(q / size), in_ = q - cell * size;
            const float3 u = rand3(uint3(uint(int(cell.x) + 8192), uint(int(cell.y) + 8192), 343));
            if (u.x < (g.arid ? 0.34 : 0.66) * smoothstep(reach + 620, reach + 140, far) + 0.04) {
                const float wide = 8 + 8 * u.z, s = u.y < 0.5 ? in_.x : in_.y, k = floor(s / wide), edge = min(min(in_.x, size.x - in_.x), min(in_.y, size.y - in_.y));
                const float3 w3 = rand3(uint3(uint(int(k) + 512), uint(int(cell.x) * 31 + int(cell.y) + 8192), 344));
                const float3 crop = w3.x < 0.36 ? (g.arid ? skin * float3(1.14, 1.10, 0.98) : straw * 0.62) : w3.x < 0.62 ? (g.arid ? skin * float3(0.80, 0.76, 0.72) : g.soil * 0.95)
                                  : w3.x < 0.86 ? mix(g.dry, g.lush, g.arid ? 0.4 : 0.7) * (g.arid ? 0.8 : 1.0) : mix(g.lush, float3(0.060, 0.085, 0.036), 0.6) * (g.arid ? 1.25 : 1.0);
                const float on = smoothstep(1.0, 3.5, edge + 4 * (mid - 0.5)) * open;
                skin = mix(skin, crop * (0.86 + 0.28 * w3.y + 0.30 * (mid - 0.5) + 0.30 * (fine - 0.5)), 0.86 * on);
                skin *= 1 - 0.20 * smoothstep(0.9, 0.2, (0.5 - abs(fract(s / wide) - 0.5)) * wide) * on;
            }
        }
        for (uint k = 0; k < 2; k++) {
            const float2 gate = e[4 + 2 * k], f = e[5 + 2 * k], t = float2(-f.y, f.x), r = at - gate;
            if (dot(f, f) < 0.5) continue;
            const float s = dot(r, f), y = dot(r, t);
            if (s > thick) {
                // The road to the gate comes from somewhere, as the land lets it, and a lane leaves it for the fields.
                const float bend = 80 * (lattice(float2(s / 230, 3.7 * k), 351) - lattice(float2(0, 3.7 * k), 351)) * smoothstep(40.0, 220.0, s) + 10 * (lattice(float2(s / 37, k), 352) - 0.5) * smoothstep(40.0, 100.0, s);
                const float wide = 2.1 + 1.2 * lattice(float2(s / 23, k), 353), fork = 150 + 70 * k;
                road = max(road, smoothstep(wide + 0.8, wide - 0.2, abs(y - bend) + 1.2 * (mid - 0.5)));
                if (s > fork) road = max(road, 0.8 * smoothstep(2.0, 1.0, abs(y - bend - (k ? -0.6 : 0.5) * (s - fork) - 14 * (lattice(float2(s / 60, k + 9), 358) - 0.5) * smoothstep(0.0, 60.0, s - fork)) + 1.4 * (mid - 0.5)));
            }
            // Footpaths run together before it, and each of them ends at some field or other.
            const float2 m = at - (gate + f * 48);
            const float rr = length(m), a = atan2(dot(m, t), dot(m, f)) + 0.26 * (lattice(float2(rr / 95, k * 5.1), 354) - 0.5) + 0.08 * (lattice(float2(rr / 22, k), 355) - 0.5);
            if (l.off > 36 && rr > 16 && abs(a) < 2.0) {
                const float spoke = a / 6.2831853 * 9 + 0.37 * k, id = floor(spoke);
                const float3 u = rand3(uint3(uint(int(id) + 64), k, 356));
                if (u.x < 0.66) worn = max(worn, 0.62 * smoothstep(1.2, 0.35, abs(fract(spoke) - 0.5) * 6.2831853 / 9 * rr + 0.8 * (mid - 0.5)) * smoothstep(150 + 520 * u.y, 70 + 420 * u.y, rr));
            }
        }
        // Where the rain runs off when it comes the ground is washed pale, and what grows in such country grows in clumps, each bush a dot with its shadow.
        if (l.off > 30) {
            skin = mix(skin, mix(float3(grey), skin, 0.6) * 1.16, 0.6 * smoothstep(1.2, 4.0, -hollow + 1.5 * (broad - 0.5)) * open);
            // In clumps, and none where an army has lain for days or a plough goes.
            const float thicket = smoothstep(0.60, 0.80, 0.50 * lattice(at / 140, 386) + 0.32 * lattice(at / 37, 389) + 0.18 * mid + 0.03 * clamp(-hollow, -2.0, 3.0)) * wild * open * (1 - lain) * smoothstep(60.0, 150.0, l.off);
            if (thicket > 0) for (int k = 0; k < 2; k++) {
                const SiegeLot b = siegeLot(at + 13 * k, k ? 5.3 : 11.0, 0.9, 387 + k);
                if (b.u.z > (k ? 0.5 : 0.7) * thicket) continue;
                const float r = (k ? 0.45 : 0.9) + (k ? 0.9 : 2.6) * b.u.x * b.u.x * b.u.y;
                shade = max(shade, saturate((r * 0.9 - offLine(b.o, 0, c1 * r * 1.5)) * px + 0.5));
                const float on = saturate((r * (0.8 + 0.4 * lattice(at / 0.7, 390)) - length(b.o)) * px + 0.5);
                if (on > thing.a) { thing = float4(mix(g.leaf, g.dry * 0.45, b.u.y) * (0.6 + 0.7 * b.u.x) * (0.6 + 0.8 * fine), on); tilt = -b.o / r * 0.8; }
            }
        }
        // A tree here and there, where nobody has had a use for the ground.
        if (l.off > 50 && open > 0.5) {
            const SiegeLot t = siegeLot(at, 88, 0.35, 381);
            if (t.u.z < (g.arid ? 0.30 : 0.50) * smoothstep(0.35, 0.6, lattice(at / 190, 382) + 0.2 * wild)) {
                const float r = 3.4 + 4.2 * t.u.x * t.u.x, a = atan2(t.o.y, t.o.x), edge = r * (0.86 + 0.16 * sin(a * 3 + 9 * t.u.y) + 0.10 * sin(a * 7 + 30 * t.u.x) + 0.3 * (lattice(at / 1.3, 383) - 0.5));
                const float2 top = c1 * (5 + 1.3 * r);
                shade = max(shade, saturate((r * (0.55 + 0.55 * lattice(at / 2.3, 385)) - distance(t.o, top * clamp(dot(t.o, top) / dot(top, top), 0.3, 1.0))) * px + 0.5));
                const float on = saturate((edge - length(t.o)) * px + 0.5);
                if (on > thing.a) { thing = float4(g.leaf * float3(1.15, 1.0, 1.0) * (0.50 + 0.45 * t.u.y) * (0.35 + 0.85 * lattice(at / 1.6, 384)), on); tilt = -t.o / r * 0.9; }
            }
        }
        // The besieger's lines: ground trodden bare, his tents in rows behind where he stands, and the black rings of his fires.
        const float2 q = camp;
        if (q.x > -260 && q.x < 140 && abs(q.y) < cw + 40) {
            const float within = lain;
            worn = max(worn, 0.75 * within * smoothstep(0.30, 0.62, 0.55 * broad + 0.45 * mid + 0.22 * within));
            if (q.x < -100 && q.x > -240 && abs(q.y) < cw - 6 && open > 0.5) {
                const SiegeLot t = siegeLot(q, float2(10.5, 7.5), 0.35, 361);
                if (t.u.z < 0.86 && lattice(q / 43, 362) > 0.40) {
                    // A tent: a ridge, one side of it to the sun.
                    const float2 half_ = float2(1.9 + 0.9 * t.u.x, 1.25 + 0.4 * t.u.y), fall = float2(dot(c1, cf), dot(c1, ct)) * 3.6;
                    shade = max(shade, boxShade(t.o, half_, fall, px));
                    const float on = boxOver(t.o, half_, px);
                    if (on > thing.a) { thing = float4(mix(canvas, wood * 2, step(0.7, t.u.z)) * (0.50 + 0.4 * t.u.z) * (0.85 + 0.3 * fine), on); tilt = ct * (t.o.y > 0 ? -0.45 : 0.45); }
                }
                const SiegeLot f = siegeLot(q + 7, float2(37, 27), 0.6, 363);
                if (f.u.z < 0.55) {
                    const float d = length(f.o) + 0.5 * (mid - 0.5);
                    worn = max(worn, 0.8 * smoothstep(7.0, 2.5, d));
                    skin = mix(skin, float3(0.022), smoothstep(1.7, 1.0, d));
                    skin = mix(skin, float3(0.21, 0.20, 0.19), 0.7 * smoothstep(0.8, 0.3, d));
                }
            }
            // What he threw away, behind it all, and the trench he dug there.
            if (q.x < -244 && q.x > -256) skin = mix(skin, float3(0.035, 0.03, 0.025), 0.8 * smoothstep(1.3, 0.6, abs(q.x + 250 + 3 * (lattice(float2(q.y / 30, 0), 364) - 0.5))) * step(0.3, fract(q.y / 85)) * step(abs(q.y), cw - 20));
        }
        // A dry ditch has grass in it.
        if (e[13].x < 0.5 && l.off < thick + 26) skin = mix(skin, mix(g.dry, g.lush, 0.6) * (0.7 + 0.6 * mid), 0.5 * smoothstep(thick + 3, thick + 9, l.off) * smoothstep(thick + 26, thick + 18, l.off));
    } else if (l.off < -thick) {
        // The yard: earth packed hard, paler where everybody goes, weeds where nobody does.
        const float in_ = -l.off - thick, ward = distance(at, e[3]) - e[2].y;
        float lane = offLine(at, e[4], e[8]);
        if (dot(e[7], e[7]) > 0.5) lane = min(lane, offLine(at, e[6], e[8]));
        skin = mix(skin, bare * 0.92, 0.80);
        const float weeds = smoothstep(0.50, 0.68, 0.6 * lattice(at / 23, 371) + 0.4 * mid) * smoothstep(3.0, 12.0, lane) * smoothstep(-2.0, 6.0, ward);
        skin = mix(skin, mix(g.dry, g.leaf, 0.55) * (0.8 + 0.9 * fine), 0.55 * weeds);
        worn = max(worn, smoothstep(7.5, 2.0, lane + 4 * (mid - 0.5)));
        // Damp at the wall's foot.
        skin *= 1 - 0.22 * smoothstep(5.0, 0.0, in_);
        const float corner = min(l.along, l.long_ - l.along), gateway = min(distance(at, e[4]), dot(e[7], e[7]) > 0.5 ? distance(at, e[6]) : 1e4);
        if (in_ < 15 && ward > 4 && corner > 13 && gateway > 26) {
            // Against the wall, all the way round, what a household needs: stables, stores, workshops, each a roof that falls from the wall; and one or two of them a hall.
            const float bay = 16, k = floor(l.along / bay), s = l.along - (k + 0.5) * bay;
            const float3 u = rand3(uint3(uint(k) + 64 * l.stretch, 7, 372)), w = rand3(uint3(uint(k) + 64 * l.stretch, 8, 372));
            if (u.x < 0.84) {
                const float deep = u.x < 0.16 ? 12.5 : 5.2 + 3.4 * u.y;
                const float2 half_ = float2(bay * (0.30 + 0.19 * u.z), deep * 0.5), o = float2(s, in_ - half_.y), fall = float2(dot(c1, l.way), dot(c1, l.in_)) * (2.4 + 0.2 * deep);
                shade = max(shade, boxShade(o, half_, fall, px));
                const float on = boxOver(o, half_, px);
                if (on > thing.a) {
                    const float3 roof = w.x < 0.45 ? thatch : w.x < 0.8 ? shingle : float3(0.21, 0.135, 0.10);
                    thing = float4(roof * (0.62 + 0.4 * w.y) * (0.72 + 0.5 * lattice(float2(s / 1.0 + 40 * w.z, in_ / 4.5), 374)) * mix(1.0, 0.72, smoothstep(0.4, 0.75, lattice(at / 3.1, 375))), on);
                    tilt = -l.in_ * 0.7;
                    // A louvre in a hall's roof, where its smoke goes.
                    if (deep > 12) thing.rgb = mix(thing.rgb, float3(0.02), saturate((0.7 - distance(o, float2(0, -1))) * px + 0.5));
                }
            }
        } else if (in_ > 17 && ward > 9 && lane > 9 && far > 9) {
            // And in the open what there was room for nowhere else, each in its plot: beds of a garden, ricks, timber, a cart, the garrison's tents, a pen.
            const float2 q = float2(dot(at - hold, out_), dot(at - hold, side)), fall = float2(dot(c1, out_), dot(c1, side));
            const SiegeLot t = siegeLot(q + 6, 24, 0.25, 373);
            const float3 w = rand3(uint3(uint(t.u.x * 65536), uint(t.u.y * 65536), 376));
            const float2 o = w.x < 0.5 ? t.o : t.o.yx;
            const float2 fl = w.x < 0.5 ? fall : fall.yx;
            if (t.u.z < 0.24) {
                const float2 plot = float2(5.5 + 4 * w.y, 3.5 + 3 * w.z);
                const float on = boxOver(o, plot, px), bed = step(0.3, fract(o.y / (1.9 + w.z)));
                skin = mix(skin, mix(g.soil * 0.7, mix(g.dry * 0.6, g.leaf * 1.3, 0.3 + 0.7 * lattice(float2(o.x / 1.7, floor(o.y / 2.3) + 40 * w.y), 377)), bed), 0.9 * on);
                skin = mix(skin, wood * 0.8, boxOver(o, plot + 0.6, px) * (1 - boxOver(o, plot + 0.1, px)) * 0.7);
            } else if (t.u.z < 0.40) {
                for (int k = 0; k < 3; k++) {
                    const float3 x = rand3(uint3(uint(w.y * 65536), k, 378));
                    const float2 d = o - float2(k * 6.5 - 6.5, 3 * (x.x - 0.5));
                    const float r = 1.9 + 1.3 * x.y;
                    if (x.z < 0.2) continue;
                    shade = max(shade, saturate((r - offLine(d, 0, fl * 3.2)) * px + 0.5));
                    const float on = saturate((r - length(d)) * px + 0.5);
                    if (on > thing.a) { thing = float4(straw * (0.6 + 0.3 * x.x) * (0.8 + 0.4 * fine), on); tilt = -(w.x < 0.5 ? out_ * d.x + side * d.y : out_ * d.y + side * d.x) / r * 0.9; }
                }
            } else if (t.u.z < 0.52) {
                for (int k = 0; k < 3; k++) {
                    const float2 d = o - float2(0, k * 2.6 - 2.6), half_ = float2(4.5 + 3 * fract(w.y * (k + 3)), 0.9);
                    shade = max(shade, boxShade(d, half_, fl * 1.2, px));
                    const float on = boxOver(d, half_, px);
                    if (on > thing.a) thing = float4(wood * (0.9 + 0.9 * fract(w.z * (k + 5))) * (0.7 + 0.6 * lattice(float2(d.x / 0.8, k), 379)), on);
                }
            } else if (t.u.z < 0.62) {
                const float2 half_ = float2(3.0, 1.5);
                shade = max(shade, boxShade(o, half_, fl * 1.8, px));
                const float on = max(boxOver(o, half_, px), boxOver(o - float2(4.6, 0), float2(1.8, 0.25), px));
                if (on > thing.a) thing = float4(mix(wood * 1.2, canvas * 0.7, step(0.5, w.y) * step(abs(o.x), 2.4)) * (0.8 + 0.4 * fine), on);
            } else if (t.u.z < 0.74) {
                const SiegeLot n = siegeLot(o + 30, float2(7, 5.5), 0.3, 380);
                if (max(abs(o.x), abs(o.y)) < 9.5 && n.u.z < 0.8) {
                    const float2 half_ = float2(2.0, 1.3);
                    shade = max(shade, boxShade(n.o, half_, fl * 3.6, px));
                    const float on = boxOver(n.o, half_, px);
                    if (on > thing.a) { thing = float4(canvas * (0.5 + 0.35 * n.u.z) * (0.85 + 0.3 * fine), on); tilt = (w.x < 0.5 ? side : out_) * (n.o.y > 0 ? -0.45 : 0.45); }
                }
            } else if (t.u.z < 0.82) {
                const float inside = boxOver(o, float2(7, 6), px);
                skin = mix(skin, g.soil * 0.55 * (0.8 + 0.5 * mid), 0.8 * inside);
                skin = mix(skin, wood, boxOver(o, float2(7.5, 6.5), px) * (1 - boxOver(o, float2(7.05, 6.05), px)) * 0.8);
                const SiegeLot b = siegeLot(o + 20, 2.9, 0.7, 385);
                if (b.u.z < 0.45) skin = mix(skin, b.u.x < 0.5 ? float3(0.05, 0.04, 0.03) : float3(0.30, 0.28, 0.25), inside * saturate((0.75 - length(b.o * float2(0.6, 1))) * px + 0.5));
            }
        }
        // The well, and the ground worn round it.
        const float well = far + 0.6 * (mid - 0.5);
        worn = max(worn, 0.8 * smoothstep(11.0, 4.0, well));
        if (far < 4) { thing = float4(mix(float3(0.016, 0.02, 0.022), float3(0.24, 0.23, 0.21) * (0.8 + 0.4 * fine), smoothstep(1.7, 2.1, far)), saturate((3.1 - far) * px + 0.5)); shade = max(shade, far < 1.9 ? 1.0 : 0.0); }
        shade = max(shade, saturate((3.1 - offLine(at - hold, 0, c1 * 2.2)) * px) * step(3.1, far));
    }
    skin = mix(skin, bare * (0.90 + 0.22 * (fine - 0.5) + 0.20 * (mid - 0.5)), 0.84 * worn * open);
    // A road is the palest thing in the land, and the evenest.
    skin = mix(skin, bare * (g.arid ? 1.13 : 1.25) * (0.96 + 0.12 * (fine - 0.5)), 0.92 * road * open);
    lumps *= 1 - 0.7 * max(worn, road);
    skin = mix(skin, thing.rgb, thing.a);
    slope = mix(slope, tilt, thing.a);
    shade *= 1 - thing.a;
    lumps *= 1 - thing.a;
}
