#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Tests for slang_rom_init.py (BUG-105). Run with LIBRELANE_PYTHON, which has pyslang:

    /NAS/tools/librelane/venv/bin/python test_slang_rom_init.py

YOSYS (with the slang plugin) converts each design, and VERILATOR runs the result beside the
original, which loads the files itself. Both default to the paths in inc/tools.mk.
"""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import slang_rom_init as rom

YOSYS = os.environ.get("YOSYS", "/NAS/tools/openroad/tools/install/yosys/bin/yosys")
VERILATOR = os.environ.get("VERILATOR", "/NAS/tools/verilator/5.052/bin/verilator")

FILES = {
    "words.hex": "// eight words\n11 22 /* two\nlines */ 33 44\n5_5 66 77 88\n",
    "at.hex": "a1 a2\n@5 b5\nb6 @3 c3\n",
    "three.hex": "d1 d2 d3\n",
    "words.bin": "1010_0101 00000001\n11111111 0\n1 10 11 100\n",
}
RTL = """
module rom #(parameter FILE = "words.hex", parameter bit LOAD = 1, parameter SKIP = "x")
(   input wire clk, input wire [2:0] a, output logic [47:0] q);
    logic [7:0] up [0:7], down [7:0], offset [16:23];
    logic [7:0] sparse [8], back [8], bin [8];
    initial begin
        if (LOAD) begin : g
            $readmemh(FILE, up);
            $readmemh(FILE, down);
        end
        else $readmemh("missing.hex", up);
        $readmemh("words.hex", offset);
        if (SKIP != "") $readmemh("missing.hex", offset);
        for (int i = 0; i < 8; i++) sparse[i] = 8'(i);
        $readmemh("at.hex", sparse);
        for (int i = 0; i < 8; i++) back[i] = 8'hEE;
        $readmemh("three.hex", back, 4, 6);
        $readmemb("words.bin", bin);
    end
    always_ff @(posedge clk) q <= {up[a], down[a], offset[5'(a) + 5'd16], sparse[a], back[a], bin[a]};
endmodule
module top (input wire clk, input wire [2:0] a, output wire [47:0] q);
    rom #(.SKIP("")) u_rom (.clk, .a, .q);
endmodule
module unused #(parameter FILE = "")(input wire clk);   // not in the design
    logic [7:0] m [8]; initial if (FILE == "") $readmemh("missing.hex", m);
endmodule
"""
BENCH = """
module bench;
    logic clk = 0; logic [2:0] a = 0; wire [47:0] want, got; int bad = 0;
    top     u_want (.clk, .a, .q(want));
    netlist u_got  (.clk, .a, .q(got));
    initial begin
        for (int i = 0; i < 8; i++) begin
            a = 3'(i); #1 clk = 1; #1 clk = 0;
            if (want !== got) begin bad++; $display("a=%0d want %h got %h", i, want, got); end
        end
        if (bad == 0 && want != 0) $display("ALL EQUAL"); $finish;
    end
endmodule
"""


class RomInit(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = Path(folder.name)
        for name, text in FILES.items():
            (self.dir / name).write_text(text)

    def convert(self, rtl: str, load: bool = True) -> list[str]:
        source, netlist, design = self.dir / "rtl.sv", self.dir / "netlist.v", self.dir / "design.json"
        source.write_text(rtl)
        subprocess.run([YOSYS, "-m", "slang", "-Q", "-q", "-p",
                        f"read_slang --top top {source}; write_verilog -noattr {netlist}; write_json {design}"],
                       check=True, capture_output=True)
        if not load:
            return []
        self.assertTrue(rom.may_load([source], []))
        blocks, messages = rom.initial_blocks(design, rom.find_loads([source], [], "top", [], []), self.dir)
        rom.insert_blocks(netlist, blocks)
        return messages

    def compare(self) -> str:
        netlist = self.dir / "netlist.v"
        netlist.write_text(netlist.read_text().replace("module top(", "module netlist("))
        (self.dir / "bench.sv").write_text(BENCH)
        subprocess.run([VERILATOR, "--binary", "--timing", "-Wno-fatal", "-Wno-lint", "--top-module", "bench",
                        "rtl.sv", "netlist.v", "bench.sv"], cwd=self.dir, check=True, capture_output=True)
        return subprocess.run(["obj_dir/Vbench"], cwd=self.dir, check=True, capture_output=True, text=True).stdout

    def test_same_as_simulation(self):
        messages = self.convert(RTL)
        self.assertEqual(len(messages), 6, messages)
        self.assertIn("ALL EQUAL", self.compare())

    def test_without_the_fix_the_words_are_lost(self):
        self.convert(RTL, load=False)
        self.assertNotIn("ALL EQUAL", self.compare())

    def test_descending_range(self):     # Verilator rejects one, so without simulation
        load = rom.Load("top.m", "three.hex", 16, 8, 0, 7, 6, 4)
        self.assertEqual(rom.read_words(load, self.dir), {6: "8'hd1", 5: "8'hd2", 4: "8'hd3"})

    def stops(self, body: str, message: str):
        with self.assertRaisesRegex(SystemExit, message):
            self.convert("module top (input wire clk, input wire [2:0] a, output logic [7:0] q);\n"
                         "logic [7:0] m [8];\n" + body + "\nalways_ff @(posedge clk) q <= m[a];\nendmodule\n")

    def test_missing_file(self):
        self.stops('initial $readmemh("nowhere.hex", m);', "not there")

    def test_word_too_wide(self):
        (self.dir / "wide.hex").write_text("1ff")
        self.stops('initial $readmemh("wide.hex", m);', "does not fit")

    def test_too_many_words(self):
        (self.dir / "long.hex").write_text("1 " * 9)
        self.stops('initial $readmemh("long.hex", m);', "outside")

    def test_not_a_number(self):
        (self.dir / "bad.hex").write_text("1 2g")
        self.stops('initial $readmemh("bad.hex", m);', "not a base-16")

    def test_call_in_a_loop(self):
        self.stops('initial for (int i = 0; i < 1; i++) $readmemh("words.hex", m);', "not supported")

    def test_ram(self):
        messages = self.convert("""module top (input wire clk, input wire w, input wire [2:0] a, input wire [7:0] d,
            output logic [7:0] q);
            logic [7:0] m [8]; initial $readmemh("words.hex", m);
            always_ff @(posedge clk) begin if (w) m[a] <= d; q <= m[a]; end endmodule""")
        self.assertIn("is a RAM", messages[0])
        self.assertNotIn("8'h88", (self.dir / "netlist.v").read_text())


if __name__ == "__main__":
    unittest.main()
