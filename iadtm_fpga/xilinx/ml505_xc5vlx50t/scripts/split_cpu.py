#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Split sv2v's ml505.v into the part XST builds and the CPU that Yosys builds (BUG-090).

XST 14.7 cannot synthesize mips32_1 any more: it runs out of memory (more than 20 GB)
inside the MIPS16e expander, and rejects sv2v's output for CP0 and the MMU. Yosys
(synth_xilinx -family xc5v) builds the CPU in about 90 s and 600 MB, so the CPU goes
to Yosys and comes back to ngdbuild as an EDIF netlist, and XST sees it as a black box.

    split_cpu.py IN.v XST.v CPU.v CPU.ys [--top mips32_1x1] [--parent fpga_top]

  XST.v  every module except the CPU's, plus a port-only black box for the CPU top
  CPU.v  the CPU top and every module under it
  CPU.ys the Yosys script: read CPU.v, apply the parameters the parent's instance
         sets, synthesize for the Virtex-5, write CPU.edf next to CPU.v

The CPU's modules must not be used outside it (the script checks).
"""

import argparse
import os
import re
import sys

MODULE_RE = re.compile(r"^module (\w+)\b.*?^endmodule[^\n]*\n", re.M | re.S)


def comb_star(module):
    """always @(*) for sv2v's combinational blocks (their lists end in _sv2v_0) whose list
    names a whole array, which Yosys cannot read (memory_management_unit_r3000's lookups)."""
    arrays = set(re.findall(r"^\s*(?:reg|wire)\b[^;=]*?\s(\w+)\s*\[[^\]]+\];", module, re.M))

    def star(m):
        return "always @(*) begin" if arrays & set(m.group(1).split(" or ")) else m.group(0)
    return re.sub(r"always @\((.*) or _sv2v_0\) begin$", star, module, flags=re.M)


def literal(text):
    """A Verilog constant as a decimal string: 32, 1'b1, 8'hff, 'd5."""
    text = text.strip().replace("_", "")
    m = re.fullmatch(r"(\d*)\s*'s?([bdhoBDHO])\s*([0-9a-fA-F]+)", text)
    if m:
        base = {"b": 2, "d": 10, "h": 16, "o": 8}[m.group(2).lower()]
        return str(int(m.group(3), base))
    if re.fullmatch(r"\d+", text):
        return text
    sys.exit(f"split_cpu: cannot read parameter value {text!r}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("xst_out")
    ap.add_argument("cpu_out")
    ap.add_argument("ys_out")
    ap.add_argument("--top", default="mips32_1x1")
    ap.add_argument("--parent", default="fpga_top")
    a = ap.parse_args()

    text = open(a.src).read()
    modules = {m.group(1): m.group(0) for m in MODULE_RE.finditer(text)}
    order = [m.group(1) for m in MODULE_RE.finditer(text)]
    if a.top not in modules or a.parent not in modules:
        sys.exit(f"split_cpu: {a.top} or {a.parent} not in {a.src}")

    def children(name):
        body = modules[name]
        return {m for m in modules
                if m != name and re.search(r"^\s*" + m + r"(\s*#|\s+\w)", body, re.M)}

    def under(top):
        seen, todo = set(), [top]
        while todo:
            m = todo.pop()
            if m not in seen:
                seen.add(m)
                todo.extend(children(m))
        return seen

    cpu = under(a.top)
    used_outside = set()
    for m in modules:
        if m not in cpu:
            used_outside |= children(m)
    shared = (cpu - {a.top}) & used_outside
    if shared:
        sys.exit(f"split_cpu: used both inside and outside {a.top}: {sorted(shared)}")

    # The black box: the module header and its parameter/port declarations.
    lines = modules[a.top].splitlines()
    stub, in_header = [], True
    for line in lines:
        if in_header:
            stub.append(line)
            if line.strip() == ");":
                in_header = False
        elif re.match(r"\s*(parameter|input|output|inout)\b", line):
            stub.append(line)
        else:
            break
    stub_text = ('(* box_type = "black_box" *)\n' + "\n".join(stub) + "\nendmodule\n")

    # The parameters the parent's instance sets.
    m = re.search(r"^\s*" + a.top + r"\s*#\s*\((.*?)\)\s*\w+\s*\(", modules[a.parent], re.M | re.S)
    params = []
    if m:
        for name, value in re.findall(r"\.(\w+)\s*\(([^()]*)\)", m.group(1)):
            params.append((name, literal(value)))

    with open(a.xst_out, "w") as f:
        f.write("".join(modules[n] for n in order if n not in cpu))
        f.write(stub_text)
    with open(a.cpu_out, "w") as f:
        f.write("".join(comb_star(modules[n]) for n in order if n in cpu))

    edf = os.path.splitext(os.path.basename(a.cpu_out))[0] + ".edf"
    chparam = "".join(f" -chparam {n} {v}" for n, v in params)
    # XST's KEEP marks the FPU result nets that the UCF's multicycle constraint goes
    # through. Yosys's keep also keeps the logic behind them, so without an FPU
    # (FPU_ENABLE = 0, when the UCF does not use them) it is left out.
    keep = ("# XST's KEEP (the FPU result nets the UCF's multicycle constraint goes through)\n"
            "# is Yosys's keep.\nsetattr -set keep 1 a:KEEP\n")
    if dict(params).get("FPU_ENABLE") == "0":
        keep = "# No FPU (FPU_ENABLE = 0): its KEEP nets are not kept.\n"
    with open(a.ys_out, "w") as f:
        f.write(f"""# Written by scripts/split_cpu.py: {a.top} for the Virtex-5 (BUG-090).
read_verilog -sv {os.path.basename(a.cpu_out)}
hierarchy -top {a.top}{chparam}
{keep}# No FSM extraction: Yosys 0.62 re-encoded mips32_1_ejtag_tap's state machine (async
# TRST reset) into one that never reaches Shift-DR, so the TAP never drove TDO (found by
# simulating the netlist; the RTL scans its IDCODE).
setattr -set fsm_encoding "none" w:*
# No I/O buffers or BUFGs: the netlist is an instance inside fpga_top. -abc9 maps
# LUTs for delay: with the default mapping the system clock missed 40 ns by 21 ns
# (55 levels of logic from the TLB through forwarding into the ALU).
synth_xilinx -family xc5v -top {a.top} -flatten -noiopad -noclkbuf -abc9
# edif2ngd does not know the scope cells that flatten leaves behind.
delete t:$scopeinfo
stat
write_edif -pvector bra {edf}
""")
    print(f"split_cpu: {len(cpu)} modules to Yosys, {len(order) - len(cpu)} to XST,"
          f" parameters {params}")


if __name__ == "__main__":
    main()
