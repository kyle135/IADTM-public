#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert SMS simulation P3 PPM frame files to PNG with optional upscale.

Usage:
    python3 sms_ppm_to_png.py sw/out/sms_frame_0.ppm [sms_frame_1.ppm ...]
    python3 sms_ppm_to_png.py sw/out/sms_frame_*.ppm --scale 3 --output-dir sw/out/frames
"""

from __future__ import annotations

import argparse
import pathlib
import sys


def _require_pillow():
    try:
        from PIL import Image  # noqa: F401
    except ImportError:
        sys.exit(
            "ERROR: Pillow not installed.\n"
            "       Install with:  pip3 install Pillow\n"
            "       Or:            sudo apt-get install python3-pil"
        )


def ppm_to_png(ppm: pathlib.Path, png: pathlib.Path, scale: int = 1) -> None:
    from PIL import Image

    img = Image.open(str(ppm))
    if scale > 1:
        img = img.resize((img.width * scale, img.height * scale), Image.NEAREST)
    img.save(str(png))
    print(f"INFO: {ppm} -> {png}  ({img.width}x{img.height})")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Convert SMS Verilator PPM frame captures to PNG."
    )
    parser.add_argument("inputs", nargs="+", type=pathlib.Path, help="Input P3 PPM files")
    parser.add_argument(
        "--scale", "-s", type=int, default=2,
        help="Integer upscale factor applied with nearest-neighbour (default: 2)"
    )
    parser.add_argument(
        "--output-dir", "-o", type=pathlib.Path, default=None,
        help="Output directory; default is same directory as each input file"
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    _require_pillow()

    for ppm in args.inputs:
        ppm = pathlib.Path(ppm)
        if not ppm.exists():
            print(f"WARNING: {ppm} not found, skipping", file=sys.stderr)
            continue
        out_dir = args.output_dir if args.output_dir else ppm.parent
        out_dir.mkdir(parents=True, exist_ok=True)
        png = out_dir / ppm.with_suffix(".png").name
        ppm_to_png(ppm, png, args.scale)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
