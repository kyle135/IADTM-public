/* Author: Kyle D. Gilsdorf */
/* Plays the sound of a scene on the sample engine: the tune, over and over, bent by each picture's mood,
   and the effects of the picture. sw/charon/art/charon_sound.py describes the words. sound_picture() is called
   once a picture. The same code runs on a PC in sw/charon/charon_sound_host.c, which has its own SM_PUT and AT. */
#ifndef GREEK_SOUND_H
#define GREEK_SOUND_H
#ifndef SM_PUT
#define SM_PUT(offset, value) (*(volatile u32 *)(0x22001000u + (offset)) = (value))
#define AT(address)     ((const u32 *)(address))
#endif
#define SM_CTRL         0x20u
#define SM_SLIDE        0x24u
#define SM_KEY_ON       0x28u
#define SM_KEY_OFF      0x2Cu
#define SM_VOICE(v)     (0x100u + 0x20u * (v))      /* START, LENGTH, LOOP, STEP, VOLUME */
#define EIGHTH          4681u                       /* 65536 / 14: a picture, in eighths, at the tune's own speed */
#define BOOM            20u                         /* charon_sound.py */
enum { TUNED = 11, VOICES = 16 };                   /* Voices 0 to 10 follow the mood; 11, 12 drums; 13 his gun, 14 and 15 all else */
enum { BASS, GUITAR, STRINGS, AIR, SHAKER, KICK, RIM, BRUSH };

static struct {
    const u32 *instruments, *score, *moods, *effects;
    u32 events, end, many;                          /* The tune's events and eighths, and the effects */
    u32 at, next, effect, random;                   /* Eighths, 16 bits after the point */
    u32 step[TUNED], off[TUNED], bend;              /* What a voice plays without the mood, and when it ends */
    unsigned char turn[8], taken;                   /* taken: somebody speaks on voice 12, and the drums have only 11 */
} snd;

static const unsigned char part_voice[8] = { 0, 1, 5, 9, 11, 11, 11, 11 }, part_voices[8] = { 1, 4, 4, 2, 2, 2, 2, 2 };

static u32 louder(u32 volume, u32 by)               /* Both sides, by / 16 */
{
    u32 l = (volume >> 16) * by >> 4, r = (volume & 0xFFFF) * by >> 4;
    return (l > 0xFFFF ? 0xFFFF : l) << 16 | (r > 0xFFFF ? 0xFFFF : r);
}

static u32 play(u32 voice, u32 instrument, u32 step, u32 volume)
{
    const u32 *i = snd.instruments + 4 * instrument;
    u32 o = SM_VOICE(voice);
    SM_PUT(o, i[0]);
    SM_PUT(o + 4, i[1]);
    SM_PUT(o + 8, i[2]);
    SM_PUT(o + 12, step);
    SM_PUT(o + 16, volume);
    return 1u << voice;
}

static u32 bent(u32 step, u32 bend)
{
    u32 s = (step >> 4) * (bend >> 4) >> 7;
    return s > 0xFFFFF ? 0xFFFFF : s;
}

static void sound_begin(const u32 *s, u32 picture)
{
    u32 i;
    snd.instruments = AT(s[0]); snd.score = AT(s[1]); snd.moods = AT(s[4]); snd.effects = AT(s[5]);
    snd.events = s[2]; snd.end = s[3] << 16; snd.many = s[6];
    snd.at = snd.next = snd.effect = snd.bend = 0; snd.taken = 0; snd.random = 1;
    for (i = 0; i < 8; i++) snd.turn[i] = 0;
    for (i = 0; i < TUNED; i++) snd.step[i] = snd.off[i] = 0;
    while (snd.effect < snd.many && snd.effects[3 * snd.effect] >> 8 < picture) snd.effect++;
    SM_PUT(SM_SLIDE, 82);                           /* From silence to full in 400 samples, 8 ms */
    SM_PUT(SM_CTRL, 1);
}

/* The recording goes on from picture n: the tune plays on, the effects are looked up again */
static void sound_jump(u32 n)
{
    snd.effect = 0;
    while (snd.effect < snd.many && snd.effects[3 * snd.effect] >> 8 < n) snd.effect++;
}

static void sound_stop(void)                        /* All voices fade out; the next notes start them again */
{
    u32 v;
    for (v = 0; v < TUNED; v++) snd.off[v] = 0;
    SM_PUT(SM_KEY_OFF, 0xFFFF);
}

static void sound_picture(u32 n)
{
    u32 mood = snd.moods[n], bend = mood >> 16, loud = mood >> 4 & 15, mad = mood >> 3 & 1, rot = mood & 7;
    u32 on = 0, off = 0, v;
    if (n == 0) snd.effect = 0;
    snd.at += (mood >> 8 & 0xFF) * EIGHTH >> 7;
    for (v = 0; v < TUNED; v++) if (snd.off[v] && snd.at >= snd.off[v]) { off |= 1u << v; snd.off[v] = 0; }
    while (snd.next < snd.events) {
        const u32 *e = snd.score + 3 * snd.next;
        u32 part = e[0] >> 8 & 15, lasts = e[0] >> 12 & 15, instrument = e[0] & 0xFF, step = e[1], by = loud;
        if ((e[0] >> 16) << 16 > snd.at) break;
        snd.next++;
        v = part_voice[part] + (snd.turn[part >= SHAKER ? SHAKER : part]++ & (part_voices[part] - 1));
        if (snd.taken && v == 12) v = 11;
        if (part == GUITAR || part == AIR) {        /* What falls apart is out of tune, or isn't there */
            u32 r = snd.random = snd.random * 1664525u + 1013904223u;
            if ((r >> 24 & 63) < rot) continue;
            if (r >> 31) step += (u32)(((s32)(step >> 4) * (s32)(((r >> 8 & 0xFFF) - 2048) * rot)) >> 14);
        }
        if (mad) {                                  /* On Lyssa: drums */
            if (part == KICK) { instrument = BOOM; by *= 2; }
            else if (part == RIM || part == BRUSH) by += by >> 1;
            else if (part == STRINGS || part == SHAKER) by *= 2;
        }
        if (v < TUNED) {
            snd.step[v] = step;
            snd.off[v]  = lasts ? ((e[0] >> 16) << 16) + lasts * 62915 : 0;
            step = bent(step, bend);
        }
        on |= play(v, instrument, step, louder(e[2], by));
        off &= ~(1u << v);
    }
    if (snd.at >= snd.end) {
        snd.at -= snd.end;
        snd.next = 0;
        for (v = 0; v < TUNED; v++) if (snd.off[v]) snd.off[v] = snd.off[v] > snd.end ? snd.off[v] - snd.end : 1;
    }
    if (bend != snd.bend) {
        snd.bend = bend;
        for (v = 0; v < TUNED; v++) if (snd.step[v]) SM_PUT(SM_VOICE(v) + 12, bent(snd.step[v], bend));
    }
    while (snd.effect < snd.many && snd.effects[3 * snd.effect] >> 8 == n) {
        const u32 *e = snd.effects + 3 * snd.effect++;
        on |= play(e[1] >> 28, e[0] & 0xFF, e[1] & 0xFFFFF, e[2]);
    }
    if (off) SM_PUT(SM_KEY_OFF, off);
    if (on)  SM_PUT(SM_KEY_ON, on);
}
#endif
