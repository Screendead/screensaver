// Men in camp (Post.camped; the numbers are Eve's, in Sources/StrataCore/Battle/Eve.swift). Foot lie in two rings round each fire, horse stand along their
// picket lines with a fire at the end of each, and guns are parked wheel to wheel with one fire behind them. `files` says how many fires, horses or guns
// are in a row, and `gap` how far apart.
constant uint CAMPED = 256, TETHERED = 512, PARKED = 1024;
constant uint CAMPFIRE = 32;
constant float CAMPLINE = 8;

static inline bool campInLines(const Post p) { return p.flags & (TETHERED | PARKED); }
// Where fire f of a camp burns: so far to the right of its post, so far back from it.
static inline float2 campFireOf(uint f, const Post p) {
    const uint row = max(uint(p.files), 1u);
    if (campInLines(p)) return float2((min(row, p.men) * 0.5 + 1.5) * p.gap, f * CAMPLINE + (p.flags & PARKED ? 7.0 : 1.0));
    // No two camps are laid out alike: every other row stands half a place aside, and no fire is quite where it should be.
    return (float2(f % row + (f / row & 1 ? 0.25 : -0.25), f / row) + float2(0.5 - row * 0.5, 0.5)) * p.gap + (rand3(uint3(f, p.first, 31)).xy - 0.5) * 0.5 * p.gap;
}
// Where man k lies, likewise: twelve close to their fire, twenty behind them, none quite in a ring.
static inline float2 campPlace(uint k, const Post p) {
    const uint row = max(uint(p.files), 1u);
    if (campInLines(p)) return float2((k % row + 0.5 - min(row, p.men) * 0.5) * p.gap, k / row * CAMPLINE + 1);
    const uint j = k % CAMPFIRE;
    const float3 own = rand3(uint3(k, p.first, 32));
    const float a = (j < 12 ? j / 12.0 : (j - 11.5) / 20) * 6.2831853 + k / CAMPFIRE + (own.x - 0.5) * 0.25;
    return campFireOf(k / CAMPFIRE, p) + (j < 12 ? 2.9 + 1.2 * own.y : 4.9 + 1.9 * own.y) * float2(cos(a), sin(a));
}
