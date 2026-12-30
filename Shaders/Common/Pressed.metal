// Light as the screen can show it: as it is up to nearly white, and beyond that pressed into what room the screen has above white. Its
// hue is kept, so on a screen with no room a flash is its own neon at its fullest, and never pales.
static inline float3 pressed(float3 c, float room) {
    const float brightest = 4, knee = 0.8, most = max(c.r, max(c.g, c.b));
    if (most <= knee) return c;
    const float x = (min(most, brightest) - knee) / (room - knee), X = (brightest - knee) / (room - knee);
    return c * (knee + (room - knee) * x * (1 + x / (X * X)) / (1 + x)) / most;
}
