#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Self-check for librelane_clocks.py: python3 test_librelane_clocks.py"""

from pathlib import Path
import tempfile
import unittest

from librelane_clocks import trace_clocks, write_sdc


def port(direction, *bits):
    return {"direction": direction, "bits": list(bits)}


def cell(kind, inputs, outputs):
    return {
        "type": kind,
        "port_directions": {**{pin: "input" for pin in inputs}, **{pin: "output" for pin in outputs}},
        "connections": {pin: [bit] for pin, bit in {**inputs, **outputs}.items()},
    }


def module(ports, cells, nets=None):
    names = {name: {"bits": value["bits"]} for name, value in ports.items()}
    names.update({name: {"bits": bits} for name, bits in (nets or {}).items()})
    return {"ports": ports, "cells": cells, "netnames": names}


class TraceClocks(unittest.TestCase):
    def test_port_whatever_its_name(self):
        top = module({"i_pclk": port("input", 2), "d": port("input", 3), "q": port("output", 4)},
                     {"ff": cell("$dff", {"CLK": 2, "D": 3}, {"Q": 4})})
        clocks = trace_clocks({"modules": {"top": top}}, "top")
        self.assertEqual((clocks.ports, clocks.divided, clocks.unknown), (["i_pclk"], [], []))

    def test_two_ports_one_through_a_submodule(self):
        leaf = module({"c": port("input", 2), "d": port("input", 3), "q": port("output", 4)},
                      {"ff": cell("$adff", {"CLK": 2, "D": 3, "ARST": 3}, {"Q": 4})})
        top = module({"a": port("input", 2), "b": port("input", 3), "d": port("input", 4)},
                     {"ff": cell("$dff", {"CLK": 2, "D": 4}, {"Q": 5}),
                      "u": {"type": "leaf", "connections": {"c": [3], "d": [5], "q": [6]}}})
        self.assertEqual(trace_clocks({"modules": {"top": top, "leaf": leaf}}, "top").ports, ["a", "b"])

    def test_divided_clock(self):
        top = module({"clk": port("input", 2)},
                     {"div": cell("$dff", {"CLK": 2, "D": 5}, {"Q": 4}),
                      "ff": cell("$dff", {"CLK": 4, "D": 6}, {"Q": 7})}, {"r_div": [3, 4]})
        clocks = trace_clocks({"modules": {"top": top}}, "top")
        self.assertEqual(clocks.ports, ["clk"])
        self.assertEqual([(c.names, c.sources, c.sinks) for c in clocks.divided], [(["r_div[1]"], ["clk"], 1)])

    def test_gated_clock_needs_nothing(self):
        top = module({"clk": port("input", 2), "en": port("input", 3)},
                     {"gate": cell("$and", {"A": 2, "B": 3}, {"Y": 4}),
                      "ff": cell("$dff", {"CLK": 2, "D": 3}, {"Q": 5}),
                      "gated": cell("$dff", {"CLK": 4, "D": 5}, {"Q": 6})})
        clocks = trace_clocks({"modules": {"top": top}}, "top")
        self.assertEqual((clocks.ports, clocks.divided, clocks.unknown), (["clk"], [], []))

    def test_clock_from_nowhere_is_reported(self):
        top = module({"clk": port("input", 2)}, {"ff": cell("$dff", {"CLK": 9, "D": 2}, {"Q": 4})}, {"w_lost": [9]})
        self.assertEqual(trace_clocks({"modules": {"top": top}}, "top").unknown, ["w_lost"])

    def test_no_registers(self):
        top = module({"clk": port("input", 2), "y": port("output", 3)}, {"g": cell("$not", {"A": 2}, {"Y": 3})})
        self.assertEqual(trace_clocks({"modules": {"top": top}}, "top").ports, [])

    def test_sdc_has_every_clock(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "clocks.sdc"
            write_sdc(path, ["a", "b"], [])
            text = path.read_text()
        self.assertEqual(text.count("create_clock"), 2)
        self.assertIn("-asynchronous", text)
        self.assertEqual(text.count("{"), text.count("}"))


if __name__ == "__main__":
    unittest.main()
