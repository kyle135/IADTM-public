#!/usr/bin/env python3
"""Command ROM and expected picture for the ZedBoard PS1 GPU demo (hdl/ps1_gpu_zedboard_top.sv).

Usage: ps1_gpu_scene.py OUT_DIR                 write the ROM
       ps1_gpu_scene.py OUT_DIR --expect        also render the picture with the reference model
       ps1_gpu_scene.py OUT_DIR --check FRAME   render, then compare a captured VGA frame

The ROM is a list of GPU writes, one a line for $readmemh: 9 hex digits, {wait, gp1, data}.
The board top writes each word through the GPU's bus port once GPUSTAT bit 25 (FIFO not full,
DMA direction 1) is set, and for a word marked wait once bit 26 (idle) is set too. GP1 words
skip both tests. Writes OUT_DIR/ps1_gpu_rom.hex and OUT_DIR/ps1_gpu_rom.svh (PS1_GPU_ROM_HEX,
PS1_GPU_ROM_WORDS).

The scene is 320 x 240 at VRAM (0, 0), dithered: a shaded background quad, a textured quad
and a textured rectangle (a 16 x 16 4-bit texture at (640, 0), repeated by the texture
window, its CLUT at (0, 248)), a shaded triangle, a flat quad, two semi-transparent
rectangles, a fill, flat and shaded lines and polylines. Everything stays below row 256 (the
board keeps 256 VRAM rows).

--expect runs the ROM through ps1_mips_ref.Gpu (the same driver rules, one edge at a time),
then writes OUT_DIR/ps1_gpu_expect.ppm: the 640 x 480 VGA picture at 4 bits a channel, as the
board shows it (each VRAM pixel doubled both ways; a 5-bit channel's top 4 bits).
--check FRAME also reads FRAME (the bench's capture: 640 x 480 lines of 3 hex digits, RGB)
and fails on any pixel that differs.
"""
import colorsys
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[4] / "iadtm_ip/units/consoles/ps1/sw/tools"))

GP0, GP1 = 0x1F801810, 0x1F801814
W, H = 320, 240
CLUT_Y = 248
TEX_X = 640


def rgb(r, g, b):
    """A 24-bit GP0 colour."""
    return (b << 16) | (g << 8) | r


def xy(x, y):
    return ((y & 0xFFFF) << 16) | (x & 0xFFFF)


def bgr15(r, g, b):
    return ((b >> 3) << 10) | ((g >> 3) << 5) | (r >> 3)


def texture():
    """16 x 16 indices: diamonds around the centre, 0 (transparent) in the corners."""
    pix = []
    for y in range(16):
        for x in range(16):
            d = abs(2 * x - 15) + abs(2 * y - 15)          # 2, 4, ... 30
            pix.append(0 if d > 24 else 1 + (d // 2) % 15)
    words = []
    for y in range(16):
        halves = []
        for hx in range(4):
            v = 0
            for n in range(4):
                v |= pix[y * 16 + hx * 4 + n] << (4 * n)
            halves.append(v)
        words += [halves[0] | (halves[1] << 16), halves[2] | (halves[3] << 16)]
    return words


def clut():
    cols = [0]
    for i in range(15):
        r, g, b = colorsys.hsv_to_rgb(i / 15, 0.85, 1.0)
        cols.append(bgr15(int(r * 255), int(g * 255), int(b * 255)))
    return [cols[i] | (cols[i + 1] << 16) for i in range(0, 16, 2)]


def scene():
    """[(wait, gp1, word)] in order."""
    rom = []

    def gp1(w):
        rom.append((0, 1, w))

    def cmd(*words):
        rom.append((1, 0, words[0]))
        rom.extend((0, 0, w) for w in words[1:])

    gp1(0x00000000)                                  # reset
    gp1(0x04000001)                                  # DMA direction 1: GPUSTAT 25 = FIFO not full
    gp1(0x05000000)                                  # display start (0, 0)
    gp1(0x08000001)                                  # 320 x 240, NTSC, 15-bit
    page = TEX_X // 64                               # texture page 10, 4-bit
    cmd(0xE1000200 | page)                           # dither, texpage (640, 0)
    cmd(0xE2000000 | 0x1E | (0x1E << 5))             # window: U and V repeat every 16
    cmd(0xE3000000)                                  # drawing area (0, 0)-(319, 239)
    cmd(0xE4000000 | ((H - 1) << 10) | (W - 1))
    cmd(0xE5000000)
    cmd(0xE6000000)
    cmd(0xA0000000, xy(0, CLUT_Y), xy(16, 1), *clut())
    cmd(0xA0000000, xy(TEX_X, 0), xy(4, 16), *texture())

    # Background: a shaded quad, navy at the top to plum at the bottom
    top, bot = rgb(0x10, 0x18, 0x50), rgb(0x60, 0x18, 0x50)
    cmd(0x38000000 | top, xy(0, 0), top, xy(W, 0), bot, xy(0, H), bot, xy(W, H))
    # Bars along the bottom (fill: x and width in 16-pixel steps; ignores the drawing area)
    for i, c in enumerate([rgb(0xF0, 0x30, 0x30), rgb(0xF0, 0xC0, 0x30), rgb(0x30, 0xD0, 0x50),
                           rgb(0x30, 0x90, 0xF0), rgb(0xB0, 0x40, 0xF0)]):
        cmd(0x02000000 | c, xy(16 + 64 * i, 208), xy(32, 16))
    # A textured quad, tilted, modulated by grey 80h (no change)
    clut_word = (CLUT_Y << 6) | 0
    cmd(0x2C808080, xy(40, 30), (clut_word << 16) | 0x0000,
        xy(130, 18), (page << 16) | 0x003F,
        xy(28, 120), 0x3F00, xy(118, 108), 0x3F3F)
    # A shaded triangle: red, green, blue corners
    cmd(0x300000FF, xy(230, 20), rgb(0, 0xFF, 0), xy(300, 140), rgb(0, 0, 0xFF), xy(160, 140))
    # A flat quad (dark teal) under a semi-transparent rectangle (B/2 + F/2, the default)
    cmd(0x28406040, xy(150, 150), xy(220, 150), xy(150, 196), xy(220, 196))
    cmd(0x62F0F0F0, xy(190, 130), xy(90, 50))
    # A semi-transparent rectangle in mode 1 (B + F) over the textured quad
    cmd(0xE1000220 | page)
    cmd(0x62008000, xy(60, 60), xy(50, 30))
    cmd(0xE1000200 | page)
    # Raw textured rectangles (sprites): the texture's transparent corners show the background
    for i in range(3):
        cmd(0x65000000, xy(28 + 36 * i, 150), (clut_word << 16) | 0x0000, xy(32, 32))
    # A yellow polyline frame around the picture, and a star of shaded lines
    cmd(0x4800F0F0, xy(4, 4), xy(W - 5, 4), xy(W - 5, H - 5), xy(4, H - 5), xy(4, 4), 0x55555555)
    cx, cy = 270, 180
    for i, (dx, dy) in enumerate([(40, 0), (28, 28), (0, 40), (-28, 28), (-40, 0),
                                  (-28, -28), (0, -40), (28, -28)]):
        r, g, b = colorsys.hsv_to_rgb(i / 8, 1.0, 1.0)
        cmd(0x50FFFFFF, xy(cx, cy), rgb(int(r * 255), int(g * 255), int(b * 255)),
            xy(cx + dx // 2, cy + dy // 2 - 2))
    cmd(0x40FFFFFF, xy(150, 200), xy(220, 146))      # a flat white diagonal across the quad
    gp1(0x03000000)                                  # display on
    return rom


def write_rom(out, rom):
    out.mkdir(parents=True, exist_ok=True)
    hex_path = out / "ps1_gpu_rom.hex"
    hex_path.write_text("".join(f"{(w << 33) | (g << 32) | d:09X}\n" for w, g, d in rom))
    (out / "ps1_gpu_rom.svh").write_text(
        f'`define PS1_GPU_ROM_HEX "{hex_path}"\n`define PS1_GPU_ROM_WORDS {len(rom)}\n')


def render(rom):
    """The ROM through the reference model; returns VRAM once the GPU is idle again."""
    import ps1_mips_ref as ref
    gpu, rises, edge = ref.Gpu(), [], 0

    def tick(access=None):
        nonlocal edge
        gpu.step(edge, rises, access)
        edge += 1

    for wait, is_gp1, word in rom:
        if not is_gp1:
            while not ((gpu.gpustat() >> 25) & 1 and (not wait or (gpu.gpustat() >> 26) & 1)):
                tick()
        tick((GP1 if is_gp1 else GP0, (word,)))
    for _ in range(10_000_000):
        if (gpu.gpustat() >> 26) & 1:
            break
        tick()
    else:
        sys.exit("ps1_gpu_scene: the reference GPU never went idle")
    print(f"ps1_gpu_scene: reference model idle after {edge} edges")
    return gpu.vram


def expected(vram):
    """640 x 480 of 12-bit {r, g, b} values."""
    pic = []
    for y in range(480):
        for x in range(640):
            p = vram[(y >> 1) * 1024 + (x >> 1)]
            pic.append((((p >> 1) & 0xF) << 8) | (((p >> 6) & 0xF) << 4) | ((p >> 11) & 0xF))
    return pic


def write_ppm(path, pic):
    data = bytearray()
    for v in pic:
        data += bytes((((v >> 8) & 0xF) * 17, ((v >> 4) & 0xF) * 17, (v & 0xF) * 17))
    path.write_bytes(b"P6\n640 480\n255\n" + bytes(data))


def main():
    args = sys.argv[1:]
    if not args or args[0].startswith("-"):
        sys.exit(__doc__)
    out = Path(args[0])
    rom = scene()
    write_rom(out, rom)
    print(f"ps1_gpu_scene: {len(rom)} ROM words")
    if len(args) == 1:
        return
    pic = expected(render(rom))
    write_ppm(out / "ps1_gpu_expect.ppm", pic)
    if args[1] == "--check":
        got = [int(line, 16) for line in Path(args[2]).read_text().split()]
        if len(got) != len(pic):
            sys.exit(f"FAIL: ps1_gpu_scene: the capture has {len(got)} pixels, not {len(pic)}")
        write_ppm(out / "ps1_gpu_capture.ppm", got)
        bad = [i for i in range(len(pic)) if got[i] != pic[i]]
        for i in bad[:10]:
            print(f"  ({i % 640}, {i // 640}): got {got[i]:03X}, expected {pic[i]:03X}")
        if bad:
            sys.exit(f"FAIL: ps1_gpu_scene: {len(bad)} of {len(pic)} VGA pixels differ")
        print(f"PASS: ps1_gpu_scene: all {len(pic)} VGA pixels match the reference model")


if __name__ == "__main__":
    main()
