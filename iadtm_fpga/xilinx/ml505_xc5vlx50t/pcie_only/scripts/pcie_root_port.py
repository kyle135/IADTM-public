#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Make a simulation-only PCI Express root port out of the endpoint core (HW-031).

The Virtex-5 block can face either way: UPSTREAMFACING and XPDEVICEPORTTYPE choose, and
PCIE_EP fixes them for an endpoint. This writes renamed copies of the four files between
the x1 top and the encrypted block with those two changed, so a bench can connect a root
port (module root_port_x1) to the endpoint. The copies are Xilinx-licensed source: they
stay in build/ and are not committed.

Usage: pcie_root_port.py BLK_DIR PCIE_EP.v OUT_DIR
"""
import pathlib
import re
import sys


def sub(text, pattern, new, count, name):
    text, n = re.subn(pattern, new, text)
    if n != count:
        sys.exit(f"pcie_root_port: {n} matches, expected {count}, in {name}: {pattern}")
    return text


def main():
    blk, pcie_ep, out = map(pathlib.Path, sys.argv[1:4])
    out.mkdir(parents=True, exist_ok=True)
    t = (blk / "endpoint_blk_plus_v1_13x1.v").read_text()
    t = sub(t, r"\bmodule(\s+)endpoint_blk_plus_v1_13x1\b", r"module\1root_port_x1", 1, "x1 top")
    t = sub(t, r"(?m)^(\s*)pcie_ep_top(\s+#)", r"\1pcie_ep_top_rp\2", 1, "x1 top")
    (out / "root_port_x1.v").write_text(t)

    t = (blk / "pcie_ep.v").read_text()
    t = sub(t, r"\bmodule(\s+)pcie_ep_top\b", r"module\1pcie_ep_top_rp", 1, "pcie_ep.v")
    t = sub(t, r"(?m)^(\s*)pcie_top_wrapper(\s+#)", r"\1pcie_top_wrapper_rp\2", 1, "pcie_ep.v")
    (out / "pcie_ep_rp.v").write_text(t)

    t = (blk / "pcie_top.v").read_text()
    t = sub(t, r"\bmodule(\s+)pcie_top_wrapper\b", r"module\1pcie_top_wrapper_rp", 1, "pcie_top.v")
    t = sub(t, r"(?m)^(\s*)PCIE_EP(\s+#)", r"\1PCIE_RP\2", 1, "pcie_top.v")
    t = sub(t, r"parameter XPDEVICEPORTTYPE = [^;]*;", "parameter XPDEVICEPORTTYPE = 4'b0100;", 1, "pcie_top.v")
    # The ChipScope stubs after the wrapper are inside `ifdefs and stay as they are.
    (out / "pcie_top_rp.v").write_text(t)

    t = pcie_ep.read_text()
    t = sub(t, r"\bmodule(\s+)PCIE_EP\b", r"module\1PCIE_RP", 1, "PCIE_EP.v")
    t = sub(t, r'UPSTREAMFACING = "TRUE"', 'UPSTREAMFACING = "FALSE"', 1, "PCIE_EP.v")
    (out / "PCIE_RP.v").write_text(t)


if __name__ == "__main__":
    main()
