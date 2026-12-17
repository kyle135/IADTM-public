#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Copy Xilinx's Endpoint Block Plus v1.13 sources into the build directory and fix
the x1 top's transmitter drive.

endpoint_blk_plus_v1_13x1.v connects the GTP's TX pre-driver swing
(gt_txbuffctrl_0/1, the GTP_DUAL's TXBUFDIFFCTRL) to TXBUFFCTRL, a net that is never
declared or driven, so XST ties it to 0 (warning Xst:653). The parameter it means is
TXBUFDIFFCTRL (default 3'b100, the same as TXDIFFCTRL). The Xilinx sources stay
unmodified in the ISE install; the fixed copy stays in build/ and is not committed.

Usage: pcie_blk_fix.py SRC_DIR DST_DIR
"""
import pathlib
import shutil
import sys


def replace_once(text, old, new, name):
    if text.count(old) != 1:
        sys.exit(f"pcie_blk_fix: patch point not found exactly once in {name}: {old!r}")
    return text.replace(old, new)


def main():
    src, dst = map(pathlib.Path, sys.argv[1:3])
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(src, dst)

    p = dst / "endpoint_blk_plus_v1_13x1.v"
    t = p.read_text()
    for lane in ("0", "1"):
        t = replace_once(t, f"    .gt_txbuffctrl_{lane}        ( TXBUFFCTRL),",
                         f"    .gt_txbuffctrl_{lane}        ( TXBUFDIFFCTRL),", p.name)
    p.write_text(t)


if __name__ == "__main__":
    main()
