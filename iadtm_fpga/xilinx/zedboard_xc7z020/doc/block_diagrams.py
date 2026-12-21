#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Block diagrams of the ZedBoard console images, as PNGs for their READMEs.

    python3 doc/block_diagrams.py            # all of them
    python3 doc/block_diagrams.py sms md     # some

Each diagram is <console>/doc/<console>_zedboard_blocks.png. The board's parts are grey
on the left and right, the programmable logic is the dashed box, the console core is dark
blue, the image's own blocks light blue and the Zynq PS orange. Positions are on a
100 x 60 grid (x right, y up). Edit the specs below when an image changes.
"""
import os
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyArrowPatch, FancyBboxPatch, Rectangle

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

STYLE = {
    "ext":  ("#e6e6e6", "#555555", "#222222"),
    "pl":   ("#d7e8f7", "#3a6ea5", "#10304f"),
    "core": ("#23527c", "#12324f", "#ffffff"),
    "ps":   ("#fbe0c4", "#c46a12", "#5a2e00"),
    "note": ("#ffffff", "#aaaaaa", "#444444"),
}

# Board columns shared by every image
GCLK = ("gclk", "GCLK\n100 MHz", 1, 47, 15, 7, "ext")
BTNS = ("btns", "BTNU/D/L/R, BTNC\nSW0-SW7", 1, 38, 15, 8, "ext")
USB  = ("usb", "USB controllers\nPMOD-USBHOST (JC)", 1, 26, 15, 8, "ext")
VGA  = ("vga", "VGA port\n12-bit", 84, 46, 15, 7, "ext")
CODEC = ("codec", "ADAU1761 codec\nHPH / LINE OUT", 84, 30, 15, 8, "ext")
LEDS = ("leds", "LD0-LD7", 84, 18, 15, 5, "ext")


def common_pl(clock_label, usb_y=26):
    return [
        ("mmcm", clock_label, 21, 47, 16, 7, "pl"),
        ("usbpad", "zedboard_usb_pad\n(USB host, pads)", 21, usb_y, 16, 8, "pl"),
        ("vol", "zedboard_volume\n(SW5: BTNU/BTND)", 63, 37, 16, 7, "pl"),
        ("i2s", "adau1761_out\nI2C setup, I2S", 63, 27, 16, 7, "pl"),
        ("ledlog", "status LEDs", 63, 18, 16, 5, "pl"),
    ]


COMMON_EDGES = [
    ("gclk", "mmcm", ""), ("usb", "usbpad", ""), ("vol", "i2s", ""), ("i2s", "codec", ""),
    ("ledlog", "leds", ""),
]

SPECS = {
    "sms": {
        "title": "Sega Master System on the ZedBoard (PL only)",
        "nodes": [GCLK, BTNS, USB, VGA, CODEC, LEDS,
                  *common_pl("MMCM\n25 MHz"),
                  ("rom", "Cartridge ROM\nblock RAM, 512 KB", 41, 9, 18, 8, "pl"),
                  ("sd", "PmodSD (JA)\ncartridge image", 1, 9.5, 15, 7, "ext"),
                  ("sdl", "zedboard_sd_loader", 21, 10, 16, 6, "pl"),
                  ("core", "sms core\nZ80 (3.58 MHz), VDP,\nPSG, mapper", 41, 29, 18, 16, "core"),
                  ("dc", "DC blocker\n(PSG level)", 63, 37.5, 16, 6.5, "pl"),
                  ("vol", "zedboard_volume\n(SW5: BTNU/BTND)", 63, 29, 16, 6.5, "pl"),
                  ("i2s", "adau1761_out\nI2C setup, I2S", 63, 20.5, 16, 6.5, "pl"),
                  ("ledlog", "status LEDs", 63, 4, 16, 5, "pl"),
                  ("vreg", "RGB and syncs\nregistered", 63, 46, 16, 7, "pl")],
        "edges": COMMON_EDGES + [
            ("mmcm", "core", ""), ("rom", "core", ""), ("btns", "core", "pad 1, Pause"),
            ("sd", "sdl", "SPI"), ("sdl", "rom", "bytes"),
            ("usbpad", "core", ""), ("core", "vreg", "640x480"), ("vreg", "vga", ""), ("core", "dc", "0-60"),
            ("dc", "vol", ""), ("core", "ledlog", "")],
        "notes": ["The VDP draws straight to 640 x 480 VGA at the 25 MHz clock (no line doubler).",
                  "The ROM comes from the SD card at each reset, or is the one built in without a card."],
    },
    "md": {
        "title": "Sega Mega Drive / Genesis on the ZedBoard",
        "nodes": [GCLK, BTNS, USB, VGA, CODEC, LEDS,
                  ("sd", "PmodSD (JA)\ncartridge image", 1, 15, 15, 7, "ext"),
                  ("ps", "Zynq PS DDR\nROM @ 0x1000_0000\ndescriptor\n@ 0x1040_0000", 1, 2, 15, 11, "ps"),
                  ("sdl", "zedboard_sd_loader\n+ ddr_writer", 21, 15, 16, 6, "pl"),
                  *common_pl("MMCM 53.69 MHz\n+ 26.85 MHz codec"),
                  ("cache", "md_ddr_cart\n64 KB cache\n(S_AXI_HP0)", 21, 3, 16, 9, "pl"),
                  ("boot", "boot: the descriptor\n(through the cache)", 63, 4, 16, 7, "pl"),
                  ("cart", "md_cart\nheader, battery RAM", 41, 4, 18, 8, "pl"),
                  ("core", "md core\n68000 (7.67 MHz), Z80,\nVDP, YM2612, PSG", 41, 30, 18, 16, "core"),
                  ("dbl", "md_vga_doubler\n15.7 -> 31.4 kHz", 63, 46, 16, 7, "pl")],
        "edges": COMMON_EDGES + [
            ("sd", "sdl", "SPI"), ("sdl", "ps", "AXI writes"),
            ("ps", "cache", "AXI3 reads"), ("cache", "cart", "ROM words"), ("cart", "core", "cartridge bus"),
            ("boot", "cart", "ROM mask"),
            ("mmcm", "core", ""), ("btns", "core", "pad 1"), ("usbpad", "core", "pads 1, 2"),
            ("core", "dbl", ""), ("dbl", "vga", ""), ("core", "vol", "stereo"), ("core", "ledlog", "")],
        "notes": ["The cartridge comes from the SD card at each reset, or from make program (xsdb) without one."],
    },
    "s32x": {
        "title": "Sega 32X with its Mega Drive on the ZedBoard",
        "nodes": [GCLK, BTNS, USB, VGA, CODEC, LEDS,
                  ("sd", "PmodSD (JA)\ncartridge image", 1, 15, 15, 7, "ext"),
                  ("ps", "Zynq PS DDR\nROM @ 0x1000_0000\ndescr. @ 0x1040_0000\nSDRAM @ 0x1080_0000", 1, 2, 15, 11, "ps"),
                  ("sdl", "zedboard_sd_loader\n+ ddr_writer", 21, 15, 16, 6, "pl"),
                  *common_pl("MMCM 53.69 MHz\n+ 26.85 MHz codec"),
                  ("cache", "md_ddr_cart\n64 KB cache\n(S_AXI_HP0)", 21, 3, 16, 9, "pl"),
                  ("cart", "md_cart\nheader, battery RAM", 41, 4, 18, 8, "pl"),
                  ("core", "s32x core\nmd (68000, Z80, VDP),\n2 SH-2 (23 MHz),\n32X VDP, PWM", 41, 26, 18, 20, "core"),
                  ("dbl", "md_vga_doubler\n15.7 -> 31.4 kHz", 63, 46, 16, 7, "pl")],
        "edges": COMMON_EDGES + [
            ("sd", "sdl", "SPI"), ("sdl", "ps", "AXI writes"),
            ("ps", "cache", "AXI3 reads"), ("cache", "cart", "ROM words"), ("cart", "core", "cartridge bus"),
            ("ps", "core", "SDRAM (S_AXI_HP1)"),
            ("mmcm", "core", ""), ("btns", "core", "pad 1"), ("usbpad", "core", "pads 1, 2"),
            ("core", "dbl", ""), ("dbl", "vga", ""), ("core", "vol", "stereo"), ("core", "ledlog", "")],
        "notes": ["The cartridge comes from the SD card at each reset, or from make program (xsdb) without one."],
    },
    "nes": {
        "title": "NES on the ZedBoard (PL only)",
        "nodes": [GCLK, BTNS, USB, VGA, CODEC, LEDS,
                  *common_pl("MMCM 50 MHz\n(core 25 MHz)"),
                  ("prg", "PRG ROM\nblock RAM, 256 KB", 41, 9, 18, 8, "pl"),
                  ("sd", "PmodSD (JA)\nNES image", 1, 9.5, 15, 7, "ext"),
                  ("sdl", "zedboard_sd_loader", 21, 10, 16, 6, "pl"),
                  ("core", "nes core (run-time cart)\n6502, PPU, APU,\nevery mapper; CHR in\npattern planes", 41, 27, 18, 18, "core"),
                  ("fb", "2 frame buffers\n+ palette, scanlines\n(SW6: BTNU/BTND)", 63, 46, 16, 7, "pl")],
        "edges": COMMON_EDGES + [
            ("mmcm", "core", ""), ("prg", "core", ""), ("btns", "core", "pad 1"),
            ("sd", "sdl", "SPI"), ("sdl", "prg", "PRG"),
            ("usbpad", "core", "pads"), ("core", "fb", "pixels"), ("fb", "vga", ""),
            ("core", "vol", "APU"), ("core", "ledlog", "")],
        "notes": ["The loader also writes the CHR planes and the iNES header (mapper, mirroring, sizes) into the core.",
                  "Without a card, the game built in at make bit runs."],
    },
    "snes": {
        "title": "SNES on the ZedBoard",
        "nodes": [GCLK, BTNS, USB, VGA, CODEC, LEDS,
                  ("sd", "PmodSD (JA)\ncartridge image", 1, 14, 15, 7, "ext"),
                  ("ps", "Zynq PS DDR\nROM @ 0x1000_0000", 1, 2, 15, 8, "ps"),
                  *common_pl("MMCM\n21.477 MHz"),
                  ("loader", "snes_sd_loader", 21, 14, 16, 6, "pl"),
                  ("cache", "snes_ddr_cart\n64 KB cache (HP0)", 21, 3, 16, 8, "pl"),
                  ("rom", "built-in 32 KB ROM (no card)", 41, 49, 18, 5, "pl"),
                  ("core", "snes_board\n5A22, SPC700 + DSP,\nPPU, DMA, joypad", 41, 24, 18, 20, "core"),
                  ("vout", "snes_vga_out\nline doubler", 63, 46, 16, 7, "pl")],
        "edges": COMMON_EDGES + [
            ("sd", "loader", "SPI"), ("loader", "cache", "bytes"), ("ps", "cache", "AXI3"),
            ("cache", "core", "ROM"), ("rom", "core", ""), ("mmcm", "core", ""),
            ("btns", "core", "pad 1"), ("usbpad", "core", "pads"),
            ("core", "vout", ""), ("vout", "vga", ""), ("core", "vol", "stereo"), ("core", "ledlog", "")],
        "notes": [],
    },
    "tg16": {
        "title": "TurboGrafx-16 on the ZedBoard (HuCard build)",
        "nodes": [GCLK, BTNS, USB, VGA, CODEC, LEDS,
                  *common_pl("MMCM\n21.477 MHz"),
                  ("rom", "HuCard ROM\nblock RAM, 384 KB", 41, 9, 18, 8, "pl"),
                  ("sd", "PmodSD (JA)\nHuCard image", 1, 9.5, 15, 7, "ext"),
                  ("sdl", "zedboard_sd_loader", 21, 10, 16, 6, "pl"),
                  ("core", "tg16 core\nHuC6280, VDC, VCE,\nPSG", 41, 29, 18, 16, "core"),
                  ("dbl", "line doubler", 63, 46, 16, 7, "pl")],
        "edges": COMMON_EDGES + [
            ("mmcm", "core", ""), ("rom", "core", ""), ("btns", "core", "pad"),
            ("sd", "sdl", "SPI"), ("sdl", "rom", "bytes"),
            ("usbpad", "core", "pad"), ("core", "dbl", ""), ("dbl", "vga", ""),
            ("core", "vol", "stereo"), ("core", "ledlog", "")],
        "notes": ["TurboDuo build (DUO=1): System Card, Super RAM and CD RAM in the PS DDR (tg16_ddr_cart),",
                  "the CD from a PmodSD in JA (tg16_sd_disc), status on the OLED."],
    },
    "ps1": {
        "title": "PlayStation on the ZedBoard",
        "nodes": [GCLK, BTNS, USB, VGA, CODEC, LEDS,
                  ("sd", "PmodSD (JA)\nBIOS, then\nthe disc image", 1, 14, 15, 8, "ext"),
                  ("ps", "Zynq PS DDR\nmain RAM, BIOS,\nsound RAM, VRAM", 1, 1, 15, 10, "ps"),
                  *common_pl("MMCM 33.85 MHz,\n22.58 (codec), 25.16 (VGA)"),
                  ("sdl", "zedboard_sd_loader\n+ ddr_writer", 21, 15, 16, 6, "pl"),
                  ("cd", "CD-ROM drive\n(tg16_sd_disc)", 41, 14, 18, 6, "pl"),
                  ("axi", "ps1_ddr (HP0)\nps1_vram_ddr (HP1):\nVRAM cache", 21, 3, 16, 7, "pl"),
                  ("core", "ps1 core\nmips32_1 (R3000A), GTE,\nGPU, SPU, DMA,\ntimers, pads", 41, 24, 18, 20, "core"),
                  ("fb", "frame buffers\n-> VGA", 63, 46, 16, 7, "pl")],
        "edges": COMMON_EDGES + [
            ("sd", "sdl", "SPI"), ("sdl", "axi", "BIOS"), ("sdl", "cd", ""),
            ("cd", "core", ""), ("ps", "axi", "AXI3"), ("axi", "core", ""),
            ("mmcm", "core", ""), ("btns", "core", ""), ("usbpad", "core", "2 pads"),
            ("core", "fb", ""), ("fb", "vga", ""), ("core", "vol", "SPU"), ("core", "ledlog", "")],
        "notes": ["The BIOS comes from the SD card at each reset (the disc after it),",
                  "or from make program (xsdb) without a PS1 image on the card."],
    },
    "ng": {
        "title": "Neo Geo AES on the ZedBoard",
        "nodes": [GCLK, BTNS, USB, VGA, CODEC, LEDS,
                  ("sd", "PmodSD (JA)\ncartridge image", 1, 15, 15, 7, "ext"),
                  ("ps", "Zynq PS DDR\nC, P, V, S, M ROMs,\nsystem ROM, descriptor", 1, 2, 15, 11, "ps"),
                  ("sdl", "zedboard_sd_loader\n+ ddr_writer", 21, 17, 16, 6, "pl"),
                  *common_pl("MMCM 24.17 MHz\n+ 96.67 MHz (DDR, VGA)"),
                  ("mem", "ng_zed_mem (96.67 MHz): 6 caches,\narbiter, system ROM in block RAM", 21, 2, 26, 9, "pl"),
                  ("core", "ng core\n68000 (12 MHz), Z80,\nLSPC, YM2610", 47, 26, 14, 18, "core"),
                  ("dbl", "ng_vga_doubler\n15.7 -> 31.5 kHz", 63, 46, 16, 7, "pl")],
        "edges": COMMON_EDGES + [
            ("sd", "sdl", "SPI"), ("sdl", "ps", "AXI writes"),
            ("ps", "mem", "AXI3 reads"), ("mem", "core", "6 ROM ports"),
            ("mmcm", "core", ""), ("btns", "core", "player 1"), ("usbpad", "core", "players 1, 2"),
            ("core", "dbl", ""), ("dbl", "vga", ""), ("core", "vol", "stereo"), ("core", "ledlog", "")],
        "notes": ["The ROMs come from the SD card at each reset, or from make program (xsdb) without one."],
    },

}


def centre(n):
    _, _, x, y, w, h, _ = n
    return x + w / 2, y + h / 2


def edge_point(n, toward):
    """Where the line from n's centre toward a point leaves n's box."""
    _, _, x, y, w, h, _ = n
    cx, cy = centre(n)
    dx, dy = toward[0] - cx, toward[1] - cy
    if dx == 0 and dy == 0:
        return cx, cy
    tx = (w / 2) / abs(dx) if dx else 1e9
    ty = (h / 2) / abs(dy) if dy else 1e9
    t = min(tx, ty)
    return cx + dx * t, cy + dy * t


def draw(name, spec, out):
    fig, ax = plt.subplots(figsize=(13, 7.4), dpi=110)
    ax.set_xlim(0, 100)
    ax.set_ylim(-6 - 2.5 * len(spec["notes"]), 63)
    ax.axis("off")
    ax.text(50, 61.5, spec["title"], ha="center", va="center", fontsize=15, weight="bold")
    # The PL
    ax.add_patch(Rectangle((19, 0), 62, 58.5, fill=False, ls="--", lw=1.4, ec="#3a6ea5"))
    ax.text(20, 56.8, "XC7Z020 programmable logic", fontsize=9, color="#3a6ea5", va="center")
    ax.text(8.5, 56.8, "Board", fontsize=9, color="#555555", ha="center")
    ax.text(91.5, 56.8, "Board", fontsize=9, color="#555555", ha="center")
    nodes = {n[0]: n for n in spec["nodes"]}           # A later entry overrides an earlier one
    for key, label, x, y, w, h, kind in nodes.values():
        face, edge, text = STYLE[kind]
        ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.25,rounding_size=0.8",
                                    fc=face, ec=edge, lw=1.3))
        ax.text(x + w / 2, y + h / 2, label, ha="center", va="center", fontsize=8.3, color=text,
                weight="bold" if kind == "core" else "normal", linespacing=1.15)
    for a, b, label in spec["edges"]:
        na, nb = nodes[a], nodes[b]
        p0 = edge_point(na, centre(nb))
        p1 = edge_point(nb, centre(na))
        ax.add_patch(FancyArrowPatch(p0, p1, arrowstyle="-|>", mutation_scale=11, lw=1.1,
                                     color="#333333", shrinkA=2, shrinkB=2))
        if label:
            mx, my = (p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2
            ax.text(mx, my + 0.9, label, fontsize=7, ha="center", va="bottom", color="#333333",
                    bbox=dict(fc="white", ec="none", pad=0.4, alpha=0.85))
    for i, note in enumerate(spec["notes"]):
        ax.text(1, -3 - 2.5 * i, note, fontsize=8.5, color="#444444", va="center")
    fig.savefig(out, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def main(names):
    for name in names or SPECS:
        out_dir = os.path.join(ROOT, name, "doc")
        os.makedirs(out_dir, exist_ok=True)
        out = os.path.join(out_dir, f"{name}_zedboard_blocks.png")
        draw(name, SPECS[name], out)
        print(out)


if __name__ == "__main__":
    main(sys.argv[1:])
