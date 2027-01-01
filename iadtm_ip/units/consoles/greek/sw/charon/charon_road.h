/* Author: Kyle D. Gilsdorf */
/* Level 2 of Charon, the road: who comes, who runs, and what is seen of the street. Part of charon.c, after scene().
   On the map it is one more floor, below the hospital's, that no lift goes to. It has colours of its own, art/charon_road.py. */
#define ROAD_X          F(1040)
#define BURNS_FOR       110                         /* Twice as many pictures, and somebody on fire is dead */
#define CARRIAGES       8
#define TRAIN_LONG      4600                        /* Texels from one train to the next */
#define DROPS_OF_RAIN   60
static const struct { s16 at; signed char side; const char *who; } WAVE[] = {     /* How far he has come; from the right, the left or both; who */
    { 0, 1, "ss" }, { 130, 1, "sgs" }, { 230, 0, "gggs" }, { 320, 1, "mmm" }, { 410, 0, "ssfg" }, { 500, 1, "mmsl" }, { 590, 0, "ggyyg" }, { 680, 1, "mmfss" },
    { 770, 0, "rrmmk" }, { 850, 1, "ffssg" }, { 920, 0, "mmmmgg" }, { 960, 0, "ssfmmrr" } };
static struct { const char *who; s32 wave, side, wait, walker, quiet, flash, seen; } road;

static void road_ends(void)                         /* The hospital's colours again */
{
    if (!road.who) return;
    colors_to(16 * DYE_ROAD, PALETTE + 16 * DYE_ROAD, 256); road.who = 0; lab.state = LAB_NONE;
}
static void road_begin(void)                        /* From the river, with what he has on him */
{
    s32 arm = g.arm, ammo = g.ammo; u32 score = g.score, debt = g.debt, cost = g.cost, demo = g.demo;
    begin(); g.arm = arm; g.ammo = ammo; g.score = g.shown = score; g.debt = debt; g.cost = cost; g.demo = demo;
    colors_to(16 * DYE_ROAD, ROAD_PALETTE, 256);
    lab.state = LAB_NONE; road.who = ""; road.wave = 0; road.side = 1; road.wait = 90; road.walker = 60; road.quiet = road.flash = 0; road.seen = 256;
    wake(F(40), U(ROAD_Y + 255)); g.aim = 2; fade[R_ROAD] = 0; g.lit_rooms[R_ROAD >> 5] |= 1u << (R_ROAD & 31); title(B_ROAD);
}
static void comes(s32 who, s32 side)                 /* From where nobody looks */
{
    s32 k, x = view_x + side * F(182), y;
    if (x < F(14) || x > ROAD_X - F(18)) x = view_x - side * F(182);
    for (k = 0; k < 30; k++) {
        y = U(ROAD_Y + 180 + below(136));
        if (!blocked(cell(x), cell(y))) { come(who, x, y); return; }
    }
}
static void street(void)
{
    s32 i, n = 0, left = alive();
    for (i = 0; i < FOES; i++) n += foe[i].on && foe[i].kind == BYSTANDER && foe[i].act != DIE;
    if (--road.walker <= 0 && !lab_alive() && lab.state != LAB_DIES) {                       /* People who only want to get away */
        road.walker = 110 + below(150);
        i = below(2) ? 1 : -1; if (n < 4) comes(below(3) ? 'p' : 'w', i);
    }
    road.quiet = left ? 0 : road.quiet + 1;
    if (*road.who) {
        if (--road.wait <= 0) { road.wait = 14; i = road.side ? road.side : below(2) ? 1 : -1; comes(*road.who++, i); }
    } else if (road.wave < (s32)N(WAVE)) {
        if ((left <= 2 && g.x >> 16 >= WAVE[road.wave].at) || road.quiet > 420) {
            road.who = WAVE[road.wave].who; road.side = WAVE[road.wave].side; road.wait = 1; if (road.wave == 3) title(B_HELP);
            road.wave++; road.quiet = 0;
        }
    } else if (!lab.state) {
        if (((left <= 2 && g.x >> 16 >= 780) || road.quiet > 420) && g.mode == PLAYS) lab_comes();
    } else if (lab.state == LAB_WRECK && !left && !g.ker_there) { drop_t *d = leave(KER, KER2_X, KER2_Y); d->x1 = d->x0; d->y1 = d->y0; d->stays = 1; g.ker_there = 1; }      /* The way on is the same as out of the hospital */
    lab_step();
    if (g.t % 700 == 460 || g.t % 700 == 470) { road.flash = 6; if (g.t % 700 == 470) heard(S_STOMP, g.cx, g.cy); }
    else if (road.flash) road.flash--;
    if (g.t % 9 == 0) puff(E_FLAME, FLAMES, 4, U(WRECK_X - 20 + (s32)(g.t / 9 % 5) * 9), U(WRECK_Y - 8 - (s32)(g.t / 9 % 3) * 5), 0, F(-.35), 1, 0);
    n = g.x > U(BRIDGE_X0 - 16) && g.x < U(BRIDGE_X1 + 16);                                  /* Under the bridge: one sees through it */
    for (i = 0; i < FOES && !n; i++) n = foe[i].on && foe[i].sees && foe[i].act != DIE && foe[i].x > U(BRIDGE_X0) && foe[i].x < U(BRIDGE_X1);
    road.seen = max_(80, min_(256, road.seen + (n ? -12 : 8)));
}
static void flames(foe_t *a, foe_t *prey, s32 old)  /* What a burner does: all in front of him */
{
    s32 i, x = a->x + U(HAND[a->turn][0]), y = a->y + U(HAND[a->turn][1]) - 22 * UP, at = angle(si(a->turn * 32), -mul(co(a->turn * 32), SI)), hits = (old < F(5) && a->c >= F(5)) || (old < F(8) && a->c >= F(8)), t;
    if (a->c < F(3) || a->c > F(10)) return;
    if (old < F(3)) heard(S_FLAMER, x, y);
    if (g.t & 1) { t = at + below(17) - 8; puff(E_FLAME, FLAMES, 4, x, y + F(8), mul(F(4.2), co(t)), mul(F(4.2), si(t)), 1, 0); }
    if (!hits) return;
#define IN_IT(u, v) (far((u) - a->x, (v) - a->y) < F(84) && ((angle((u) - a->x, (v) - a->y) - at + 22) & 255) < 45)
    if (IN_IT(g.x, g.y) && (g.lethe <= 0 || !prey)) hurt_him(KIND[BURNER].harm, 2);
    g.busy_by = 3;
    for (i = 0; i < FOES; i++) {
        foe_t *b = &foe[i];
        if (!b->on || b->act == DIE || KIND[b->kind].side == KIND[BURNER].side || !IN_IT(b->x, b->y)) continue;
        if (b->kind == BYSTANDER) { if (!b->fire) b->fire = 1; } else hurt(b, 2, a->x, a->y);
    }
    g.busy_by = 0;
#undef IN_IT
}
static void flees(foe_t *a)                         /* Whoever lives here. a->lx: which way out, a->ly: round what is in the way, or where to when on fire; a->rest: for how long */
{
    s32 i, d, best = F(110), sx, sy = 0, v, x = a->x, y = a->y; const foe_t *q = 0;
    if (!a->lx) a->lx = a->x < view_x ? F(1) : F(-1);
    if (a->lit > 0) a->lit--;
    a->x += a->px; a->y += a->py; a->px = a->px * 13 / 16; a->py = a->py * 13 / 16;
    if (a->rest > 0) a->rest--;
    if (a->fire) {
        if (g.t & 1 && ++a->fire > BURNS_FOR) { g.busy_by = 3; hurt(a, a->hp, a->x, a->y + F(9)); g.busy_by = 0; heard(S_CRY, a->x, a->y); return; }
        if (g.t % 5 == 0) { d = between(F(-7), F(7)); puff(E_FLAME, FLAMES, 4, a->x + d, a->y - F(8) - U(a->fire % 4 * 5), a->vx / 2, F(-.5), 1, 0); }
        if (a->act == ATTACK) { a->act = RUN; a->c = 0; }
        if (!a->rest) { a->rest = (s16)(16 + below(26)); a->ly = below(256); }
        sx = co(a->ly) + a->lx / 2; sy = si(a->ly);
    } else {
        if (a->act == ATTACK) {                     /* Down, with the arms over the head */
            a->vx = a->vy = 0; a->c = min_(F(11), a->c + F(.3)); if (!a->rest) { a->act = RUN; a->c = 0; }
            return;
        }
        for (i = 0; i < FOES; i++) if (foe[i].on && foe[i].act != DIE && foe[i].kind != BYSTANDER && (d = far(foe[i].x - a->x, foe[i].y - a->y)) < best) { best = d; q = &foe[i]; }
        sx = a->lx;
        if (q) { v = angle(a->x - q->x, a->y - q->y); sx += co(v); sy += si(v); if (best < F(40) && below(30) == 0) { a->act = ATTACK; a->c = 0; a->rest = (s16)(60 + below(60)); heard(S_CRY, a->x, a->y); return; } }
        if (a->rest) sy += a->ly;
    }
    v = angle(sx, sy); d = way(sx, sy); if (a->turned > 0) a->turned--;
    if (d != a->turn && !a->turned) { a->turn = (u8)turn_to(a->turn, d); a->turned = 3; }
    a->vx = mul(KIND[BYSTANDER].v, co(v)); a->vy = mul(mul(KIND[BYSTANDER].v, si(v)), SI); a->x += a->vx; a->y += a->vy; keep(&a->x, &a->y, 6);
    if (!a->fire && !a->rest && far(a->x - x, a->y - y) < F(.5)) { a->rest = 50; a->ly = (a->y >> 16) < ROAD_Y + 250 ? F(1.5) : F(-1.5); }
    a->c += KIND[BYSTANDER].v * 12 / KIND[BYSTANDER].stride; if (a->c >= F(12)) a->c -= F(12);
    if (abs_(a->x - view_x) > F(230) || a->x < F(12) || a->x > ROAD_X - F(14)) a->on = 0;
}

/* ---- What is seen of it ---- */
static void pieces(u32 image, s32 y, s32 left, s32 right)
{
    s32 i;
    for (i = 0; i < 5; i++) if (ROAD_PIECE * (i + 1) > left && ROAD_PIECE * i < right) draw(image + (u32)i, (ROAD_PIECE * i) << 15, (2 * ROAD_Y + y) << 15, MUST);
}
static void street_back(void)                       /* The city, the train before it, the houses, the ground */
{
    s32 i, half = 2 * (40960 / (g.z >> 8) + 8), left = view_x / 32768 - half, right = view_x / 32768 + half, train = (s32)(now_ * 5 % TRAIN_LONG);
    pieces(E_CITY_BACK_ROAD, CITY_TOP, left, right);
    for (i = 0; i < CARRIAGES; i++) {
        s32 x = train - 212 * i - 210, burns = i == 2 || i == 3 || i == 6;
        if (x > left - 212 && x < right) draw(burns ? E_BURNS + (((now_ >> 2) + (u32)i) & 3) : (u32)E_TRAIN, x * 32768, (2 * ROAD_Y + RAIL_Y - 66) << 15, MUST);
    }
    pieces(E_HOUSE_ROAD, HOUSE_TOP, left, right); pieces(E_GROUND_ROAD, GROUND_TOP, left, right);
    for (i = 0; i < (s32)N(ROAD_FIRE); i++) { s32 z = 700 + (si((s32)now_ * 9 + 90 * i) >> 10); draw_sized(E_LAMP, U(ROAD_FIRE[i][0]), U(ROAD_Y + ROAD_FIRE[i][1]), LIGHT, z, z); }
}
static void street_front(void)                      /* The bridge over him, and rain over all */
{
    s32 i, n = cmds; const u32 t = now_;
    draw(E_BRIDGE, U(BRIDGE_X0), (2 * ROAD_Y + BRIDGE_TOP) << 15, MUST); if (n < cmds) cmd[n].alpha = (u8)(road.seen >> 4);
    for (i = 0; i < DROPS_OF_RAIN; i++) {
        s32 fall = (s32)(t * (u32)(19 + i % 5)) + i * 173, y = fall % 510, x = (i * 211 + fall / 510 * 97 - y / 4) % 660;
        n = cmds; draw_at(E_RAIN, x < 0 ? x + 660 : x, y - 16, STILL); if (n < cmds) cmd[n].alpha = (u8)(11 + i % 5);
    }
}
