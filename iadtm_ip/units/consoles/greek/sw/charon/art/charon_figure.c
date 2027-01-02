/* Author: Kyle D. Gilsdorf */
/* The heavy part of charon_portrait.py: how far a point is from a figure, and the rays. The figure comes as one row of numbers; see flat() there. */
#include <math.h>
#include <stdlib.h>
#include <stdint.h>
typedef float f;
enum { MAXP = 256 };
typedef struct { int nshape, push, ncloth, cut, fr, swing; f k, size, lo[3], hi[3], R[9], T[3], sw[2], pu[8], cu[8]; const f *shape, *cloth; f mid[3], rad; } part;
static f noise3(const f *p, f s, f seed)
{
    f out = 0, t[3]; int64_t i[3]; int a, k;
    for (a = 0; a < 3; a++) { f q = p[a] / s + seed * 7.3f, b = floorf(q); i[a] = (int64_t)b; t[a] = q - b; t[a] = t[a] * t[a] * (3 - 2 * t[a]); }
    for (k = 0; k < 8; k++) {
        int o[3] = { k & 1, k >> 1 & 1, k >> 2 }; uint64_t h = (uint64_t)((i[0] + o[0]) * 374761393 + (i[1] + o[1]) * 668265263 + (i[2] + o[2]) * 1274126177) & 0xFFFFFFFF; f w = 1;
        h = ((h ^ h >> 13) * 1103515245) & 0xFFFFFFFF; for (a = 0; a < 3; a++) w *= o[a] ? t[a] : 1 - t[a]; out += w * ((f)((h >> 8) & 0xFFFF) / 32767.5f - 1);
    }
    return out;
}
static f shape(const f *s, const f *p)               /* kind, then 9 numbers */
{
    const f *v = s + 1;
    if (s[0] == 0) { f a = (p[0] - v[0]) / v[3], b = (p[1] - v[1]) / v[4], c = (p[2] - v[2]) / v[5], n = sqrtf(a * a + b * b + c * c), g; a /= v[3]; b /= v[4]; c /= v[5]; g = sqrtf(a * a + b * b + c * c); return n * (n - 1) / (g > 1e-4f ? g : 1e-4f); }
    if (s[0] == 1) {                                /* a, b, r, r2, flat */
        f y = 1 / v[8], d[3] = { v[3] - v[0], (v[4] - v[1]) * y, v[5] - v[2] }, q[3] = { p[0] - v[0], (p[1] - v[1]) * y, p[2] - v[2] }, n = d[0] * d[0] + d[1] * d[1] + d[2] * d[2], t = (q[0] * d[0] + q[1] * d[1] + q[2] * d[2]) / n, e[3];
        t = t < 0 ? 0 : t > 1 ? 1 : t; e[0] = q[0] - t * d[0]; e[1] = q[1] - t * d[1]; e[2] = q[2] - t * d[2];
        return (sqrtf(e[0] * e[0] + e[1] * e[1] + e[2] * e[2]) - (v[6] + (v[7] - v[6]) * t)) * (v[8] < 1 ? v[8] : 1);
    }
    { f q[3], m = -1e9f, n = 0; int a; for (a = 0; a < 3; a++) { q[a] = fabsf(p[a] - v[a]) - v[3 + a] + v[6]; if (q[a] > m) m = q[a]; if (q[a] > 0) n += q[a] * q[a]; } return sqrtf(n) + (m < 0 ? m : 0) - v[6]; }
}
static f pushed(const part *P, const f *p)
{
    const f *u = P->pu, *c; f o = 0; int i;
    if (P->push == 1) return u[0] * sinf(p[0] * u[1] + p[1] * u[2] + p[2] * u[3] + (u[4] != 0 ? u[4] * noise3(p, u[5], u[6]) : 0));
    o = .30f * noise3(p, 9, 2) + .12f * noise3(p, 3.6f, 5);
    {
        f n8 = noise3(p, 8, 9);
        for (i = 0, c = P->cloth; i < P->ncloth; i++, c += 8) { f x = p[0] - c[0], y = p[1] - c[1], z = p[2] - c[2], w = expf(-(x * x + y * y + z * z) / (c[3] * c[3])); o += c[4] * w * sinf(x * c[5] + y * c[6] + z * c[7] + 2.2f * n8); }
    }
    if (u[0] != 0) o += .28f * expf(-(p[0] / .35f) * (p[0] / .35f));
    return o;
}
static f most(f a, f b) { return a > b ? a : b; }
static f cuts(const part *P, const f *p)
{
    const f *u = P->cu;
    switch (P->cut) {
    case 1: return most(p[1] - 1.6f + most(p[2] - 168, 0) * .75f - 1.2f * expf(-(p[0] / 1.8f) * (p[0] / 1.8f)) * (p[2] > 172), 158 - p[2] + .6f * p[1]);      /* What is left of his hair */
    case 2: return fabsf(p[2] - 91.5f + .03f * p[1] * p[1] * .3f) - 2;                                                      /* The belt */
    case 3: return (p[0] - u[0]) * u[3] + (p[1] - u[1]) * u[4] + (p[2] - u[2]) * u[5] - u[6] + (u[7] != 0 ? u[7] * noise3(p, 5, 1) : 0);       /* A hem */
    case 4: { f h = hypotf(p[0], p[1] + 1.5f); return most(.3f - p[2], 4.1f - (h < 9 ? h : 9) + (p[2] < 4.2f) * -9.f); }     /* A clog's hole */
    case 5: {                                       /* The jacket hangs open */
        static const f z[5] = { 80, 96, 112, 130, 148 }, w[5] = { 15, 13.6f, 11.5f, 8.4f, 4.8f }; f v = w[0]; int i;
        if (p[2] >= z[4]) v = w[4]; else for (i = 0; i < 4; i++) if (p[2] >= z[i] && p[2] < z[i + 1]) v = w[i] + (w[i + 1] - w[i]) * (p[2] - z[i]) / (z[i + 1] - z[i]);
        return most(p[1] > 0 ? v - fabsf(p[0]) : -9, 82 - p[2] + .6f * sinf(p[0] * .5f));
    }
    case 6: return p[1] > -2 ? most(fabsf(p[0]) * -.94f + (p[2] - 122.5f) * .31f, -9) : -9;                                 /* The shirt's neck */
    case 7: return most(p[1] > 0 ? 2.6f + .085f * most(146 - p[2], 0) - fabsf(p[0]) : -9, u[2] - p[2] + .7f * sinf(p[0] * .6f + p[1] * .3f));      /* A doctor's coat: a narrow opening that widens downwards, and its hem */
    }
    return -1e9f;
}
static f part_at(const part *P, const f *at)
{
    f p[3] = { at[0], at[1], at[2] }, far = 0, d, e; int a, i;
    if (P->fr) { f q[3] = { p[0] - P->T[0], p[1] - P->T[1], p[2] - P->T[2] }; for (a = 0; a < 3; a++) p[a] = q[0] * P->R[a] + q[1] * P->R[3 + a] + q[2] * P->R[6 + a]; }
    for (a = 0; a < 3; a++) p[a] /= P->size;
    if (P->swing) { f t = (125 - p[2]) / 40; t = t < 0 ? 0 : t > 1.2f ? 1.2f : t; t = t * sqrtf(t); p[0] -= P->sw[0] * t; p[1] -= P->sw[1] * t; }
    for (a = 0; a < 3; a++) { f q = most(most(P->lo[a] - p[a], p[a] - P->hi[a]), 0); far += q * q; }
    far = sqrtf(far); if (far >= 2.5f) return (far + .6f) * P->size;
    e = shape(P->shape, p);
    for (i = 1; i < P->nshape; i++) { f g = shape(P->shape + 10 * i, p), h = .5f + .5f * (g - e) / P->k; h = h < 0 ? 0 : h > 1 ? 1 : h; e = g + (e - g) * h - P->k * h * (1 - h); }
    if (P->push && fabsf(e) < 4) e += pushed(P, p);
    if (P->cut) e = most(e, cuts(P, p));
    d = e; return d * P->size;
}
static part P[MAXP]; static int n_, near_[MAXP], nears; static f BIG[3], FR[9], pv[3], up_[3]; static int falls;
#pragma omp threadprivate(P, n_, near_, nears, BIG, FR, pv, up_, falls)
static void there(const f *p, f *q)
{
    int a; f r[3]; for (a = 0; a < 3; a++) q[a] = p[a] * BIG[a];
    if (!falls) return;
    for (a = 0; a < 3; a++) r[a] = q[a] - pv[a] - up_[a];
    for (a = 0; a < 3; a++) q[a] = r[0] * FR[a] + r[1] * FR[3 + a] + r[2] * FR[6 + a] + pv[a];
}
static f field(const f *p, int *which)
{
    f q[3], d = 1e9f; int i, j; there(p, q);
    for (j = 0; j < nears; j++) { i = near_[j];                      /* A part whose ball is further off than what was found can't be nearer */
        f x = q[0] - P[i].mid[0], y = q[1] - P[i].mid[1], z = q[2] - P[i].mid[2], r = d + P[i].rad, e; if (r > 0 && x * x + y * y + z * z > r * r) continue;
        e = part_at(&P[i], q); if (e < d) { d = e; if (which) *which = i; }
    }
    return d;
}
/* Only the parts that come within r of the line from p along v, or of the point p without v; returns from where on the line there can be one */
static f nearby(const f *p, const f *v, f r)
{
    f q[3], e[3], u[3] = { 0, 0, 0 }, n = 1, first = 1e9f; int i, a; there(p, q);
    if (v) { for (a = 0; a < 3; a++) e[a] = p[a] + v[a]; there(e, u); for (n = 0, a = 0; a < 3; a++) { u[a] -= q[a]; n += u[a] * u[a]; } }
    for (i = nears = 0; i < n_; i++) {
        f m[3], t = 0, d = 0, R = P[i].rad + r, k; for (a = 0; a < 3; a++) { m[a] = P[i].mid[a] - q[a]; t += m[a] * u[a]; } t /= n; for (a = 0; a < 3; a++) { k = m[a] - t * u[a]; d += k * k; }
        if (d > R * R) continue;
        near_[nears++] = i; k = t - sqrtf((R * R - d) / n); if (k < first) first = k;
    }
    return first > 0 ? first : 0;
}
/* w: all numbers; o: where the rays begin, n of them, along ray. out: for each 10 numbers: hit, t, normal, part, what the corners leave of the light, sun, and two spare */
void figure(const f *w, int parts, const f *o, int n, const f *ray, const f *key, f far_end, f *out)
{
    int i, a, j;
    for (a = 0; a < 3; a++) { BIG[a] = w[a]; pv[a] = w[3 + a]; up_[a] = w[6 + a]; } for (a = 0; a < 9; a++) FR[a] = w[9 + a]; falls = w[18] != 0; w += 19; n_ = parts;
    for (i = 0; i < parts; i++) {
        part *q = &P[i]; f c[3], r = 0; q->nshape = (int)w[0]; q->push = (int)w[1]; q->ncloth = (int)w[2]; q->cut = (int)w[3]; q->fr = (int)w[4]; q->swing = (int)w[5]; q->k = w[6]; q->size = w[7]; w += 8;
        for (a = 0; a < 3; a++) { q->lo[a] = w[a]; q->hi[a] = w[3 + a]; q->T[a] = w[15 + a]; } for (a = 0; a < 9; a++) q->R[a] = w[6 + a]; q->sw[0] = w[18]; q->sw[1] = w[19]; for (a = 0; a < 8; a++) { q->pu[a] = w[20 + a]; q->cu[a] = w[28 + a]; } w += 36;
        q->shape = w; w += 10 * q->nshape; q->cloth = w; w += 8 * q->ncloth;
        for (a = 0; a < 3; a++) { c[a] = (q->lo[a] + q->hi[a]) / 2 * q->size; r += (q->hi[a] - q->lo[a]) * (q->hi[a] - q->lo[a]); }
        for (a = 0; a < 3; a++) q->mid[a] = q->fr ? q->R[3 * a] * c[0] + q->R[3 * a + 1] * c[1] + q->R[3 * a + 2] * c[2] + q->T[a] : c[a];
        q->rad = sqrtf(r) / 2 * q->size + (q->swing ? 1.4f * hypotf(q->sw[0], q->sw[1]) * q->size : 0);
    }
    for (i = 0; i < n; i++, o += 3, out += 10) {
        f t = 0, p[3], d, N[3] = { 0, 0, 0 }, l, s = .8f, sun = 1, amb = 1; int part_ = 0; static const f H[4] = { 1, 2.5f, 5, 9 }, W[4] = { .30f, .16f, .09f, .05f }; static const f S[4][3] = { { 1, -1, -1 }, { -1, -1, 1 }, { -1, 1, -1 }, { 1, 1, 1 } };
        out[0] = 0; t = nearby(o, ray, 1); if (!nears) continue;
        for (j = 0; j < 120 && t < far_end; j++) { for (a = 0; a < 3; a++) p[a] = o[a] + t * ray[a]; d = field(p, 0); if (d < .03f) { out[0] = 1; break; } t += most(d, .02f) * .8f; }
        if (out[0] == 0) continue;
        nearby(p, 0, 12); field(p, &part_);
        for (j = 0; j < 4; j++) { f q[3]; for (a = 0; a < 3; a++) q[a] = p[a] + .09f * S[j][a]; d = field(q, 0); for (a = 0; a < 3; a++) N[a] += S[j][a] * d; }
        l = sqrtf(N[0] * N[0] + N[1] * N[1] + N[2] * N[2]) + 1e-9f; for (a = 0; a < 3; a++) N[a] /= l;
        for (j = 0; j < 4; j++) { f q[3]; for (a = 0; a < 3; a++) q[a] = p[a] + N[a] * H[j]; d = H[j] - field(q, 0); d = d < 0 ? 0 : d > H[j] ? H[j] : d; amb -= W[j] * d / H[j] * 1.15f; }
        nearby(p, key, 15);
        for (j = 0; j < 22; j++) { f q[3], v; for (a = 0; a < 3; a++) q[a] = p[a] + N[a] * .25f + key[a] * s; d = field(q, 0); v = 7 * d / s + .15f; v = v < 0 ? 0 : v > 1 ? 1 : v; if (v < sun) sun = v; s += d < .5f ? .5f : d > 5 ? 5 : d; if (sun <= 0) break; }
        out[1] = t; for (a = 0; a < 3; a++) out[2 + a] = N[a]; out[5] = (f)part_; out[6] = amb; out[7] = sun;
    }
}
