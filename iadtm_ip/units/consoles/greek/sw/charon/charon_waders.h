/* Author: Kyle D. Gilsdorf */
/* Who and what is in the river Styx: staff and patients who wade towards the ferry, crates and pills that drift. They are sprites, larger the nearer they are, and
   cut off where the water begins; charon_styx.h draws the river itself. z is along the river and x across it, both in 1/512 m, as there.
   Who gets to the boat holds on to its side and strikes once: shoot him before. A crate or a doctor's needle hits only what is in its way: steer.
   The second crossing, after the road (g.way), has the people of the road. The water burns in places, barrels of Ate explode and leave such a place, and so does a
   burner who is shot; the tainted come up from below; and for a while the ferry's lantern is needed elsewhere. */
#define AFLOATS         16
#define DARTS           24                          /* His shots and their needles */
#define BOW             (STYX_BOAT + 1382)          /* The boat's tip, before the camera */
#define HE_STANDS       (STYX_BOAT + 520)
#define HE_IS           384                         /* His size there, 256 is as drawn */
#define DEEP            11                          /* Texels of theirs that are under water */
#define NEAR_END        1300                        /* Nearer than this it is behind us */
#define CAN_SWELL(a)    ((a)->look < N(FOE_POP))    /* The Second Opinion is for the hospital's staff */
#define BARREL          2                           /* Of what drifts */
#define OUT_FROM        2500                        /* Pictures after which the lantern goes out, and comes back */
#define OUT_TO          3300
enum { WADES, HOLDS, SINKS, DRIFTS, FLOATS, BURNS, WAITS, RISES };      /* HOLDS: on to the boat; DRIFTS: a crate; FLOATS: what was in one; BURNS: the water; WAITS: under it, and then RISES */
typedef struct { s32 z, x, vx, c; s16 hp, t, pop, lit; u8 on, does, kind, look, headless; } afloat_t;
typedef struct { s32 z, x, vz, vx; s16 left; u8 on, side, gun, harm; } dart_t;
static afloat_t afloat[AFLOATS];
static dart_t   dart[DARTS];
static struct { s32 next, sinks, dark, wave, gone; } river; /* Pictures until the next comes; since he fell; how dark it is, of 256; and how far he was then, in pictures */

static s32 fits_in(s32 a, s32 b, s32 of) { return abs_(a - b) <= of; }
static void styx_on_screen(s32 x, s32 z, s32 up, s32 *u, s32 *v) { corner_t c; ride_turn(&c, x, up * 8192, z - (styx.z - styx.tilt)); styx_spot(&c, u, v); }      /* z from the table's beginning, which moves on with each 16 m */
static s32 before(s32 z) { return z - styx.z; }     /* The camera */
static s32 styx_size(s32 z) { z = before(z); return z < 1000 ? 848 : HE_STANDS * HE_IS / z; }
static void river_noise(u32 what, s32 x, s32 z) { s32 u, v; if (before(z) < NEAR_END) z = styx.z + NEAR_END; styx_on_screen(x, z, 60, &u, &v); heard(what, g.cx + max_(-F(150), min_(F(150), u - F(160))), g.cy); }
static void river_puff(u32 image, u32 frames, u32 ticks, s32 x, s32 z, s32 up, s32 n, s32 speed, u32 light)
{
    s32 u, v, i;
    if (before(z) < NEAR_END) return;
    styx_on_screen(x, z, up, &u, &v); speed = mul(speed, styx_size(z) << 8);
    for (i = 0; i < n; i++) { s32 a = (i * 256 + below(120)) / n; puff(image, frames, ticks, u, v, n > 1 ? mul(speed, co(a)) : 0, n > 1 ? mul(speed, si(a)) / 2 - speed / 3 : 0, light, 0); }
}
static void river_says(u32 image, s32 x, s32 z, s32 up) { s32 u, v; if (before(z) < NEAR_END) return; styx_on_screen(x, z, up, &u, &v); says(image, max_(F(30), min_(F(290), u)), max_(F(44), v)); }
static void river_earn(s32 points, s32 x, s32 z, s32 kill)
{
    s32 u, v; styx_on_screen(x, max_(z, styx.z + NEAR_END), 700, &u, &v); earn(points, max_(F(30), min_(F(290), u)), max_(F(44), v), kill);
}
static void hurt_afloat(s32 by, s32 what)
{
    if (g.safe > 0 || river.sinks || g.mode != CROSSES) return;
    g.safe = 45; g.lit = 4; g.shake = max_(g.shake, F(2));
    if (g.armour) { g.armour = 0; says(W_ARMOUR, F(160), F(120)); return; }
    g.hits[what]++; heard(S_OUCH, g.cx, g.cy); g.kills = g.chain = 0; g.health -= by; river_puff(E_BLOOD, 3, 5, styx.x >> 8, styx.z + HE_STANDS, 330, 5, F(1), 0);
    if (g.health <= 0 && watch) g.health = 1;
    if (g.health <= 0) { g.health = 0; river.sinks = 1; g.phase = 0; g.shake = F(5); }
}
static afloat_t *put_in(u32 does, u32 kind, u32 look, s32 x, s32 z)
{
    afloat_t *a = 0; s32 i;
    for (i = 0; i < AFLOATS; i++) if (!afloat[i].on) { a = &afloat[i]; break; }
    if (!a) return 0;
    a->on = 1; a->does = (u8)does; a->kind = (u8)kind; a->look = (u8)look; a->x = x; a->z = z; a->vx = 0; a->c = below(12) << 16; a->t = (s16)below(60); a->pop = a->lit = 0; a->headless = 0;
    a->hp = (s16)(does == WADES ? (kind == DOCTOR ? 4 : 3) : 3); return a;
}
static s32 styx_lasts(void) { return g.way ? 6000 : STYX_LASTS; }
static void set_fire(s32 x, s32 z, s32 lasts)       /* To the water */
{
    afloat_t *a = put_in(BURNS, 0, 0, x, z); if (a) { a->hp = (s16)lasts; a->t = 0; a->c = below(64); }
}
static void more_burning(void)                      /* The second crossing */
{
    static const char COMES[] = "fsmbgfspgmbsfgmb";                       /* f the water burns, s a scrapper, m a soldier, b a barrel, g a tainted, p a burner */
    s32 gone = (s32)(g.t - g.since), x, n, who; afloat_t *a;
    if (gone > styx_lasts() - 420 || --river.next > 0) return;
    river.next = max_(48, 112 - gone / 90) + below(24); who = COMES[river.wave++ & 15]; if (styx.lamp < 200 && who == 'm') who = 'g';
    n = who == 'g' ? gone > 2400 ? 3 : 2 : who == 's' && gone > 2400 ? 2 : who == 'm' && gone > 4500 ? 2 : 1; x = n == 1 ? between(-1700, 1700) : -1300 + below(600);
    if (who == 'f' && below(3)) x = styx.x >> 8;    /* Mostly where he is now: he has to steer */
    for (; n; n--, x += 1000) {
        s32 z = styx.z + 15000 + below(500);
        if (who == 'f') set_fire(x, z, 9999);
        else if (who == 'b') { a = put_in(DRIFTS, BARREL, 0, x, z); if (a) a->hp = 2; put_in(DRIFTS, (u32)below(2), 0, x > 0 ? x - 1500 : x + 1500, z + 600); }
        else if (who == 'g') { a = put_in(WAITS, GHOUL, L_GHOUL, x, styx.z + 7600 + below(1400)); if (a) a->hp = 3; }
        else if (who == 's') { a = put_in(WADES, SCRAPPER, L_SCRAPPER, x, z); if (a) a->hp = 4; }
        else if (who == 'm') { u32 look = (u32)below(2); a = put_in(WADES, SOLDIER, L_SOLDIER + look, x, z); if (a) a->hp = 4; }
        else { a = put_in(WADES, BURNER, L_BURNER, x, z); if (a) a->hp = 6; }
    }
}
static void more_afloat(void)                       /* They come faster the further he is, and none in the last seconds */
{
    static const u8 COMES[16] = { 0, 1, 3, 0, 2, 1, 0, 3, 2, 0, 1, 2, 3, 1, 0, 2 };          /* 0 a nurse, 1 a doctor, 2 a patient, 3 a crate */
    s32 gone = (s32)(g.t - g.since), x, k, n;
    if (g.way) { more_burning(); return; }
    if (gone > STYX_LASTS - 420 || --river.next > 0) return;
    river.next = max_(38, 105 - gone / 70) + below(24); k = COMES[river.wave++ & 15]; n = gone > 2400 && river.wave % 5 == 0 ? 3 : 1;      /* Now and then a row of three */
    x = between(-1700, 1700);
    if (n == 3) x = -1100 + below(400);
    for (; n; n--, x += 900) {
        s32 z = styx.z + 15000 + below(400), look = below(k == 0 ? 4 : 2);
        if (k == 3) put_in(DRIFTS, (u32)below(2), 0, x, z);
        else put_in(WADES, (u32)(k == 0 ? NURSE : k == 1 ? DOCTOR : INMATE), (u32)(k == 0 ? L_NURSE + look : k == 1 ? L_DOCTOR + look : L_INMATE + below(3)), x, z);
    }
}
static void near_ones(const afloat_t *of, s32 x, s32 z, s32 r, s32 n, u32 gun);
static s32 untouched(const afloat_t *a) { return a->does == SINKS || a->does == FLOATS || a->does == BURNS || a->does == WAITS || a->pop; }      /* No shot hits it */
static void explodes(afloat_t *a)                   /* A barrel: those around go with it, and the water burns */
{
    s32 x = a->x, z = a->z; a->on = 0; river_puff(E_BOOM, 6, 5, x, z, 300, 1, 0, 0); river_puff(E_BOOM2, 6, 5, x, z, 700, 1, 0, 0); river_puff(E_SPARK, 4, 7, x, z, 300, 9, F(2.4), 1); river_noise(S_BLAST, x, z); g.shake = F(4);
    set_fire(x, z, 420); near_ones(a, x, z, 1300, 10, ROCKET); if (fits_in(x, styx.x >> 8, 900) && fits_in(before(z), HE_STANDS, 1300)) hurt_afloat(2, 2);
}
static void struck(afloat_t *a, s32 n, u32 gun)
{
    if (untouched(a)) return;
    a->lit = 3;
    if (a->does == DRIFTS) {
        river_puff(E_STEEL, 3, 5, a->x, a->z, 200, 3, F(1), 0);
        if ((a->hp -= (s16)n) > 0) return;
        if (a->kind == BARREL) { river_earn(100, a->x, a->z, 0); explodes(a); return; }
        river_puff(E_WOOD, 1, 26, a->x, a->z, 200, 7, F(1.6), 0); river_noise(S_CLANK, a->x, a->z); river_earn(50, a->x, a->z, 0);
        n = below(6); if (n < 4) { a->does = FLOATS; a->kind = (u8)(n < 2 ? LETHE : n == 2 ? SCATTER : REPEATER); a->t = 0; } else a->on = 0;
        return;
    }
    if (gun == PUMP && CAN_SWELL(a)) { a->pop = 1; river_noise(S_SWELL, a->x, a->z); return; }
    river_puff(E_GOO, 3, 5, a->x, a->z, 420, 3, F(1), 0); a->hp -= (s16)n; a->z += 60;
    if (a->hp > 0) { if (below(3) == 0) river_noise(S_HURT, a->x, a->z); return; }
    a->does = SINKS; a->c = 0; a->t = 0; river_noise(a->kind == NURSE ? S_CRY : S_CRY2, a->x, a->z); river_earn(KIND[a->kind].points, a->x, a->z, 1);
    if (a->kind == BURNER) set_fire(a->x, a->z, 420);
}
static void near_ones(const afloat_t *of, s32 x, s32 z, s32 r, s32 n, u32 gun)       /* What bursts there takes those around with it */
{
    s32 i; for (i = 0; i < AFLOATS; i++) if (afloat[i].on && &afloat[i] != of && fits_in(afloat[i].x, x, r) && fits_in(afloat[i].z, z, r)) struck(&afloat[i], n, gun);
}
static dart_t *new_dart(void) { s32 i; for (i = 0; i < DARTS; i++) if (!dart[i].on) return &dart[i]; return 0; }
static void fire_afloat(s32 to)                     /* 0 ahead, 1 and 7 at a slant, 2 and 6 to the sides; towards the nearest who is about there */
{
    static const s16 VX[8] = { 0, 70, 260, 0, 0, 0, -260, -70 }, VZ[8] = { 270, 260, 0, 0, 0, 0, 0, 260 }, FAN[5] = { 0, -22, 22, -11, 11 };
    s32 x = styx.x >> 8, z = styx.z + HE_STANDS + 60, i, vx = VX[to], vz = VZ[to], best = 99999;
    for (i = 0; i < AFLOATS; i++) {
        const afloat_t *a = &afloat[i]; s32 dx = a->x - x, dz = a->z - z, side = dx * (to < 4 ? 1 : -1);
        if (!a->on || untouched(a)) continue;
        if (to == 2 || to == 6) {                   /* Beside the boat */
            if (side > 0 && dz > -900 && dz < 1700 && side < 2600 && dz + side < best) { best = dz + side; vx = 230 * (to == 2 ? 1 : -1); vz = min_(230, 230 * dz / max_(200, side)); }
        } else if (dz > 300 && dz < 7600) {
            s32 k = dx * 256 / dz, want = to == 0 ? 0 : to == 1 ? 80 : -80;
            if (abs_(k - want) < 58 && dz < best) { best = dz; vx = k * 270 >> 8; vz = 270; }
        }
    }
    for (i = 0; i < (g.arm == SCATTER ? 5 : 1); i++) {
        dart_t *s = new_dart();
        if (!s) break;
        s->on = 1; s->side = 0; s->gun = (u8)g.arm; s->harm = (u8)(GUN[g.arm].harm << (g.lyssa > 0)); s->x = x; s->z = z; s->left = 30;
        s->vx = vx + (vz ? FAN[i] : 0) + below(g.lyssa > 0 ? 29 : 5) - (g.lyssa > 0 ? 14 : 2); s->vz = vz + (vz ? STYX_SPEED : STYX_SPEED + FAN[i]);
        if (g.arm == ROCKET || g.arm == PUMP) { s->vx = s->vx * 5 / 8; s->vz = STYX_SPEED + (s->vz - STYX_SPEED) * 5 / 8; }
    }
    heard((u32)(g.arm == RIFLE ? S_RIFLE : g.arm == SCATTER ? S_SCATTER : g.arm == REPEATER ? S_REPEATER : g.arm == PUMP ? S_PFFT : S_ROCKET), g.cx, g.cy);
    g.gun = GUN[g.arm].every >> (g.lyssa > 0); g.recoil = 0;
    if (g.ammo && !--g.ammo) g.arm = RIFLE;
}
static void dart_flies(dart_t *s)
{
    s32 i, d;
    s->x += s->vx; s->z += s->vz; d = before(s->z);
    if (--s->left < 0 || d < NEAR_END || d > STYX_SIGHT || abs_(s->x) > 2900) { if (s->on && s->left >= 0 && abs_(s->x) > 2900 && !s->side) river_puff(E_STEEL, 3, 4, s->x, s->z, 380, 2, F(1), 0); s->on = 0; return; }
    if (s->side) {
        if (fits_in(s->x, styx.x >> 8, 190) && fits_in(d, HE_STANDS, 130)) { hurt_afloat(1, s->gun ? 0 : 1); s->on = 0; }
        return;
    }
    for (i = 0; i < AFLOATS; i++) {
        afloat_t *a = &afloat[i];
        if (!a->on || untouched(a) || !fits_in(a->x, s->x, s->gun == PUMP ? 330 : 230) || !fits_in(a->z, s->z, max_(abs_(s->vz) / 2 + 60, 200))) continue;
        s->on = 0;
        if (s->gun == ROCKET) { river_puff(E_BOOM, 6, 5, a->x, a->z, 300, 1, 0, 0); river_noise(S_BLAST, a->x, a->z); g.shake = F(3); near_ones(0, a->x, a->z, 1100, 10, ROCKET); }
        else struck(a, s->harm, s->gun);
        return;
    }
}
static void taken(const afloat_t *a)
{
    heard(S_TAKE, g.cx, g.cy);
    if (a->kind == LETHE) { g.lethes++; g.lethe = LETHE_LASTS; g.health = min_(HEALTH, g.health + LETHE_HEALS); title(B_SLOW); says(W_LETHE, F(160), F(120)); }
    else { g.arm = a->kind; g.ammo = GUN[a->kind].shots; says((u32)(W_SCATTER + a->kind - SCATTER), F(160), F(120)); }
}
static void lives(afloat_t *a)                      /* One of them, a picture further */
{
    s32 x = styx.x >> 8, d = before(a->z), k, i;
    a->t++; if (a->lit > 0) a->lit--;
    if (d < NEAR_END) { a->on = 0; return; }
    if (a->pop) {
        a->z += STYX_SPEED - 8;
        if (++a->pop > SWELLS) {
            a->pop = 0; a->headless = 1; a->does = SINKS; a->c = 0; a->t = 0; g.heads++; g.shake = max_(g.shake, F(2)); river_says(W_POP, a->x, a->z, 900); river_noise(S_POP, a->x, a->z);
            river_puff(E_GOO, 3, 6, a->x, a->z, 700, 8, F(2), 0); river_puff(E_DUST16, 5, 5, a->x, a->z, 700, 5, F(1.5), 0); river_earn(KIND[a->kind].points, a->x, a->z, 1); near_ones(a, a->x, a->z, 1300, 0, PUMP);
        }
        return;
    }
    switch (a->does) {
    case WADES:
        a->c += F(.16); if (a->c >= F(12)) a->c -= F(12);
        a->z -= a->kind == INMATE || a->kind == SCRAPPER ? 16 : 8;
        k = x - a->x; a->vx += (k > 40 ? 1 : k < -40 ? -1 : 0); k = a->kind == INMATE || a->kind == SCRAPPER ? 15 : 11; if (d > 9000) k = 4; a->vx = max_(-k, min_(k, a->vx)); a->x += a->vx;
        if (a->kind == DOCTOR && d > 5200 && d < 12500 && a->t > 95 && (river.sinks | (g.lethe > 0)) == 0) {      /* A needle, to where he is now */
            dart_t *s = new_dart(); a->t = (s16)-below(40);
            if (s) { i = (d - HE_STANDS) / 120; s->on = 1; s->side = 1; s->gun = 0; s->harm = 1; s->x = a->x; s->z = a->z - 150; s->vz = STYX_SPEED - 120; s->vx = (x - a->x) / max_(1, i); s->left = 200; river_noise(S_DART, a->x, a->z); a->lit = 2; }
        }
        if (a->kind == SOLDIER && d > 4600 && d < 12000 && a->t > 90 && a->t % 10 == 0 && (river.sinks | (g.lethe > 0)) == 0) {       /* Two bullets, to where he is then */
            dart_t *s = new_dart(); if (a->t >= 110) a->t = (s16)-60 - (s16)below(60);
            if (s) { i = (d - HE_STANDS) / 150; s->on = 1; s->side = 1; s->gun = 1; s->harm = 1; s->x = a->x; s->z = a->z - 150; s->vz = STYX_SPEED - 150; s->vx = (x - a->x) / max_(1, i) + below(9) - 4; s->left = 200; river_noise(S_PISTOL, a->x, a->z); a->lit = 2; }
        }
        if (d < BOW - 100 && d > STYX_BOAT - 100 && fits_in(a->x, x, 620)) { a->does = HOLDS; a->t = 0; a->c = 0; a->vx = a->x < x ? -330 : 330; river_noise(S_GROAN, a->x, a->z); if (!g.way && below(3) == 0) river_says((u32)(W_STILL + below(3)), a->x, a->z, 900); }
        break;
    case HOLDS:                                     /* Beside the boat, and it takes him with it */
        a->x += (x + a->vx - a->x) / 4; a->z += STYX_SPEED + (styx.z + HE_STANDS + 180 - a->z) / 8; a->c = min_(F(11.9), a->t * F(.2)); g.shake = max_(g.shake, F(.5));
        if (a->t == 38) hurt_afloat(2, 2);
        if (a->t > 62) { a->does = SINKS; a->t = 0; a->c = 0; }
        break;
    case SINKS: a->c = min_(F(13), a->c + F(.25)); if (a->t == 24) river_puff(E_DUST26, 5, 5, a->x, a->z, 20, 3, F(.7), 0); if (a->t > 60) a->on = 0; break;
    case DRIFTS:
        a->z -= 4; a->x += si(a->t * 2) >> 14;
        if (d < BOW + 150 && d > STYX_BOAT && fits_in(a->x, x, d > BOW - 300 ? 330 : 480)) { hurt_afloat(1, 2); a->hp = 1; struck(a, 1, RIFLE); g.shake = F(3); styx.v += a->x < x ? 1400 : -1400; if (a->does == FLOATS) a->on = 0; }
        break;
    case BURNS:
        if (a->t > a->hp) { a->on = 0; break; }
        if (d < BOW + 100 && d > STYX_BOAT + 100 && fits_in(a->x, x, 560)) hurt_afloat(1, 2);
        for (i = 0; i < AFLOATS; i++) if (afloat[i].on && afloat[i].does == DRIFTS && afloat[i].kind == BARREL && fits_in(afloat[i].x, a->x, 500) && fits_in(afloat[i].z, a->z, 300)) { explodes(&afloat[i]); break; }
        break;
    case WAITS: if (d < 5600) { a->does = RISES; a->t = 0; a->c = F(8); river_noise(S_GROAN, a->x, a->z); river_puff(E_DUST26, 5, 5, a->x, a->z, 40, 3, F(.8), 0); } break;
    case RISES: a->c = max_(0, a->c - F(.3)); if (a->t > 27) { a->does = WADES; a->c = 0; } break;
    default:
        a->x += max_(-6, min_(6, x - a->x));        /* It wants to be found */
        if (d < BOW + 100 && fits_in(a->x, x, 460)) { taken(a); a->on = 0; }
    }
}
static void river_begin(void)
{
    s32 i;
    for (i = 0; i < AFLOATS; i++) afloat[i].on = 0;
    for (i = 0; i < DARTS; i++) dart[i].on = 0;
    for (i = 0; i < FXS; i++) fx[i].on = 0;
    for (i = 0; i < (s32)N(label); i++) label[i].t = 99;
    river.next = 100; styx.lamp = 256; river.sinks = 0; river.wave = 0; river.dark = 256;
}
static void river_step(void)
{
    s32 i, want;
    g.safe--; g.lit--; g.gun--; g.recoil++; g.turned--; g.lethe--; g.lyssa--; if (--g.chain <= 0) g.kills = 0;
    if (river.dark > 0) river.dark -= 4;
    i = (s32)(g.t - g.since); want = g.way && i > OUT_FROM && i < OUT_TO; styx.lamp = want ? max_(40, styx.lamp - (now_ / 5 % 3 ? 5 : -3)) : min_(256, styx.lamp + 6); if (g.way && i == OUT_FROM) { title(B_SHARED); heard(S_BUZZ, g.cx, g.cy); }      /* It flickers, and is gone */
    for (i = 0; i < FXS; i++) if (fx[i].on) { if (++fx[i].t < 0) continue; fx[i].x += fx[i].vx; fx[i].y += fx[i].vy; fx[i].vy += F(.03); if (fx[i].t >= fx[i].ticks * fx[i].frames) fx[i].on = 0; }
    for (i = 0; i < (s32)N(label); i++) if (label[i].t < 99) label[i].t++;
    for (i = 0; i < AFLOATS; i++) if (afloat[i].on) lives(&afloat[i]);
    for (i = 0; i < DARTS; i++) if (dart[i].on) dart_flies(&dart[i]);
    if (river.sinks) return;
    more_afloat();
    want = of_pad(PAD_X, PAD_B, PAD_Y, PAD_A); if (want == 3) want = 2; if (want == 5) want = 6;
    i = want == 4 ? -1 : want; if (i < 0) want = g.recoil > 40 ? 0 : g.aim;
    if (want != g.aim && g.turned <= 0) { g.aim = turn_to(g.aim, want); g.turned = 1; }
    if (i >= 0 && g.gun <= 0 && i == g.aim) fire_afloat(i);
}

static void river_bill(void) { river.gone = (s32)(g.t - g.since) - 90; charge(); }

/* ---- What of it is seen ---- */
static u32 styx_shade(s32 z) { s32 f = max_(24, min_(128, (STYX_SIGHT - before(z)) * 14 >> 10) * (styx.lamp + 32) / 288); return (u32)f << 16 | (u32)f << 8 | (u32)f; }       /* As dark as the walls beside it */
static void wet(u32 image, s32 u, s32 v, s32 size, s32 deep, u32 how)        /* With its lowest texels, deep of them, under the water at v */
{
    s32 n = cmds; draw_sized(image, u, v + deep * size * 128, how, size, size);
    if (n < cmds) cmd[n].foot = (s16)max_(1, v >> 15);
}
static void draw_afloat(const afloat_t *a)
{
    s32 u, v, size = styx_size(a->z) * 5 / 4 + 40, deep = a->does == SINKS ? DEEP + a->t * 5 / 4 : DEEP, turn = 4, x = styx.x >> 8, c; u32 image;
    styx_on_screen(a->x, a->z, 0, &u, &v); if (u < F(-60) || u > F(380)) return;
    colors = styx_shade(a->z);
    if (a->does == WAITS) { colors = 0x304838; draw_sized((u32)(E_RING + ((a->t >> 3) & 1)), u, v, STILL | LIGHT, size / 2, size / 3); colors = 0x808080; return; }       /* Something is down there */
    if (a->does == BURNS) {
        static const s16 AT[7][3] = { { 0, 0, 340 }, { -230, 90, 290 }, { 250, -60, 300 }, { -440, -120, 240 }, { 460, 130, 230 }, { -110, -260, 260 }, { 130, 240, 270 } }; s32 i, f = a->hp - a->t < 60 ? a->hp - a->t : a->t < 30 && a->hp < 999 ? 2 * a->t : 60, far_ = before(a->z); u32 c;
        c = (u32)max_(40, min_(128, (STYX_SIGHT - far_) * 14 >> 10)) * (u32)f / 60; colors = c << 16 | (c * 9 / 16) << 8 | c / 4; draw_sized(E_LAMP, u, v, STILL | LIGHT, size * 3 + (si(a->t * 5) >> 12), size); colors = c << 16 | c << 8 | c;
        for (i = far_ > 9000 ? 3 : 6; i >= 0; i--) { s32 p, q; if (far_ + AT[i][1] < NEAR_END) continue; styx_on_screen(a->x + AT[i][0], a->z + AT[i][1], 0, &p, &q); draw_sized((u32)(E_FLAME + ((a->t + a->c) / 4 + 2 * i) % FLAMES), p, q, STILL | LIGHT | (i < 3 ? MUST : 0), size * AT[i][2] / 256 * f / 60 + 1, size * AT[i][2] / 200 * f / 60 + 1); }
        return;
    }
    { u32 c = colors; colors = (c & 0xFF) * 0x1830 >> 7 & 0xFFFF; colors = (colors & 0xFF00) | (c & 0xFF) * 0x38 >> 7; if (styx.way) colors = ((c & 0xFF) * 0x40 >> 7) << 16 | ((c & 0xFF) * 0x20 >> 7) << 8; draw_sized((u32)(E_RING + ((a->t >> 4) & 1)), u, v, STILL | LIGHT, size * 3 / 4, size / 2); colors = c; }       /* The water round him */
    if (a->does == DRIFTS || a->does == FLOATS) {
        s32 bob = si(a->t * 3) >> 15;
        if (a->does == DRIFTS) { wet((u32)(E_GOODS + a->kind), u, v, size, 9 + bob, STILL | MUST); if (a->lit > 0) wet((u32)(E_GOODS + a->kind), u, v, size, 9 + bob, STILL | LIGHT); }
        else { colors = 0x808080; draw_sized(E_RING + 1, u, v, STILL | LIGHT, size, size); draw_sized((u32)(E_ICON + a->kind), u, v - (10 + bob) * size * 128, STILL | MUST, size, size); }
        return;
    }
    if (a->pop) {
        s32 s = SWELL[a->pop][0] * size >> 8, t = SWELL[a->pop][1] * size >> 8;
        wet(FOE_POP[a->look][1], u, v, size, DEEP, STILL | MUST); draw_sized(FOE_POP[a->look][0], u + (a->pop & 2 ? F(1) : 0), v - (NECK[a->look] - DEEP) * size * 128, STILL | MUST, s, t); return;
    }
    if (a->does == WADES) turn = abs_(x - a->x) * 2 < before(a->z) - HE_STANDS ? 4 : x > a->x ? 3 : 5; else if (a->does == HOLDS) turn = x > a->x ? 2 : 6;
    if (a->does == RISES) deep = DEEP + (27 - a->t) * 2;
    c = a->does == SINKS && a->look < SMOOTH ? a->c * (DYING - 1) / 13 : a->c;
    image = a->does == SINKS && a->headless ? FOE_POP[a->look][2] + (u32)(c >> 16) : look_image(a->look, a->does == SINKS ? DIE : a->does == HOLDS ? ATTACK : RUN, a->does == RISES ? 128 : (u32)turn * 32, c, 0);
    wet(image, u, v, size, deep, STILL | MUST); if (a->lit > 0) wet(image, u, v, size, deep, STILL | LIGHT);
}
static void draw_dart(const dart_t *s)
{
    s32 u, v, u1, v1, size = styx_size(s->z), t;
    styx_on_screen(s->x, s->z, 380, &u, &v); styx_on_screen(s->x + s->vx, s->z + s->vz - STYX_SPEED, 380, &u1, &v1); t = angle(u1 - u, v1 - v); size = max_(110, size); colors = 0x808080;
    if (s->side && !s->gun) draw_sized((u32)(E_NEEDLE + ((t + 8) >> 4 & 15)), u, v, STILL | MUST, size, size);
    else if (s->gun == ROCKET) draw_sized((u32)(E_MISSILE + ((t + 8) >> 4 & 15)), u, v, STILL | MUST, size, size);
    else if (s->gun == PUMP) draw_sized((u32)(E_AIR + min_(3, (30 - s->left) / 8)), u, v, STILL | MUST, size, size);
    else draw_sized((u32)(E_BULLET + ((t + 4) >> 3 & 31)), u, v, STILL | LIGHT | MUST, size, size);
}
static void banks_burn(void)                        /* The second crossing: fires on both banks, and their light on the water */
{
    s32 k, side, z0 = (styx.z + 1900) / 3072 * 3072 + 3072;
    for (k = 4; k >= 0; k--) for (side = -1; side < 2; side += 2) {
        s32 z = z0 + 3072 * k, n = z / 3072 * 2 + (side > 0), u, v, i, size; u32 c;
        if ((n * 7 + n / 3) % 5 > 2 || before(z) > STYX_SIGHT - 1500 || before(z) < NEAR_END + 300) continue;
        size = styx_size(z); c = (u32)max_(40, min_(128, (STYX_SIGHT - before(z)) * 14 >> 10));
        styx_on_screen(side * 1750, z, 0, &u, &v); colors = (c * 3 / 4) << 16 | (c * 3 / 8) << 8 | c / 8; draw_sized(E_LAMP, u, v, STILL | LIGHT, size * 3, size * 3 / 4);
        colors = c << 16 | c << 8 | c;
        for (i = before(z) > 9000; i < 3; i++) { styx_on_screen(side * (2250 + 190 * (i % 2)), z + 150 * i - 150, 175, &u, &v); draw_sized((u32)(E_FLAME + ((s32)(now_ >> 2) + 2 * i + n) % FLAMES), u, v, STILL | LIGHT, size * (4 + i) / 4, size * (5 + (n + i) % 3) / 4); }
    }
    colors = 0x808080;
}
static void river_draw(s32 near_side)               /* From far to near: first those before him, then, with near_side, those beside and behind */
{
    static u8 o[AFLOATS]; s32 i, k, n = 0;
    if (styx.way && !near_side) banks_burn();
    for (i = 0; i < AFLOATS; i++) if (afloat[i].on && (before(afloat[i].z) < HE_STANDS) == near_side) { for (k = n++; k && afloat[o[k - 1]].z < afloat[i].z; k--) o[k] = o[k - 1]; o[k] = (u8)i; }
    for (i = 0; i < n; i++) draw_afloat(&afloat[o[i]]);
    for (i = 0; i < DARTS; i++) if (dart[i].on && (before(dart[i].z) < HE_STANDS) == near_side) draw_dart(&dart[i]);
    colors = 0x808080;
}
