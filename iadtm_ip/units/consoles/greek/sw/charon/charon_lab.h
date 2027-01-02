/* Author: Kyle D. Gilsdorf */
/* The boss of the road: the laboratory on wheels. It comes when the last wave is gone, stands and shoots needles from its roof, reverses,
   which it announces, and rams whoever is in its lane. Nearly done, its back door opens. Part of charon.c, before charon_road.h; drawn by
   art/charon_lab.py. Its x is its middle, its y where its wheels stand; it is LAB_DEEP deep on the ground, and only ever moves along the street. */
#define LAB_HP          170
#define LAB_HURT        115                         /* With so much left it shows, and shoots more */
#define LAB_DONE        55                          /* Now the door opens */
#define LAB_HOME        F(930)
#define LAB_HALF        F(76)
#define LAB_DEEP        F(30)
#define LAB_UP          U(ROAD_Y + 266)             /* Its lanes: below the burnt ambulance, above the army's lorry */
#define LAB_LOW         U(ROAD_Y + 281)
#define LAB_TO          F(590)                      /* As far as it rams */
enum { LAB_NONE, LAB_COMES, LAB_STANDS, LAB_BACKS, LAB_HORN, LAB_RAMS, LAB_STOPS, LAB_DIES, LAB_WRECK };
static struct { s32 x, y, v, hp, aim, t, state, salvos, wheels, open, plan, lit; } lab;

static s32 lab_alive(void) { return lab.state && lab.state < LAB_DIES; }
static s32 lab_hurt(void) { return lab.state == LAB_WRECK ? 3 : lab.hp <= LAB_DONE ? 2 : lab.hp <= LAB_HURT ? 1 : 0; }
static void lab_is(s32 state) { lab.state = state; lab.t = 0; }
static void lab_comes(void)
{
    lab.x = F(1150); lab.y = LAB_UP + F(8); lab.v = F(-2.6); lab.hp = LAB_HP; lab.aim = 128; lab.salvos = lab.wheels = lab.open = lab.plan = lab.lit = 0;
    lab_is(LAB_COMES); title(B_LAB); heard(S_HORN, g.x, g.y);
}
static s32 lab_in(s32 x, s32 y, s32 r)              /* Whether that is in it, on the ground */
{
    return lab.state && abs_(x - lab.x) < LAB_HALF + r && y > lab.y - LAB_DEEP - r && y < lab.y + r / 2;
}
static void lab_out(s32 *x, s32 *y, s32 r)          /* To the nearest side of it */
{
    s32 left = *x - (lab.x - LAB_HALF - r), right = lab.x + LAB_HALF + r - *x, up = *y - (lab.y - LAB_DEEP - r), down = lab.y + r / 2 - *y;
    if (min_(left, right) < min_(up, down)) *x += left < right ? -left : right; else *y += up < down ? -up : down;
}
static void lab_takes(s32 n, s32 x, s32 y)
{
    s32 was = lab_hurt(), i;
    if (!lab_alive() || lab.x > F(1040)) return;    /* Not while it is still on its way */
    lab.hp -= n; lab.lit = 3;
    if (below(3) == 0) heard(S_CLANK, x, y);
    if (lab.hp <= 0) { lab.hp = 0; lab.v = 0; lab_is(LAB_DIES); heard(S_ROAR, lab.x, lab.y); return; }
    if (lab_hurt() == was) return;
    for (i = 0; i < 3; i++) { s32 u = lab.x + F(40) * (i - 1), d = below(14); burst(u, lab.y + F(4) - U(d), 0); }
    if (lab_hurt() == 2) { title(B_SAVE); lab.open = 1; }
}
static s32 lab_shot(s32 x, s32 y, s32 harm)         /* A shot of his: x, y as they fly, 16 above the ground */
{
    if (!lab_alive() || !lab_in(x, y + F(16), 0)) return 0;
    lab_takes(harm, x, y); return 1;
}
static void lab_fires(s32 n, s32 wide)
{
    s32 i, j, x = lab.x + U(LAB_GUN_X), y = lab.y + U(LAB_GUN_Y), c = co(lab.aim), q = si(lab.aim);
    for (i = 0; i < n; i++) {
        s32 t = lab.aim + (2 * i - n + 1) * wide / 2; shot_t *s = 0;
        for (j = 0; j < (s32)N(shot); j++) if (!shot[j].on) s = &shot[j];
        if (s) { s->on = 1; s->side = 2; s->gun = 0; s->x = x + 11 * c; s->y = y + 9 * q; s->vx = mul(F(2.3), co(t)); s->vy = mul(F(2.3), si(t)); s->left = 170; s->turn = (u8)t; }
    }
    puff(E_DUST12, 5, 4, x + 12 * c, y + 10 * q, 0, 0, 0, 0); heard(S_DART, x, y);
}
static void lab_runs_over(void)                     /* Who is in the way */
{
    s32 i, fast = abs_(lab.v) > F(1.2);
    for (i = 0; i < FOES; i++) {
        foe_t *a = &foe[i];
        if (!a->on || a->act == DIE || !lab_in(a->x, a->y, F(7))) continue;
        if (fast) { g.busy_by = 3; hurt(a, 99, lab.x, lab.y); g.busy_by = 0; heard(S_STOMP, a->x, a->y); } else { lab_out(&a->x, &a->y, F(7)); keep(&a->x, &a->y, 6); }
    }
    if (fast) for (i = 0; i < GOODS_N; i++) if (crate[i].hp > 0 && lab_in(crate[i].x * 65536, crate[i].y * 65536, F(4))) { g.busy_by = 3; crate[i].hp = 1; smash(&crate[i], 1); g.busy_by = 0; }
    if (!lab_in(g.x, g.y, F(9))) return;
    if (fast && g.mode == PLAYS && g.safe <= 0) { hurt_him(5, 2); g.shake = F(6); heard(S_STOMP, g.x, g.y); }
    if (fast) {                                     /* Aside, not along with it: one charge hits him once */
        s32 up = lab.y - LAB_DEEP - F(12), down = lab.y + F(8), y = g.y < lab.y - LAB_DEEP / 2 ? up : down;
        if (blocked(cell(g.x), cell(y))) y = y == up ? down : up;
        g.y = y;
    } else lab_out(&g.x, &g.y, F(9));
    keep(&g.x, &g.y, 8);
}
static void lab_step(void)
{
    static const u16 plan[3] = { B_PLAN, B_PLAN2, B_PLAN3 };
    s32 i, to, d, near = abs_(g.x - lab.x) < F(330) && g.mode == PLAYS, hurt_ = lab_hurt();
    if (!lab.state) return;
    lab.t++; if (lab.lit) lab.lit--;
    if (lab.state == LAB_WRECK) {
        if (g.t % 6 == 0) { d = below(110) - 55; puff(E_FLAME, FLAMES, 4, lab.x + (d * 65536), lab.y - F(44), 0, F(-.4), 1, 0); }
        if (g.t % 17 == 0) { d = below(90) - 45; puff(E_DUST26, 5, 9, lab.x + (d * 65536), lab.y - F(54), F(.1), F(-.6), 0, 0); }
        if (lab.plan < 3 && lab.t == 70 + 170 * lab.plan) title(plan[lab.plan++]);      /* What was in it, for him who can read */
        lab_runs_over(); return;
    }
    if (lab.state == LAB_DIES) {
        g.shake = max_(g.shake, F(2));
        if (lab.t % 11 == 1) { s32 u = below(130) - 65, v = below(46); burst(lab.x + (u * 65536), lab.y + F(6) - (v * 65536), 0); }
        if (lab.t > 100) {
            lab_is(LAB_WRECK); for (i = -1; i < 2; i++) burst(lab.x + i * F(44), lab.y + F(4), i == 0);
            g.shake = F(10); g.busy_by = 0; earn(5000, lab.x, lab.y - F(70), 1); leave(ROCKET, lab.x - F(30), lab.y + F(12)); leave(ARMOUR, lab.x - F(50), lab.y + F(12)); leave(LYSSA, lab.x - F(10), lab.y + F(12));
        }
        return;
    }
    to = angle(g.x - lab.x - U(LAB_GUN_X), g.y - F(16) - lab.y - U(LAB_GUN_Y)); d = (s32)(signed char)(to - lab.aim); lab.aim = (lab.aim + max_(-2, min_(2, d))) & 255;
    if (hurt_ && g.t % 12 == 0) { i = below(80) - 40; puff(E_DUST16, 5, 7, lab.x + (i * 65536), lab.y - F(56), F(.2), F(-.5), 0, 0); }
    if (hurt_ == 2 && g.t % 7 == 0) { i = below(60) - 50; puff(E_FLAME, FLAMES, 4, lab.x + (i * 65536), lab.y - F(46), 0, F(-.4), 1, 0); }
    if (lab.open && lab.open < 200 && lab.v == 0) {                                     /* To save the samples: one of each of the four makers */
        if (lab.open % 24 == 1) { come("ylkr"[lab.open / 24 & 3], lab.x + U(LAB_DOOR), lab.y + F(8)); dust(lab.x + U(LAB_DOOR), lab.y, 3, E_DUST16, F(.6)); }
        if (++lab.open > 96) lab.open = 200;
    }
    switch (lab.state) {
    case LAB_COMES: lab.v = lab.x > LAB_HOME + F(60) ? F(-2.6) : min_(0, lab.v + F(.055)); if (lab.v == 0) lab_is(LAB_STANDS); break;
    case LAB_STANDS:
        if (!near) { lab.t = 0; break; }
        i = hurt_ == 0 ? 76 : 58;
        if (lab.t % i == 40) lab_fires(hurt_ == 0 ? 3 : 5, 13);
        if (hurt_ && lab.t % i == 50) lab_fires(hurt_ == 1 ? 2 : 4, 13);
        if (lab.t > 3 * i + 20) { lab_is(LAB_BACKS); title(B_REVERSE); }
        break;
    case LAB_BACKS:                                 /* To where it began, and into his lane */
        if (lab.t % 32 == 1) heard(S_BEEP, lab.x, lab.y);
        lab.v = lab.x < LAB_HOME + F(36) ? F(1.5) : 0; to = max_(LAB_UP, min_(LAB_LOW, g.y + F(9))); lab.y += max_(F(-.35), min_(F(.35), to - lab.y));
        if (lab.v == 0 && lab.t > 70) { lab_is(LAB_HORN); heard(S_HORN, lab.x, lab.y); }
        break;
    case LAB_HORN: if (lab.t > (hurt_ == 2 ? 34 : 48)) { lab_is(LAB_RAMS); heard(S_ROCKET, lab.x, lab.y); } break;
    case LAB_RAMS:
        lab.v = max_(F(-5.2), lab.v - F(.16)); g.shake = max_(g.shake, F(1.5));
        if (g.t % 3 == 0) puff(E_DUST26, 5, 5, lab.x + F(66), lab.y - F(2), F(1), F(-.2), 0, 0);
        if (lab.x < max_(LAB_TO, g.x - F(70))) lab_is(LAB_STOPS);
        break;
    default: lab.v = min_(0, lab.v + F(.13)); if (g.t % 4 == 0) puff(E_DUST16, 5, 5, lab.x + F(30), lab.y, 0, F(-.2), 0, 0); if (lab.v == 0) lab_is(++lab.salvos & 1 ? LAB_BACKS : LAB_STANDS); break;
    }
    lab.x += lab.v; lab.wheels += lab.v; lab_runs_over();
}
static void lab_draw(void)
{
    s32 i, hurt_ = lab_hurt(), x = lab.x + (lab.state == LAB_DIES ? (s32)(g.t & 2) * 32768 - 32768 : 0), mad = hurt_ == 2;
    draw_sized(E_SHADE46, x + F(2), lab.y - F(9), 0, 760, 460);
    draw((u32)(E_LAB + hurt_), x, lab.y, MUST);
    if (hurt_ < 3) for (i = 0; i < 3; i++) draw((u32)(E_TANK + 8 * (i == 1 && mad ? 3 : i)) + ((now_ >> 3) + 3 * (u32)i) % 8, x, lab.y, MUST);
    if (hurt_ < 3) for (i = 0; i < 3; i++) draw((u32)(E_WHEEL + 4 * i + ((lab.wheels >> 16) * 23 >> 6 & 3)), x, lab.y, MUST);      /* 2.8 to a picture, as they roll */
    if (hurt_ < 3) draw((u32)(E_LABGUN + ((lab.aim + 8) >> 4 & 15)), x, lab.y, MUST | (lab.lit ? HIT : 0));
    if (lab.state == LAB_HORN && lab.t / 6 % 2 == 0) { draw_sized(E_LAMP, x - F(84), lab.y + F(2), LIGHT, 420, 420); draw_sized(E_LAMP, x - F(112), lab.y + F(3), LIGHT, 640, 420); }
}
static s32 lab_y(void) { return lab.state ? lab.y : 0; }
static u32 lab_past(u32 up, u32 down, u32 left, u32 right)     /* For the demonstration: its wreck is in his way. Below it; or above, where the army's lorry is, and at the end of the road, which it closes */
{
    s32 end = lab.x > F(940);
    if (lab.state != LAB_WRECK || g.x < (end ? F(740) : lab.x - LAB_HALF - F(30)) || g.x > (end ? KER2_X - F(14) : lab.x + LAB_HALF + F(10))) return 0;
    if (lab.x > F(800) && !end) return g.y > lab.y + F(6) ? right : down;
    if (g.y < U(ROAD_Y + 208)) return right;
    return end && g.x > F(766) && g.x < F(882) ? left : up;     /* The burnt ambulance is there */
}
static s32 lab_look(s32 x) { return max_(x - F(90), min_(x + F(90), (g.x >> 1) + (lab.x >> 1))); }      /* Where the camera looks: at both */
static s32 lab_help(s32 x, s32 y, s32 t, s32 *best)  /* He aims at it as at anybody: -1, or the angle to where it is nearest */
{
    s32 dx, dy, d, b;
    if (!lab_alive()) return -1;
    dx = max_(lab.x - F(60), min_(lab.x + F(60), x)) - x; dy = max_(lab.y - F(21), min_(lab.y - F(4), y + F(16))) - F(16) - y; d = far(dx, dy); b = angle(dx, dy);
    if (d >= *best || abs_((s32)(signed char)(b - t)) >= 20) return -1;
    *best = d; return b;
}
static void lab_bar(void) { if (lab_alive()) bar(214, 15, 98, 9, lab.hp, LAB_HP, 0x2A6A2C); }
static u32 lab_demo(u32 up, u32 down, u32 left, u32 right, u32 at_left, u32 at_right, u32 at_up, u32 at_down)    /* What somebody does who has seen it before */
{
    u32 out = g.x < lab.x ? at_right : at_left; s32 in = g.y > lab.y - LAB_DEEP - F(20) && g.y < lab.y + F(18), d = lab.x - g.x;
    if (abs_(d) < LAB_HALF) out = g.y < lab.y ? at_down : at_up;
    if (lab.state >= LAB_BACKS && lab.state <= LAB_STOPS) { if (in) return out | (lab.t & 64 && blocked(cell(g.x), cell(g.y + F(12))) ? up : g.y > lab.y - F(4) ? down : up); return out; }
    if (d > F(190)) return out | right;
    if (d < F(110)) return out | left;
    if (g.y < lab.y - F(20)) return out | down;
    if (g.y > lab.y - F(3)) return out | up;
    return out;
}
