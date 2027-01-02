/* Author: Kyle D. Gilsdorf */
/* Level 3 of Charon, ONE OVERHEAD WAY: its first floor, with the dock, the line and the lift. Part of charon.c, after charon_road.h.
   On the map it is one more floor, below the road. What is made of whom is in doc/STORY.md; art/charon_works.py draws it.
   Each machine makes its maker's people, until it is stopped; Ara's makes none, she has others watch. */
#define MACHINE_HP      26                          /* Hits of a rifle */
#define BELT_V          F(.62)                      /* Units a picture, while the line runs */
#define MACHINE_MID(i)  (MACHINE_X + MACHINE_EACH * (i) + MACHINE_WIDE / 2)
static const struct { s16 at; signed char side; const char *who; } SHIFT[] = {    /* As the road's WAVE */
    { 0, 1, "abl" }, { 90, 0, "ylb" }, { 190, 1, "abb" }, { 330, 1, "bba" }, { 470, 0, "abb" }, { 620, 1, "bbab" }, { 760, 0, "bbab" } };
static const char MAKES[MACHINES + 1] = "lyeka";
static struct { const char *who; s32 wave, side, wait, quiet, left, next, run, moved, open, shut; s16 hp[MACHINES]; } works;

static void works_ends(void)
{
    if (!works.who) return;
    colors_to(16 * DYE_WORKS, PALETTE + 16 * DYE_WORKS, 256); works.who = 0;
}
static void works_begin(void)                       /* From the river, with what he has on him */
{
    s32 i, arm = g.arm, ammo = g.ammo; u32 score = g.score, debt = g.debt, cost = g.cost, demo = g.demo;
    begin(); g.arm = arm; g.ammo = ammo; g.score = g.shown = score; g.debt = debt; g.cost = cost; g.demo = demo; g.dressed = 1;
    colors_to(16 * DYE_WORKS, WORKS_PALETTE, 256);
    works.who = ""; works.wave = 0; works.side = 1; works.wait = 90; works.quiet = 0; works.left = MACHINES; works.next = 200; works.run = 256; works.moved = 0; works.open = 0; works.shut = 0;
    for (i = 0; i < MACHINES; i++) works.hp[i] = MACHINE_HP;
    wake(F(118), U(WORKS_Y + 196)); g.aim = 4; fade[R_WORKS] = 0; g.lit_rooms[R_WORKS >> 5] |= 1u << (R_WORKS & 31); title(B_WORKS);
}
static s32 works_shot(s32 x, s32 y, s32 harm)       /* A shot of his, where the wall begins: whether there is a machine that runs */
{
    s32 i, u = x >> 16;
    if (!ON_WORKS || y + F(16) >= U(WORKS_Y + 175)) return 0;
    for (i = 0; i < MACHINES; i++) if (works.hp[i] > 0 && abs_(u - MACHINE_MID(i)) < MACHINE_WIDE / 2 + 3) break;
    if (i == MACHINES) return 0;
    works.hp[i] = (s16)(works.hp[i] - harm); if (rnd() & 1) heard(S_CLANK, x, y);
    if (works.hp[i] > 0) return 1;
    works.hp[i] = 0; works.left--; earn(500, x, U(WORKS_Y + 150), 0); burst(U(MACHINE_MID(i)), U(WORKS_Y + 166), 1);      /* The wall is between him and that */
    if (i == 0 || i == 3) come('i', U(MACHINE_MID(i)), U(WORKS_Y + 180));                     /* Who was in it */
    if (!works.left) { title(B_HALTED); works.who = "bbabb"; works.side = 0; works.wait = 90; works.wave = N(SHIFT); }
    return 1;
}
static s32 on_belt(s32 x, s32 y)                    /* 1: on the upper one, which goes right; -1: on the lower one, which goes left */
{
    y -= U(WORKS_Y);
    if (x > U(UPPER_X + 12) && x < U(UPPER_X + BELT_LONG - 14) && y < U(UPPER_Y + UPPER_DEEP + 2)) return 1;
    return x > U(LOWER_X + 14) && x < U(LOWER_X + BELT_LONG - 12) && y > U(LOWER_Y) && y < U(LOWER_Y + LOWER_DEEP + 2) ? -1 : 0;
}
static void carried(void)                           /* All that stands or lies on a belt */
{
    s32 i, v = mul(BELT_V, works.run << 8), was = works.moved >> 16, k;
    if (!v) return;
    works.moved += v;
    if (g.mode == PLAYS && (k = on_belt(g.x, g.y)) != 0) { g.x += k * v; keep(&g.x, &g.y, 7); }
    for (i = 0; i < FOES; i++) {
        foe_t *a = &foe[i];
        if (!a->on) continue;
        if ((k = on_belt(a->x, a->y)) == 0) continue;
        a->x += k * v; if (!a->down) keep(&a->x, &a->y, 6); else if (!on_belt(a->x, a->y)) a->on = 0;
    }
    for (i = 0; i < (s32)N(drop); i++) if (drop[i].on && (k = on_belt(drop[i].x, drop[i].y)) != 0) { drop[i].x += k * v; drop[i].x0 += k * v; drop[i].x1 += k * v; }
    for (i = 0; i < MARKS; i++) if (mark[i].image && (k = on_belt(mark[i].x, mark[i].y)) != 0) { mark[i].x += k * v; if (!on_belt(mark[i].x, mark[i].y)) mark[i].image = 0; }
    k = (works.moved >> 16) - was; if (works.moved >= F(BELT_SLAT * 480)) works.moved -= F(BELT_SLAT * 480);
    for (i = WORKS_GOODS; i < GOODS_N; i++) {       /* Deliveries: what is shot comes again */
        crate[i].x = (s16)(crate[i].x - k);
        if (crate[i].x < LOWER_X + 12) { crate[i].x = (s16)(crate[i].x + BELT_LONG - 24); crate[i].hp = 3; crate[i].kind = (u8)below(3); }
    }
}
static void shift(void)
{
    s32 i, n = 0, left = alive(), who;
    works.quiet = left ? 0 : works.quiet + 1;
    if (*works.who) { if (--works.wait <= 0) { works.wait = 14; i = works.side ? works.side : below(2) ? 1 : -1; comes(*works.who++, i); } }
    else if (works.wave < (s32)N(SHIFT) && ((left <= 2 && g.x >> 16 >= SHIFT[works.wave].at) || works.quiet > 420)) {
        works.who = SHIFT[works.wave].who; works.side = SHIFT[works.wave].side; works.wait = 1; if (works.wave == 3) title(B_HALT);
        works.wave++; works.quiet = 0;
    }
    if (works.left && --works.next <= 0) {          /* One of those that run, and that he can see */
        works.next = 190 + below(110); who = below(MACHINES);
        for (i = 0; i < MACHINES && left < 6; i++, who = who == MACHINES - 1 ? 0 : who + 1) if (works.hp[who] > 0 && abs_(U(MACHINE_MID(who)) - g.x) < F(190)) { come(MAKES[who], U(MACHINE_MID(who)), U(WORKS_Y + 178)); heard(S_DING, U(MACHINE_MID(who)), U(WORKS_Y + 178)); break; }
    }
    works.run = max_(0, min_(256, works.run + (works.left ? 4 : -3))); carried();
    if (g.t % 8 == 0) { n = U(MACHINE_MID(2) + 14 + below(28)); puff(E_BURNS, 6, 4, n, U(WORKS_Y + 158 - (s32)(g.t / 8 % 3) * 14), 0, F(-.35), 1, 0); }
    if (!works.left && !*works.who && !left && g.mode == PLAYS && !works.open) { works.open = 1; title(B_HERE); heard(S_DING, U((DOORS_X0 + DOORS_X1) / 2), U(WORKS_Y + 170)); }
    if (works.open) works.open = min_(256, works.open + 5);
    if (works.open == 256 && g.mode == PLAYS && g.x > U(DOORS_X0 + 8) && g.x < U(DOORS_X1 - 8) && g.y < U(WORKS_Y + 184)) {
        if (++g.lift >= LIFT_WAITS) { g.lift = 0; g.lids = 0; g.score += 5000; g.mode = CLEAR; g.since = g.t; g.way = 2; }
    } else g.lift = 0;
}
static u32 works_demo(u32 up, u32 down, u32 left, u32 right, u32 at_up)       /* What somebody does who wants to get on */
{
    s32 i, best = F(4000), d, x = -1, y = U(WORKS_Y + 214); u32 out = 0;
    if (g.x < U(LINE_FROM) && works.wave < 3) return 0;
    for (i = 0; i < MACHINES; i++) if (works.hp[i] > 0 && (d = abs_(U(MACHINE_MID(i)) - g.x)) < best) { best = d; x = U(MACHINE_MID(i)); }
    if (x < 0) { if (!works.open) return 0; x = U((DOORS_X0 + DOORS_X1) / 2); if (abs_(x - g.x) < F(9)) y = U(WORKS_Y + 177); }
    if (abs_(g.y - y) > F(4)) out |= g.y > y ? up : down;
    if (abs_(g.x - x) > F(5)) return out | (g.x > x ? left : right);
    return works.left ? out | at_up : out;
}

/* ---- What is seen of it ---- */
static void belt(u32 image, s32 x, s32 y, s32 moved)        /* Its slats, from a slat before its left end on, and what it goes into at both ends */
{
    s32 i, long_ = 2 * BELT_LONG / 3;
    for (i = 0; i < 3; i++) draw_at(image, 2 * x + long_ * i + moved, 2 * (WORKS_Y + y), MUST);
}
static void works_back(void)
{
    s32 i, half = 2 * (40960 / (g.z >> 8) + 8), left = view_x / 32768 - half, right = view_x / 32768 + half, at = (works.moved >> 15) % BELT_SLAT, w;
    for (i = 0; i < 5; i++) if (WORKS_PIECE * (i + 1) > left && WORKS_PIECE * i < right) draw_at((u32)(E_WORKS + i), WORKS_PIECE * i, 2 * WORKS_Y, MUST);
    belt(E_SLATS, UPPER_X, UPPER_Y, at - BELT_SLAT / 2); belt(E_SLATS2, LOWER_X, LOWER_Y, BELT_SLAT / 2 - at);
    for (i = 0; i < 30; i++) {                      /* What is made: by whom shows where it is */
        s32 x = (i * 76 + (works.moved >> 15)) % (2 * BELT_LONG - 20) + 2 * UPPER_X + 6, who = max_(0, min_(MACHINES - 1, (x / 2 - MACHINE_X + 20) / MACHINE_EACH));
        if (x > left - 12 && x < right) draw_at((u32)(E_BOTTLE + who), x, 2 * (WORKS_Y + UPPER_Y) + 4 + i * 7 % 13, 0);
    }
    for (i = 0; i < 2; i++) { draw_at(E_BELT_END, 2 * (UPPER_X + BELT_LONG * i) - 20, 2 * (WORKS_Y + UPPER_Y), MUST); draw_at(E_BELT_END, 2 * (LOWER_X + BELT_LONG * i) - 20, 2 * (WORKS_Y + LOWER_Y), MUST); }
    for (i = 0; i < MACHINES; i++) if (!works.hp[i]) draw_at((u32)(E_STOPPED + i), 2 * (MACHINE_X + MACHINE_EACH * i), 2 * WORKS_Y + MACHINE_TOP, MUST);
    w = max_(12, 256 - works.open);                 /* The doors fold up, each to its side */
    draw_sized(E_PULLED, U(DOORS_X0), U(WORKS_Y + DOORS_TOP / 2), MUST, w, 256); draw_sized(E_PULLED + 1, U(DOORS_X1) - (DOORS_X1 - DOORS_X0) * w * 128, U(WORKS_Y + DOORS_TOP / 2), MUST, w, 256);
}
static void works_bar(void)                         /* A lamp for each machine: lit while it runs */
{
    static const u32 ink[MACHINES] = { 0x62161A, 0x16504A, 0x78380C, 0x6A6214, 0x402A3C }; s32 i;
    if (!ON_WORKS) return;
    for (i = 0; i < MACHINES; i++) { block_(428 + 40 * i, 30, 34, 18, 0x0A080B, 16, STILL); block_(430 + 40 * i, 32, 30, 14, works.hp[i] ? ink[i] : 0x16161A, 16, STILL); }
}
