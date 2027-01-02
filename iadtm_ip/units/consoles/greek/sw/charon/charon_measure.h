/* Author: Kyle D. Gilsdorf */
/* Charon as it measures the engines: part of charon.c with -DMEASURE (make measure). First a tour plays by itself through the fullest places, each of them
   with the 3D and without it, and shows every picture twice: the SH-2 works out the next one during the first time and rests during the second. So it
   tells how much the triangle engine and the SH-2 slow the sprites. One more place
   is a slow look along all the houses, as high up the street as the camera gets, at both ends of the zoom. Then comes the game as it always is, to be played, and is measured too, at full speed.

   What the engines count goes into the DDR past the game, and is read from there over JTAG; charon_measure.py says what it means.
   Each place begins as if the game had just been loaded, so both times it plays in the same way, as long as nobody knows the time. */
#define NOW(a)          ((volatile u32 *)((a) | 0x20000000u))       /* Past the cache */
#undef OPTION
#define OPTION(n)       (NOW(0x04000008u)[n])
#define TOUR            NOW(0x04000010u)            /* In the program's header, 0 when it is loaded: which place, and how many pictures of each (0: as PLACE has it) */
#define RECORDS         0x10000u                    /* Of 16 words, in a ring: the last 4 MB of the DDR */
#define RESULT          NOW(0x07BFFFE0u)            /* MEASURE_IS, how many records came so far, how many of them are the tour's (0: it is still on) */
#define RECORD          NOW(0x07C00000u)
#define MEASURE_IS      0x43484D32u
#define SE_STAT_LIST    SE(0x60)
#define SE_STAT_LINE    SE(0x64)
#define SE_STAT_LOST    SE(0x68)

static const struct { u32 unseen, how, pictures; } PLACE[] = {      /* OPTION(0) and OPTION(1) */
    { 880, 1u << 24 | 1u << 18, 300 }, { 4420, 1u << 24 | 1u << 18, 300 }, { 760, 1u << 30 | 1u << 24 | 1u << 18, 300 }, { 140, 1u << 20 | 1u << 8, 300 }, { 20, 65538, 300 },
    { 0, 1u << 24 | 1u << 18, 560 }, { 2860, 1u << 18, 300 } };
#define LOOKS_ALONG            5u                          /* This one looks along the houses; it and what comes after it are played once */
#define PLACES          (sizeof PLACE / sizeof *PLACE)
#define ON_TOUR         (TOUR[0] < 2 * PLACES)
#define NO_3D           (ON_TOUR && (TOUR[0] & 1))
#undef PADS
#define PADS            (ON_TOUR ? 0 : *(volatile u32 *)0x22002000u)
static struct { u32 records, pictures, seed, mode, three; struct { u32 x, y, z, now, shake, t; } shown, next; u32 from, took; } measure;     /* shown: where the camera was for the triangles that are on the screen now */

/* How long the SH-2 works for a picture: its own timer, which the game leaves alone, counts every 32 of its clocks, 64 of the engines'. It goes round after 2.5 pictures */
#define TIMER_HOW       (*(volatile u8 *)0xFFFFFE16u)
#define TIMER           (*(volatile u16 *)0xFFFFFE12u)
static void measure_from(void) { measure.from = TIMER; }
static void measure_to(void) { measure.took = ((TIMER - measure.from) & 0xFFFF) << 6; }

/* The picture that has just ended: what was counted, and which one it was. idle: the SH-2 rested */
static void measure_note(u32 idle)
{
    volatile u32 *to = RECORD + 16 * (measure.records % RECORDS);
    to[0] = SE_STAT_LINE; to[1] = SE_STAT_LOST; to[2] = SE_STAT_LIST; to[3] = TE_GET(0x64u); to[4] = TE_GET(0x68u); to[5] = TE_GET(0x6Cu);
    to[6] = measure.seed; to[7] = TOUR[0] << 24 | idle << 23 | measure.three << 20 | measure.mode << 16 | (loaded & 0xFFFF);
    to[8] = measure.shown.x; to[9] = measure.shown.y; to[10] = measure.shown.z; to[11] = measure.shown.now; to[12] = measure.shown.shake; to[13] = measure.shown.t; to[14] = idle ? 0 : measure.took;
    RESULT[1] = ++measure.records;
}
static void measure_begin(void)
{
    TIMER_HOW = 1;
    if (TOUR[0]) measure.records = RESULT[1]; else { RESULT[0] = MEASURE_IS; RESULT[1] = RESULT[2] = 0; }
    if (ON_TOUR) { OPTION(0) = PLACE[TOUR[0] >> 1].unseen; OPTION(1) = PLACE[TOUR[0] >> 1].how; }
    else { OPTION(0) = OPTION(1) = 0; if (!RESULT[2]) RESULT[2] = measure.records; }
}
static void picture_ends(void) { u32 was = loaded; while (loaded == was) ; }
/* The next place: nothing is shown, the engines are free, and the program begins again with its variables at 0 */
static void measure_next(sprite_t *empty)
{
    empty->ctrl = SPR_END; show_list(empty); picture_ends(); picture_ends();
    while (!(TE_STATE & TE_FREE)) ;
    TE_PUT(TE_CTRL, 0); picture_ends();
    __asm__ volatile ("ldc %0, sr" : : "r" (0xF0));
    SE_IRQ_ENABLE = 0; SE_CTRL = 0; SE_IRQ_STATUS = 0xFF; (void)SE_IRQ_STATUS;
    sound_stop();
    TOUR[0] += (TOUR[0] >> 1) >= LOOKS_ALONG ? 2 : 1;
    ((void (*)(void))*NOW(0x04000004u))();
    for (;;) ;
}
