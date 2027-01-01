#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What the sprite engine shows of the lists that sw/charon/charon_host.c writes, worked out from its specification (sections 6 and 7).

    charon_game_show.py <directory of art.bin> <lists> rgb <file>      640 x 480 dots of 3 bytes a picture, for greek_scene_tb
    charon_game_show.py <directory of art.bin> <lists> png <file> [columns]     all of them on one sheet, half as large
"""
import re, sys
import numpy as np
from PIL import Image
BASE, W, H, BACK = 0x04040000, 640, 480, (6, 6, 10)

def show(sprites, art, pal):
    c = np.zeros((H, W, 3), np.int64); c[:] = 0; k = np.zeros((H, W, 1), np.int64)
    for q in sprites:
        ctrl, _, xy, box, adr, size, row, color, a, b, c_, d, u0, v0 = (int(v) for v in q[:14]); bank = row >> 16 & 63; row &= 0xFFFF; x, y, w, h = xy & 0xFFFF, xy >> 16, (box & 0xFFFF) + 1, (box >> 16) + 1
        signed = lambda v: v - (1 << 32) if v >> 31 else v; u0, v0 = signed(u0), signed(v0); tint = np.array([color >> 16 & 255, color >> 8 & 255, color & 255]); alpha = color >> 24 & 31; mix = color >> 29; mix = 8 if mix == 7 else mix
        assert not box >> 31, "a sprite that follows the line table: only the engine's model knows that"
        if ctrl >> 8 & 7 == 4: e = np.full((h, w, 3), 255, np.int64); o = np.full((h, w, 1), 256, np.int64)
        else:
            Y, X = np.mgrid[0:h, 0:w]; u = u0 + X * signed(a) + Y * signed(b) >> 16; v = v0 + X * signed(c_) + Y * signed(d) >> 16; on = (u >= 0) & (v >= 0) & (u <= size & 0xFFFF) & (v <= size >> 16)
            if ctrl >> 8 & 7 == 2:                  # Without a palette
                assert not ctrl >> 11 & 1; at = np.clip(adr - BASE + v * row + 2 * u, 0, len(art) - 2); ix = np.where(on, art[at] + 256 * art[at + 1].astype(np.int64), 0); e = np.stack([ix >> n & 31 for n in (10, 5, 0)], -1); e = e << 3 | e >> 2; o = (ix >> 15)[..., None] * 256
            else:
                at = (v >> 2) * row + (u >> 3) * 32 + (v & 3) * 8 + (u & 7) if ctrl >> 11 & 1 else v * row + u; ix = np.where(on, art[np.clip(adr - BASE + at, 0, len(art) - 1)], 0)
                p = pal[np.where(ix, bank * 16 + ix & 1023, 0)]; e = p[..., 1:]; o = p[..., :1] * 16
        s = np.minimum(255 * o, (16 * (e * o * (8 - mix) + o * tint * mix) if mix else e * o * tint) + 64 >> 7); C, K = c[y:y + h, x:x + w], k[y:y + h, x:x + w]; t = 256 - K
        C[:] = np.minimum(255, C + ((s * alpha * t + 524288) >> 20))
        if not ctrl >> 14 & 1: K[:] = K + ((o * alpha * t + 2048) >> 12)
    return np.minimum(255, c + ((np.array(BACK) * (256 - k) + 128) >> 8)).astype(np.uint8)

def main():
    where, lists, how, out = sys.argv[1:5]; art = np.fromfile(f"{where}/art.bin", np.uint8); at, n = (int(re.search(p, open(f"{where}/charon_art.h").read())[1], 0) for p in (r"define PALETTE \(\(const u32 \*\)(0x\w+)u", r"COLORS (\d+)"))
    q = np.frombuffer(art[at - BASE:at - BASE + 4 * n].tobytes(), "<u4"); pal = np.zeros((1024, 4), np.int64); pal[:n] = np.stack([q >> 24 & 31, q >> 16 & 255, q >> 8 & 255, q & 255], 1)
    d = np.fromfile(lists, np.uint32); i = 0; pics = []
    while i < len(d): m = int(d[i]); pics.append(show(d[i + 1:i + 1 + 16 * m].reshape(m, 16), art, pal)); i += 1 + 16 * m
    if how == "rgb": open(out, "wb").write(b"".join(p.tobytes() for p in pics)); return
    cols = int(sys.argv[5]) if len(sys.argv) > 5 else 4; sheet = Image.new("RGB", (cols * 320, (len(pics) + cols - 1) // cols * 240))
    for j, p in enumerate(pics): sheet.paste(Image.fromarray(p).resize((320, 240), Image.BOX), (j % cols * 320, j // cols * 240))
    sheet.save(out)

if __name__ == "__main__": main()
