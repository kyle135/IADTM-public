/* Author: Kyle D. Gilsdorf */
/* Greek's hardware for a C program. The registers and the list are those of the sprite engine's
   specification (units/graphics/sprite_engine/doc/SPRITE_ENGINE_SPEC.md, sections 5 and 8). */
#ifndef GREEK_H
#define GREEK_H
typedef unsigned int u32;

/* The sprite engine's registers, past the cache */
#define SE(offset)      (*(volatile u32 *)(0x22000000u + (offset)))
#ifndef SE_PUT                              /* A program on a PC has its own */
#define SE_PUT(o, v)    (SE(o) = (v))
#endif
#define SE_IRQ_STATUS   SE(0x08)
#define SE_IRQ_ENABLE   SE(0x0C)
#define SE_CTRL         SE(0x20)
#define SE_LIST_ADR     SE(0x24)
#define SE_SCREEN       SE(0x28)
#define SE_BACKDROP     SE(0x2C)
#define SE_PAL_ADR      SE(0x6C)
#define SE_PAL_DAT      SE(0x70)
#define SE_WAVE_ADR     SE(0x74)            /* The line table: a screen line, */
#define SE_WAVE_DAT     SE(0x78)            /* and how many dots BOX_WAVE goes to the right on it, signed; then the next line */
#define SE_CTRL_ON      1u
#define SE_CTRL_DOUBLE  2u                  /* Shows each line twice, for 240 lines */
#define SE_IRQ_LIST     1u                  /* The list has been loaded: its memory is free */

/* The triangle engine's, whose picture is behind the sprites, or in front of those with a lower priority
   (units/graphics/triangle_engine/doc/TRIANGLE_ENGINE_SPEC.md, sections 3 and 7) */
#define TE_CTRL         0x20u
#define TE_COMMIT       0x28u               /* All of the set has been handed over */
#define TE_TRI_A        0x30u
#define TE_TRI_B        0x34u
#define TE_TEX_NUM      0x40u
#define TE_TEX_DAT      0x44u               /* TE_TEXTURE(...); then the next one */
#define TE_PAL_ADR      0x48u
#define TE_PAL_DAT      0x4Cu
#define TE_BACK_ADR     0x50u
#define TE_BACK_DAT     0x54u
/* The geometry unit, units/graphics/triangle_engine/doc/GEOMETRY_UNIT_SPEC.md: it turns and projects corners. Only while the engine is TE_FREE */
#define TE_FOCAL        0x70u               /* {across, down}: dots at a depth of 1 for 1 across, in 1/16 */
#define TE_MIDDLE       0x74u               /* {across, down}: where straight ahead is, in 1/16 dot */
#define TE_NEAREST      0x78u               /* The nearest depth, in 1/256 */
#define TE_RUN          0x7Cu               /* TE_CORNERS(matrix, first, last) */
#define TE_CUT_STAT     0x80u               /* Read: how many triangles the program has to cut */
#define TE_CUT_A        0x84u               /* Read: TRI_A of the first */
#define TE_CUT_B        0x88u               /* Read: its TRI_B, and the next one comes */
#define TE_FOG_COLOR    0x94u               /* The most it hides << 24 | RGB. Fog, units/graphics/triangle_engine/doc/FOG_SPEC.md: it comes with the set that is shown next */
#define TE_FOG_FROM     0x98u               /* 65535 * nearest / where it begins; 0: none */
#define TE_FOG_STEP     0x9Cu               /* 255 * 65536 / (TE_FOG_FROM - 65535 * nearest / where it is full) */
#define TE_CORNERS(m, first, last) ((u32)(m) << 27 | (u32)(last) << 11 | (u32)(first))
#define TE_CTRL_ON      1u                  /* 0: the sprite engine's backdrop is behind the sprites */
#define TE_CTRL_DOUBLE  2u                  /* 320 x 240 */
/* Of 2^w by 2^h texels of 8 bits, 8 to 1,024 each way, in the DDR at a multiple of 64 */
#define TE_TEXTURE(adr, w, h) ((u32)(adr) | ((u32)(w) - 3u) << 3 | ((u32)(h) - 3u))
/* TRI_A of a triangle, besides its corners */
#define TRI_TEXTURE     (1u << 31)          /* It has one: TRI_TEX(n) in TRI_B, and word 2 of its corners */
#define TRI_HOLES       (1u << 28)          /* Texel 0 isn't drawn */
#define TRI_TEX(n)      ((u32)(n) << 16)
#define TRI_ADD         (1u << 30)          /* Light: added to what is behind it */
#define TRI_BOTH        (1u << 29)          /* Seen from both sides */
#define TRI_PRI(n)      ((u32)(n) << 25)    /* In front of sprites with a lower one */
#define TRI_CLEAR(n)    ((u32)(n) << 22)    /* So many eighths of what is behind it are seen. Glass and light come after all that is solid, far before near */
/* TRI_B of a triangle, besides its texture and corner */
#define TRI_THROUGH     (1u << 22)          /* Fog doesn't cover it: it shines */
#define TE_FREE         1u                  /* A set can be written */
#define TE_READY        2u                  /* One waits for the next picture */
#define TE_TURNS        8u                  /* The geometry unit still has corners or triangles */
#ifndef TE_PUT                              /* A program on a PC has its own */
#define TE(offset)      (*(volatile u32 *)(0x22010000u + (offset)))
#define TE_PUT(o, v)    (TE(o) = (v))
#define TE_GET(o)       TE(o)
#endif
#define TE_STATE        TE_GET(0x24u)
#define TE_CORNER(n, word, v) TE_PUT(0x8000u + 16u * (n) + 4u * (word), v)      /* 0 {x, y} in 1/16 dot, 1 W << 16, 2 {U, V} in 1/16 texel, 3 RGB */
#define TE_SPACE(n, word, v) TE_PUT(0x4000u + 8u * (n) + 4u * (word), v)       /* A corner in space: 0 {x, y}, 1 {z, 0} */
#define TE_MATRIX(n, word, v) TE_PUT(0x1000u + 32u * (n) + 4u * (word), v)      /* {00, 01} {02, 10} {11, 12} {20, 21} {22, 0} with 14 bits after the point, then what is added to x, y and z, with 8 */

/* The game pads, past the cache: player 1 in bits 15:0, player 2 in 31:16. 1: pressed */
#define PADS            (*(volatile u32 *)0x22002000u)
#define STICKS          (*(volatile u32 *)0x22002004u)     /* Player 1's, only with PAD_STICKS: {right Y, right X, left Y, left X}, signed bytes, 0 in the middle; right and down are more */
enum { PAD_UP = 1, PAD_DOWN = 2, PAD_LEFT = 4, PAD_RIGHT = 8, PAD_B = 16, PAD_A = 32, PAD_Y = 64, PAD_X = 128, PAD_L = 256, PAD_R = 512,
       PAD_SELECT = 1024, PAD_START = 2048, PAD_STICKS = 16384, PAD_THERE = 32768 };

/* CTRL of a sprite */
#define SPR_END         2u
#define SPR_AFFINE      (1u << 7)
#define SPR_IDX8        (1u << 8)
#define SPR_ARGB1555    (2u << 8)           /* No palette: 32,768 colours, two bytes a texel */
#define SPR_BLOCK       (1u << 11)          /* The texture is in blocks of 32 bytes: for what is turned */
#define SPR_ADD         (1u << 14)          /* Light: added to what is beneath */
#define SPR_LOOK(n)     (((u32)(n) & 3u) << 26)      /* 0 sharp, 1 smooth with a soft edge, 3 smooth, and its edge repeats: for what meets others */
#define SPR_PRI(n)      ((u32)(n) << 16)    /* Against the triangle engine's picture; the sprite wins a tie */
#define SPR_ARGB8888    (3u << 8)
#define SPR_SOLID       (4u << 8)

/* A descriptor. Always write it as whole words: they are the same for the SH-2 and the engine */
typedef struct {
    u32 ctrl, link, xy, box, tex_adr, tex_size, tex_row, color;
    u32 a, b, c, d, u0, v0, anim_step, anim;
} __attribute__((aligned(64))) sprite_t;

#define XY(x, y)        (((u32)(y) << 16) | ((u32)(x) & 0xFFFFu))
#define SIZE(w, h)      ((((u32)(h) - 1u) << 16) | ((u32)(w) - 1u))
#define BOX_WAVE        (1u << 31)          /* In box: follows the line table */
#define ROW(bytes, bank) (((u32)(bank) << 16) | (bytes))        /* bank: of 16 colours of the palette, which has 64 */
#define COLOR(alpha, tint) (((u32)(alpha) << 24) | (tint))
#define MIX(n)          ((u32)(n) << 29)    /* In color: 0 tint multiplies; else so many eighths of the way from the texture's colour to tint, and 7 all of it */

/* Shows a list from the next picture on. Always use this, not SE_LIST_ADR alone: the compiler can't see
   that the engine reads the list and its textures, and would leave out what the program itself never
   reads. The cache needs nothing, since the SH-2's writes go through it to memory. */
static inline void show_list(const sprite_t *list)
{
    __asm__ volatile ("" : : "r" (list) : "memory");
    SE_LIST_ADR = (u32)list;
}

/* Lets interrupts of level 1 and up in */
static inline void irq_on(void) { u32 sr = 0; __asm__ volatile ("ldc %0, sr" : : "r" (sr)); }
#endif
