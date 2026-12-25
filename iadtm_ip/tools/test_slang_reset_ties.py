#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Tests for slang_reset_ties.py (BUG-091). Run with LIBRELANE_PYTHON, which has pyslang:

    /NAS/tools/librelane/venv/bin/python test_slang_reset_ties.py

The designs are given as the Yosys JSON that an older slang front end writes, so no Yosys is needed.
"""

import json
from pathlib import Path
import tempfile
import unittest

import slang_reset_ties as ties

RTL = """
module child (input wire clk, input wire rst_n, input wire d, output wire [1:0] q);
    reg  [1:0] z_reg;
    wire [1:0] a_wire;
    assign a_wire = z_reg;
    assign q      = a_wire;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) z_reg <= 2'b10;
endmodule
module top (input wire clk, input wire rst_n, input wire d, output wire [1:0] q);
    child u_child (.clk(clk), .rst_n(rst_n), .d(d), .q(q));
endmodule
"""


def design(module: str, nets: dict[str, list[int]]) -> dict:
    """A module whose output bits 5 and 6 have no driver."""
    return {"modules": {module: {
        "ports": {"q": {"direction": "output", "bits": [5, 6]}},
        "cells": {},
        "netnames": {name: {"hide_name": 0, "bits": bits} for name, bits in nets.items()},
    }}}


class ResetTies(unittest.TestCase):
    def run_ties(self, content: dict, top: str = "top"):
        with tempfile.TemporaryDirectory() as folder:
            rtl, netlist = Path(folder, "rtl.sv"), Path(folder, "design.json")
            rtl.write_text(RTL)
            netlist.write_text(json.dumps(content))
            bits = ties.undriven_bits(netlist, top)
            wanted = {path for bit in bits for path, _ in bit.names}
            return ties.connect_commands(bits, ties.reset_values([rtl], [], top, [], [], wanted))

    def test_flattened(self):
        commands, untied = self.run_ties(design("top", {"u_child.z_reg": [5, 6]}))
        self.assertEqual(untied, [])
        self.assertEqual(commands[1:3], ["connect -nounset -set \\u_child.z_reg[0] 1'0",
                                         "connect -nounset -set \\u_child.z_reg[1] 1'1"])

    def test_keep_hierarchy(self):
        commands, untied = self.run_ties(design("child$top.u_child", {"z_reg": [5, 6]}))
        self.assertEqual(untied, [])
        self.assertEqual(commands[0], "cd \\child$top.u_child")
        self.assertEqual(commands[2], "connect -nounset -set \\z_reg[1] 1'1")

    def test_wire_that_sorts_before_its_register(self):
        nets = {"a_wire": [5, 6], "q": [5, 6], "z_reg": [5, 6]}
        commands, untied = self.run_ties(design("child$top.u_child", nets))
        self.assertEqual(untied, [])
        self.assertEqual(commands[2], "connect -nounset -set \\a_wire[1] 1'1")

    def test_bit_without_a_reset_value_is_reported(self):
        commands, untied = self.run_ties(design("child$top.u_child", {"a_wire": [5, 6]}))
        self.assertEqual(commands, [])
        self.assertEqual([bit.path for bit in untied], ["top.u_child.a_wire"] * 2)


if __name__ == "__main__":
    unittest.main()
