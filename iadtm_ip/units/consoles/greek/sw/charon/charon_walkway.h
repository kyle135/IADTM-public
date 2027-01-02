/* Author: Kyle D. Gilsdorf */
/* The walkway from the hospital's second floor to its other building. Part of charon.c, after charon_backdrop.h.
   Nobody is on it and nobody speaks: he walks, it rains, and there is the city. art/charon_walkway.py draws it, 1,600 by 480 dots.
   It is a place of its own, not on the map: g.x and g.y are units from its upper left corner. The city behind it is
   charon_city.h's. */
#define SPAN_LONG       800
#define SPAN_UP         175                         /* How near to the railing he gets, and how near to the edge */
#define SPAN_DOWN       212
#define SPAN_OUT        F(773)                      /* The middle of the other building's door */
#define SPAN_FADES      32
#define SPAN_TWELVE     130                         /* On the way back the clock in the city strikes, once: the only sound here but the wind (the author, 2027-01-01) */
#define SPAN_IN         F(27)                       /* And of the door he came from */
static struct { s32 wind, left, back; } span;       /* How it blows: 65536 is a gale; since when he is through the door; and whether he is on his way back */
#define SPAN_TO         (span.back ? SPAN_IN : SPAN_OUT)

static void dark(s32 n);
static void span_begin(s32 back)
{
    s32 i; span.back = back;
    for (i = 0; i < FOES; i++) foe[i].on = 0;
    for (i = 0; i < (s32)N(shot); i++) shot[i].on = 0;
    for (i = 0; i < FXS; i++) fx[i].on = 0;
    for (i = 0; i < (s32)N(label); i++) label[i].t = 99;
    for (i = 0; i < (s32)N(flung); i++) flung[i].on = 0;
    colors_to(16 * DYE_WALKWAY, WALKWAY_PALETTE, 256);
    g.mode = SPANS; g.since = g.t; g.x = back ? SPAN_OUT : SPAN_IN; g.y = F(SPAN_UP); g.cx = back ? F(SPAN_LONG - 160) : F(160); g.cy = F(120); g.z = F(1); g.aim = 4; g.recoil = 99; g.phase = 0; g.stand = 0;
    g.title = 0; g.lethe = g.lyssa = g.shake = g.lids = g.lit = g.kills = g.chain = g.news_t = 0; g.safe = 0; span.wind = 0; span.left = 0;
}
static void span_ends(void)                         /* On the third floor, which is the other building's; or on the second again */
{
    colors_to(16 * DYE_WALKWAY, PALETTE + 16 * DYE_WALKWAY, 256);
    g.mode = PLAYS; g.since = g.t; g.y = U((span.back ? 3 : 2) * FLOOR + 212); change_floor(span.back ? 2 : 3); g.came = 0; g.x = g.cx = F(span.back ? BRIDGE_DOOR_X : CAME_X); g.cy = g.y; g.z = F(1.5); g.aim = 4; g.safe = 90;
    for (; g.head != g.tail; ) { s32 old = g.field_new; field_more(1); if (g.field_new != old) break; }
}
static s32 span_low(s32 x)                          /* Where the edge has broken off he keeps away from it */
{
    s32 a = max_(0, max_(F(336) - x, x - F(394))), b = max_(0, max_(F(598) - x, x - F(678)));       /* How far it is to each; he goes round them in good time */
    if (span.back) { s32 c = max_(0, max_(F(204) - x, x - F(271))), d = max_(0, max_(F(412) - x, x - F(484))); a = min_(a - a / 4 + F(8), min_(c - c / 4 + F(5), d - d / 4)); return min_(F(SPAN_DOWN), F(186) + min_(a, b - b / 4)); }
    return min_(F(SPAN_DOWN), min_(F(194) + a - a / 4, F(186) + b - b / 4));
}
static void span_step(void)
{
    s32 t = (s32)(g.t - g.since), v = F(1.25), go = -1, old = g.phase, to;
    span.wind = F(.55) + (si(t) >> 2) + (si(t * 3 + 40) >> 3);
    if (span.back && t == SPAN_TWELVE) heard(S_TOLL, g.x, g.y);
    if (span.left) { if (++span.left > SPAN_FADES) span_ends(); return; }
    if (t > 14) go = of_pad(PAD_UP, PAD_DOWN, PAD_LEFT, PAD_RIGHT);
    g.go = go; g.vx = g.vy = 0; g.recoil++;
    if (go >= 0) {
        if (go != g.aim && g.t % 3 == 0) g.aim = turn_to(g.aim, go);
        g.vx = mul(v, si(go * 32)); g.vy = -mul(mul(v, SI), co(go * 32)); if (g.vx > 0) g.vx -= mul(span.wind, F(.3)); else if (g.vx < 0) g.vx -= mul(span.wind, F(.1));       /* It blows against him, and helps him back */
        g.phase += F(.4); if (g.phase >= F(12)) g.phase -= F(12);
        g.stand = 0; if ((old >= F(6)) != (g.phase >= F(6))) dust(g.x, g.y, 1, E_DUST12, F(.2));
    } else g.stand++;
    g.x = max_(F(14), min_(F(SPAN_LONG - 14), g.x + g.vx));
    to = span_low(g.x); g.y = max_(F(SPAN_UP), min_(g.y + g.vy, max_(to, g.y - F(1.2)))); if (g.y > to) g.y = max_(to, g.y - F(1.2));
    g.back = 0;
    if (abs_(g.x - SPAN_TO) < F(14) && g.y <= F(SPAN_UP) && go >= 0 && (go < 2 || go > 6)) span.left = 1;
    for (to = 0; to < FXS; to++) if (fx[to].on && ++fx[to].t >= fx[to].ticks * fx[to].frames) fx[to].on = 0;
    to = max_(F(160), min_(F(SPAN_LONG - 160), g.x + (span.back ? -F(24) : F(24)))); g.cx += (to - g.cx) / 24;
}
static u32 span_demo(void)
{
    if (abs_(g.x - SPAN_TO) < F(5)) return PAD_UP;
    if (span.back) return PAD_LEFT | (g.x < F(100) ? g.y > F(SPAN_UP + 8) ? PAD_UP : 0 : g.y < F(182) ? PAD_DOWN : 0);
    if (g.x > F(700)) return PAD_RIGHT | (g.y > F(SPAN_UP + 8) ? PAD_UP : 0);
    return PAD_RIGHT | (g.y < F(184) ? PAD_DOWN : 0);
}
static void span_piece(s32 i, s32 x0, u32 how)
{
    const s16 *p = span.back ? WALKWAY_AGAIN[i] + 1 : WALKWAY_AT[i]; s32 x = p[0] - x0; u32 image = span.back ? (u32)(u16)WALKWAY_AGAIN[i][0] : (u32)(E_WALKWAY + i);
    if (x >= 640 || x + (s32)(IMAGES[4 * image + 1] & 0xFFFF) < 0) return;
    draw_at(image, x, p[1], STILL | how);
}
static void on_the_span(void)                       /* Everything; what is drawn first is furthest away */
{
    s32 i, n, t = (s32)(g.t - g.since), x0, dim;
    g.cy = F(120); view_x = g.cx; view_y = F(120); g.z = F(1); x0 = (g.cx >> 15) - 320;
    for (i = 0; i < 3; i++) {                       /* Clouds, the lower the faster: they go with the wind */
        s32 w = 640, x = (i * 411 - t * (3 + 2 * i) / 8 - x0 * (i + 1) / 8) % (640 + w); if (x < 0) x += 640 + w;
        n = cmds; draw_sized(E_SPAN_CLOUD, U(x - w) / 2, U(8 + 46 * i) / 2, STILL, 512, 512); if (n < cmds) cmd[n].alpha = (u8)(14 - 2 * i);
    }
    for (i = 0; i < (span.back ? (s32)N(WALKWAY_AGAIN) : WALKWAY_N); i++) span_piece(i, x0, MUST);
    for (i = 0; i < 9; i++) {                       /* Where drops land */
        u32 k = (u32)(t / 5 * 9 + i) * 2654435761u; s32 x = (s32)(k >> 8) % 640, y = 342 + (s32)(k >> 20) % 88;
        block_(x - t % 5, y, 2, 1, 0x8C98A4, 10, STILL); block_(x + t % 5 + 1, y, 2, 1, 0x8C98A4, 10, STILL);
    }
    draw(E_SHADE22, g.x + F(2), g.y + F(1), 0); if (!span.left) him();
    for (i = 0; i < FXS; i++) if (fx[i].on && fx[i].t >= 0) draw_fx(&fx[i]);
    for (i = 0; i < 44; i++) {
        s32 fall = t * (17 + i % 5) + i * 173, y = fall % 510, x = (i * 211 + fall / 510 * 97 - y * 3 / 4 - x0 / (1 + (i & 1))) % 660;
        n = cmds; draw_at(E_SPAN_RAIN, x < 0 ? x + 660 : x, y - 24, STILL); if (n < cmds) cmd[n].alpha = (u8)(6 + i % 6);
    }
    dim = span.left ? span.left * 256 / SPAN_FADES : 256 - t * 256 / SPAN_FADES; dark(dim);
    if (g.demo && !watch) words(B_DEMO, 160, 30);
}
