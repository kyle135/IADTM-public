/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   yaul_smoke.c
  Saturn Gate 1: a C program compiled with Yaul's flags and specs and linked with
  libyaul, run on hit_sh2 and on sh2_ref.py, traces compared. It calls the parts of
  libyaul that need only the CPU: libc (snprintf, strtol, the string functions), the
  CRC and the xorshift PRNG, and fix16 (multiply, square root, sine and cosine, string
  conversion, 3 x 3 matrices). Not fix16 division or the trigonometry that divides:
  those use the on-chip DIVU (Gate 2). Each check has an answer known apart from Yaul;
  main returns 0, or the number of the first check that failed.
---------------------------------------------------------------------------------------*/
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <crc.h>
#include <prng.h>
#include <gamemath.h>

static int
_near(fix16_t value, fix16_t want, fix16_t tolerance)
{
    const fix16_t diff = (value > want) ? (value - want) : (want - value);

    return diff <= tolerance;
}

int
main(void)
{
    char buffer[64];

    /* libc */
    snprintf(buffer, sizeof(buffer), "%d %u %x %s %c", -42, 3000000000U, 0xBEEF, "yaul", 'S');
    if (strcmp(buffer, "-42 3000000000 beef yaul S") != 0) {
        return 1;
    }
    if (strtol("-1234", NULL, 10) != -1234) {
        return 2;
    }
    if (strtol("7f", NULL, 16) != 0x7F) {
        return 3;
    }
    memset(buffer, 0xA5, sizeof(buffer));
    memcpy(buffer + 3, "SEGA SATURN", 12);
    if ((strlen(buffer + 3) != 11) || ((uint8_t)buffer[2] != 0xA5) ||
        (memcmp(buffer + 8, "SATURN", 6) != 0)) {
        return 4;
    }

    /* CRC-8 (polynomial 0x07): its check value over "123456789" is 0xF4 */
    if (crc_calculate((const uint8_t *)"123456789", 9) != 0xF4) {
        return 5;
    }

    /* Marsaglia's xorshift32 from seed 1 */
    prng_xorshift32_seed(1);
    if (prng_xorshift32() != 270369) {
        return 6;
    }
    if (prng_xorshift32() != 67634689) {
        return 7;
    }

    /* fix16: multiply (DMULS.L), square root, sine and cosine, to string */
    if (fix16_mul(FIX16(1.5), FIX16(-2.25)) != FIX16(-3.375)) {
        return 8;
    }
    if (fix16_sqrt(FIX16(4.0)) != FIX16(2.0)) {
        return 9;
    }
    if (!_near(fix16_sqrt(FIX16(2.0)), 92682, 2)) {
        return 10;
    }
    /* Yaul's sine is a 1,024-entry table: 30 degrees reads entry 85 (29.88 degrees) */
    if ((fix16_sin(DEG2ANGLE(0.0)) != FIX16(0.0)) ||
        (fix16_sin(DEG2ANGLE(90.0)) != FIX16(1.0)) ||
        (fix16_cos(DEG2ANGLE(-180.0)) != FIX16(-1.0)) ||
        (fix16_sin(DEG2ANGLE(30.0)) != 0x7F8B) ||
        (fix16_cos(DEG2ANGLE(30.0)) != 0xDDF6)) {
        return 11;
    }
    fix16_str(FIX16(-3.25), buffer, 2);
    if (strcmp(buffer, "-3.25") != 0) {
        return 12;
    }

    /* fix16 3 x 3 matrices: a rotation about Z by 90 degrees (z_rotate writes only the
     * x and y columns, so it rotates in place), applied twice: diag(-1, -1, 1) */
    fix16_mat33_t rot;
    fix16_mat33_t rot2;

    fix16_mat33_identity(&rot);
    fix16_mat33_z_rotate(&rot, DEG2ANGLE(90.0), &rot);
    fix16_mat33_mul(&rot, &rot, &rot2);
    if ((rot.row[0].y != FIX16(-1.0)) || (rot.row[1].x != FIX16(1.0)) ||
        (rot2.row[0].x != FIX16(-1.0)) || (rot2.row[1].y != FIX16(-1.0)) ||
        (rot2.row[2].z != FIX16(1.0)) || (rot2.row[0].y != 0) || (rot2.row[2].x != 0)) {
        return 13;
    }

    return 0;
}
