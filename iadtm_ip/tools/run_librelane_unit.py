#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Prepare and run one iadtm_ip design through the native LibreLane CLI."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys

import librelane_clocks
import slang_reset_ties
import slang_rom_init


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--design-dir", type=Path, required=True)
    parser.add_argument("--top", required=True)
    parser.add_argument("--source-list", type=Path, required=True)
    parser.add_argument("--include-list", type=Path, required=True)
    parser.add_argument("--clock-port", default="clk")
    parser.add_argument("--clock-period", type=float, default=10.0)
    parser.add_argument("--sdc-file", type=Path)
    parser.add_argument("--run-tag", required=True)
    parser.add_argument("--flow", default="classic")
    parser.add_argument("--to")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--pdk-root", type=Path, required=True)
    parser.add_argument("--librelane-python", type=Path, required=True)
    parser.add_argument("--yosys", type=Path, required=True)
    parser.add_argument("--yosys-wrapper", type=Path)
    parser.add_argument("--openroad", type=Path, required=True)
    parser.add_argument("--openroad-wrapper", type=Path, required=True)
    parser.add_argument("--runtime-lib-dir", type=Path)
    parser.add_argument("--signoff-tool-bin", type=Path)
    parser.add_argument("--die-area", default="")
    parser.add_argument("--slang-options", default="")
    parser.add_argument("--extra-lef", type=Path, action="append", default=[])
    parser.add_argument("--extra-gds", type=Path, action="append", default=[])
    parser.add_argument("--extra-lib", type=Path, action="append", default=[])
    parser.add_argument("--extra-verilog-model", type=Path, action="append", default=[])
    parser.add_argument("--require-cell", action="append", default=[])
    # JSON file of LibreLane variables, applied over the ones this script sets
    parser.add_argument("--config-file", type=Path)
    # KEY=VALUE LibreLane variables applied last; VALUE is parsed as JSON when it can be
    # (true, 0.1, ["a"]), otherwise kept as a string
    parser.add_argument("--config-override", action="append", default=[])
    parser.add_argument("--prepare-only", action="store_true")
    return parser.parse_args()


def read_path_list(path: Path) -> list[Path]:
    return [Path(line.strip()).resolve() for line in path.read_text().splitlines() if line.strip()]


def yosys_quote(value: Path | str) -> str:
    return json.dumps(str(value))


def requested_clock_ports(ports: dict[str, dict[str, object]], requested: str) -> list[str]:
    """The names in LIBRELANE_CLOCK_PORT, if all are inputs, or else a usual clock name."""
    names = requested.split()
    inputs = {name.lower(): name for name, port in ports.items() if port.get("direction") == "input"}
    if names and all(name in inputs.values() for name in names):
        return names
    for candidate in ("clk", "i_clk", "clk_i", "clock", "i_clock", "clock_i", "hclk", "pclk", "aclk"):
        if candidate in inputs:
            return [inputs[candidate]]
    return []


def parse_required_cells(requirements: list[str]) -> dict[str, int]:
    parsed = {}
    for requirement in requirements:
        cell, separator, count = requirement.partition("=")
        if not separator or not cell or not count.isdigit():
            raise SystemExit(f"--require-cell expects CELL=COUNT, got: {requirement}")
        parsed[cell] = int(count)
    return parsed


def check_required_cells(design_dir: Path, run_tag: str, top: str, requirements: dict[str, int]) -> None:
    if not requirements:
        return
    netlists = sorted((design_dir / "runs" / run_tag).glob("**/*.nl.v"))
    if not netlists:
        raise SystemExit(f"no synthesized netlist found for required-cell check: {run_tag}")
    netlist = next((path for path in reversed(netlists) if path.name == f"{top}.nl.v"), netlists[-1])
    text = netlist.read_text(errors="replace")
    for cell, expected in requirements.items():
        actual = text.count(f"{cell} ")
        if actual != expected:
            raise SystemExit(
                f"required-cell check failed in {netlist}: {cell} expected {expected}, found {actual}"
            )
        print(f"[LibreLane] Required cell: {cell} x{actual}", flush=True)


def sky130_wire_rc() -> dict:
    """Resistance (kohm/um) and capacitance (pF/um) of sky130's routing layers for timing repair.

    Without them repair takes the tech LEF's capacitance, which leaves out the coupling to
    neighbouring wires and is about half of what is extracted after routing. The capacitance here is
    fitted to the extracted nets of routed units (met5, which they do not use, is twice the LEF's);
    the resistance is the tech LEF's for the same corner.
    """
    layers = ("met1", "met2", "met3", "met4", "met5")
    corners = {
        #       met1     met2     met3     met4     met5
        "min": ((1.51e-4, 1.28e-4, 1.64e-4, 1.50e-4, 1.76e-4), (0.00075, 0.00075, 0.000127, 0.000127, 1.33e-05)),
        "nom": ((1.70e-4, 1.40e-4, 1.81e-4, 1.58e-4, 1.76e-4), (0.000893, 0.000893, 0.000157, 0.000157, 1.78e-05)),
        "max": ((1.82e-4, 1.59e-4, 1.92e-4, 1.60e-4, 1.76e-4), (0.00104, 0.00104, 0.000187, 0.000187, 2.24e-05)),
    }
    return {
        f"{corner}_*": {layer: {"res": r, "cap": c} for layer, c, r in zip(layers, cap, res)}
        for corner, (cap, res) in corners.items()
    }


def main() -> int:
    args = parse_args()
    design_dir = args.design_dir.resolve()
    prep_dir = design_dir / ".librelane_prep" / args.run_tag
    prep_dir.mkdir(parents=True, exist_ok=True)

    sources = read_path_list(args.source_list)
    includes = read_path_list(args.include_list)
    missing = [str(path) for path in sources if not path.is_file()]
    if missing:
        raise SystemExit(f"missing HDL source(s): {', '.join(missing)}")
    if not sources:
        raise SystemExit("HDL source list is empty")
    whitespace_paths = [str(path) for path in [*sources, *includes] if any(char.isspace() for char in str(path))]
    if whitespace_paths:
        raise SystemExit(f"HDL paths containing whitespace are unsupported: {', '.join(whitespace_paths)}")

    normalized_verilog = prep_dir / f"{args.top}_slang_normalized.v"
    design_json = prep_dir / f"{args.top}_elaborated.json"
    yosys_script = prep_dir / f"{args.top}_slang_convert.ys"
    config_path = prep_dir / "config.json"

    slang_options = " ".join(shlex.quote(token) for token in shlex.split(args.slang_options))
    read_slang = f"read_slang --std 1800-2017 --single-unit --top {args.top} -D SYNTHESIS"
    if slang_options:
        read_slang += f" {slang_options}"
    read_slang += "".join(
        f" -I {path}" for path in includes if path.is_dir()
    )
    read_slang += "".join(f" {path}" for path in sources)
    def convert(ties: list[str]) -> None:
        yosys_script.write_text(
            "\n".join(
                [
                    "plugin -i slang",
                    read_slang,
                    f"hierarchy -check -top {args.top}",
                    *ties,
                    "bwmuxmap",
                    "bmuxmap",
                    f"write_verilog -noattr {yosys_quote(normalized_verilog)}",
                    f"write_json {yosys_quote(design_json)}",
                    "",
                ]
            )
        )
        subprocess.run([args.yosys, "-Q", "-q", "-s", yosys_script], cwd=design_dir, check=True)

    print(f"[LibreLane] Preparing {args.top} with slang", flush=True)
    convert([])

    # BUG-091: older slang front ends drop a register assigned only in its reset branch and
    # leave its bits undriven. Drive each with its reset value, which it would hold from reset on.
    undriven = slang_reset_ties.undriven_bits(design_json, args.top)
    if undriven:
        values = slang_reset_ties.reset_values(
            sources,
            [path for path in includes if path.is_dir()],
            args.top,
            ["SYNTHESIS"],
            [token for token in shlex.split(args.slang_options) if token not in slang_reset_ties.YOSYS_ONLY_OPTIONS],
            {path for bit in undriven for path, _ in bit.names},
        )
        ties, untied = slang_reset_ties.connect_commands(undriven, values)
        if ties:
            print(f"[LibreLane] Tying {len(undriven) - len(untied)} register bit(s) that read_slang left "
                  "undriven to their reset value (BUG-091)", flush=True)
            convert(ties)
        for bit in untied:
            print(f"[LibreLane] WARNING: {bit.path} [{bit.index}] has no driver and no constant reset value",
                  flush=True)

    # BUG-105: read_slang drops $readmemh and $readmemb. Put the files' words into the netlist.
    include_dirs = [path for path in includes if path.is_dir()]
    if slang_rom_init.may_load(sources, include_dirs):
        loads = slang_rom_init.find_loads(
            sources, include_dirs, args.top, ["SYNTHESIS"],
            [token for token in shlex.split(args.slang_options) if token not in slang_reset_ties.YOSYS_ONLY_OPTIONS],
        )
        blocks, messages = slang_rom_init.initial_blocks(design_json, loads, design_dir)
        slang_rom_init.insert_blocks(normalized_verilog, blocks)
        for message in messages:
            print(f"[LibreLane] {message}", flush=True)

    elaborated = json.loads(design_json.read_text())
    ports = elaborated.get("modules", {}).get(args.top, {}).get("ports", {})
    requested = requested_clock_ports(ports, args.clock_port)
    clocks = librelane_clocks.trace_clocks(elaborated, args.top)
    if args.sdc_file or not clocks.ports:
        # The unit's own SDC says what is a clock; a design with no registers has none to find
        clock_ports = requested
    else:
        clock_ports = [name for name in requested if name in clocks.ports]
        clock_ports += [name for name in clocks.ports if name not in clock_ports]
    clock_port = clock_ports[0] if len(clock_ports) == 1 else clock_ports or None
    relative_verilog = normalized_verilog.relative_to(design_dir).as_posix()
    config = {
        "DESIGN_NAME": args.top,
        "VERILOG_FILES": [f"dir::{relative_verilog}"],
        "CLOCK_PORT": clock_port,
        "CLOCK_PERIOD": args.clock_period,
        "FP_CORE_UTIL": 35,
        "PL_TARGET_DENSITY_PCT": 55,
        "GRT_ADJUSTMENT": 0.25,
        # Speed before area, and timing repair that works to a margin on the wires estimated after
        # clock tree synthesis and again after global routing, so that 10 ns also holds at the slow
        # corner (HW-041). A unit that does better mapped for area overrides SYNTH_STRATEGY.
        "SYNTH_STRATEGY": "DELAY 1",
        "PL_RESIZER_SETUP_SLACK_MARGIN": 1.2,
        "GRT_RESIZER_SETUP_SLACK_MARGIN": 1.0,
        "LAYERS_RC": sky130_wire_rc(),
        "RUN_POST_GRT_RESIZER_TIMING": True,
        # sky130's delay cells, which design repair otherwise takes as fanout buffers at 1 ns each.
        # Hold repair uses dlygate4sd3_1, which stays.
        "EXTRA_EXCLUDED_CELLS": [
            f"sky130_fd_sc_hd__{cell}"
            for cell in ("clkdlybuf4s15_2", "clkdlybuf4s18_2", "clkdlybuf4s25_1", "clkdlybuf4s25_2",
                         "clkdlybuf4s50_1", "clkdlybuf4s50_2",
                         "dlymetal6s2s_1", "dlymetal6s4s_1", "dlymetal6s6s_1")
        ],
        "PRIMARY_GDSII_STREAMOUT_TOOL": "klayout",
        "RUN_MAGIC_STREAMOUT": False,
        "RUN_MAGIC_WRITE_LEF": False,
        "RUN_MAGIC_DRC": True,
        "RUN_KLAYOUT_XOR": False,
        "RUN_LVS": True,
        "pdk::sky130A": {"STD_CELL_LIBRARY": "sky130_fd_sc_hd"},
    }
    if args.sdc_file:
        sdc_file = args.sdc_file.resolve()
        if not sdc_file.is_file():
            raise SystemExit(f"missing SDC file: {sdc_file}")
        config["PNR_SDC_FILE"] = str(sdc_file)
        config["SIGNOFF_SDC_FILE"] = str(sdc_file)
    elif clocks.ports and (len(clock_ports) > 1 or clocks.divided):
        # LibreLane's default SDC constrains the first clock port only
        sdc_file = prep_dir / "clocks.sdc"
        librelane_clocks.write_sdc(sdc_file, clock_ports, clocks.divided)
        config["PNR_SDC_FILE"] = str(sdc_file)
        config["SIGNOFF_SDC_FILE"] = str(sdc_file)
    macro_views = {
        "EXTRA_LEFS": args.extra_lef,
        "EXTRA_GDS": args.extra_gds,
        "EXTRA_LIBS": args.extra_lib,
        "EXTRA_VERILOG_MODELS": args.extra_verilog_model,
    }
    for key, paths in macro_views.items():
        if paths:
            missing_views = [str(path) for path in paths if not path.is_file()]
            if missing_views:
                raise SystemExit(f"missing {key} file(s): {', '.join(missing_views)}")
            config[key] = [str(path.resolve()) for path in paths]
    if args.die_area:
        die_area = [float(value) for value in args.die_area.replace(",", " ").split()]
        if len(die_area) != 4:
            raise SystemExit("--die-area requires four coordinates: x_min y_min x_max y_max")
        config["FP_SIZING"] = "absolute"
        config["DIE_AREA"] = die_area
    if args.config_file:
        config.update(json.loads(args.config_file.read_text()))
    for override in args.config_override:
        key, sep, value = override.partition("=")
        if not sep or not key:
            raise SystemExit(f"--config-override needs KEY=VALUE: {override!r}")
        try:
            config[key] = json.loads(value)
        except json.JSONDecodeError:
            config[key] = value
    config_path.write_text(json.dumps(config, indent=2) + "\n")
    print(f"[LibreLane] Config: {config_path}", flush=True)
    print(f"[LibreLane] Clock: {' '.join(clock_ports) or 'none'}", flush=True)
    if not args.sdc_file:
        for clock in clocks.divided:
            print(f"[LibreLane] Divided clock: {clock.names[0]} from {' '.join(clock.sources)}, "
                  "constrained at half its rate", flush=True)
        for name in clocks.unknown:
            print(f"[LibreLane] WARNING: registers clocked by {name} are not constrained; "
                  "name an SDC in LIBRELANE_SDC_FILE", flush=True)

    if args.prepare_only:
        return 0

    command = [
        str(args.librelane_python),
        "-m", "librelane",
        "--design-dir", str(design_dir),
        str(config_path),
        "--flow", args.flow,
        "--pdk-root", str(args.pdk_root),
        "--run-tag", args.run_tag,
        "--jobs", str(args.jobs),
        "--overwrite",
        "--hide-progress-bar",
        "--full",
        "--skip", "Odb.CheckDesignAntennaProperties",
    ]
    if args.to:
        command.extend(["--to", args.to])

    env = os.environ.copy()
    tool_paths = [str(args.librelane_python.parent)]
    if args.signoff_tool_bin and args.signoff_tool_bin.is_dir():
        tool_paths.append(str(args.signoff_tool_bin))
    tool_paths.append(env.get("PATH", ""))
    env["PATH"] = os.pathsep.join(tool_paths)
    if args.yosys_wrapper and args.yosys_wrapper.is_file():
        env["_LLN_OVERRIDE_YOSYS"] = str(args.yosys_wrapper)
    env["_LLN_OVERRIDE_OPENROAD"] = str(args.openroad_wrapper)
    env["LIBRELANE_OPENROAD_BINARY"] = str(args.openroad)
    if args.runtime_lib_dir and args.runtime_lib_dir.is_dir():
        env["LIBRELANE_OPENROAD_RUNTIME_LIB_DIR"] = str(args.runtime_lib_dir)
    env["LIBRELANE_OPENROAD_PYTHONPATH"] = os.pathsep.join(
        path for path in sys.path if path.endswith("site-packages")
    )
    print(f"[LibreLane] Running: {shlex.join(command)}", flush=True)
    subprocess.run(command, cwd=design_dir, env=env, check=True)
    check_required_cells(design_dir, args.run_tag, args.top, parse_required_cells(args.require_cell))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)