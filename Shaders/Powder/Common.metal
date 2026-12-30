// The air is a box about the origin, GRID cells of CELL each way; y is up. Beyond it there is none.
constant int3 GRID = int3(192, 128, 112);
constant float CELL = 0.0625;
constant float GRAVITY = 0.9;
constexpr sampler smooth3(filter::linear, address::clamp_to_edge);
constexpr sampler wrap3(filter::linear, address::repeat);

// The gust of air a strike lets out.
struct Blast { float4 at; float force; };                   // at.w: its radius
// One step of the world, and the camera it is seen by. Every other step is one half of the grains' turn to feel the air, and the steps between are the other's.
struct Moment {
    float4 eye, right, up, forward, draught;
    float4 lamp, behind;    // which way the light comes from, and the dimmer one across from it
    float2 out;             // picture pixels
    float widest;           // the width over the height of the widest picture that is taken
    float focal;            // in picture pixels
    float dt;               // seconds
    float span;             // seconds since the grains whose turn it is had their last
    float fine;             // the picture's height over 2234
    float stir;             // how far the eddies have drifted
    uint tick, turn, blasts;
    Blast blast[8];
};
// A ball of powder: where it strikes and how, the same for every grain of it.
struct Ball {
    float4 at;              // the place of the strike; w: seconds since it, negative before
    float4 way;             // its velocity there; w: its radius
    float4 axis;            // its way relative to all that meet there; w: its speed along it
    float4 drift;           // the velocity of all of them together; w: how much it sheds in flight
    float4 facing;          // from its own place on the plane where they meet to the other's axis; w: how far that one reaches
    float4 aside;           // its own way past the place; w: how hard it is thrown back
    float4 plane;           // the way out of the plane that more than two meet in; w: how much of the half of it that this one comes from is its own
    float jets, grit;       // how many of its clumps leave as jets, and of its grains are heavy
    float gain, spread, lumps;
    uint seed, count, slot;
};

static inline uint pcg(uint v) { const uint s = v * 747796405u + 2891336453u, w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (w >> 22u) ^ w; }
static inline float unit(uint v) { return float(v >> 8) * (1.0 / 16777216.0); }
static inline float3 hash3(int3 p) {
    const uint a = pcg(uint(p.x) + pcg(uint(p.y) + pcg(uint(p.z)))), b = pcg(a), c = pcg(b);
    return float3(unit(a), unit(b), unit(c)) * 2 - 1;
}
static inline float gnoise(float3 p) {
    const float3 i = floor(p), f = p - i, u = f * f * f * (f * (f * 6 - 15) + 10);
    float c[8];
    for (int k = 0; k < 8; k++) { const int3 o = int3(k & 1, (k >> 1) & 1, k >> 2); c[k] = dot(hash3(int3(i) + o), f - float3(o)); }
    return mix(mix(mix(c[0], c[1], u.x), mix(c[2], c[3], u.x), u.y), mix(mix(c[4], c[5], u.x), mix(c[6], c[7], u.x), u.y), u.z);
}

// A place in the air's own numbers, 0 to 1 across the box.
static inline float3 within(float3 x) { return x / (CELL * float3(GRID)) + 0.5; }
// Where a ball's middle would be `s` seconds after it strikes, if nothing stood in its way.
static inline float3 middle(constant Ball& b, float s) { return b.at.xyz + b.aside.xyz + b.way.xyz * s + float3(0, -0.5 * GRAVITY, 0) * s * s; }
