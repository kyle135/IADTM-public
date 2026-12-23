#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Find a design's real clocks from its registers, for LibreLane's timing constraints (BUG-097).

LibreLane's default SDC constrains one clock port. Given a wrong name it times the design against
a dummy clock, and given one of several clocks it leaves the others out; either way the paths
between registers are not checked and the run still reports success. So the clocks are traced from
the clock pins of the registers and memories in the elaborated design (Yosys JSON) instead of
being guessed from port names.

``trace_clocks`` returns the top-level input ports that clock something, and the registers whose
output is itself a clock (a divided clock). ``write_sdc`` writes constraints for designs with more
than the one port clock LibreLane's own SDC handles.
"""

from __future__ import annotations

from collections import Counter, defaultdict
from dataclasses import dataclass, field
from pathlib import Path


CLOCK_PINS = ("CLK", "RD_CLK", "WR_CLK")
REGISTER_TYPES = (
    "$dff", "$dffe", "$adff", "$adffe", "$sdff", "$sdffe", "$sdffce", "$aldff", "$aldffe",
    "$dffsr", "$dffsre",
)


@dataclass
class DividedClock:
    names: list[str]      # hierarchical names of the net, "u_a.r_div[1]"
    sources: list[str]    # clock ports of the registers that make it
    sinks: int


@dataclass
class Clocks:
    ports: list[str] = field(default_factory=list)
    divided: list[DividedClock] = field(default_factory=list)
    unknown: list[str] = field(default_factory=list)  # clock nets with no clock behind them


def trace_clocks(design: dict, top: str) -> Clocks:
    modules = design["modules"]
    parent: dict = {}

    def find(node):
        root = node
        while parent.get(root, root) != root:
            root = parent[root]
        while parent.get(node, node) != root:
            parent[node], node = root, parent[node]
        return root

    clocked: list[tuple] = []             # (net, driving register's output nets)
    drivers: dict = {}                    # net -> (is register, input or clock nets)
    stack = [("", top)]
    instances: list[tuple[str, str]] = []
    while stack:
        path, name = stack.pop()
        instances.append((path, name))
        for cell_name, cell in modules[name].get("cells", {}).items():
            connections = cell.get("connections", {})
            if cell["type"] in modules and not modules[cell["type"]].get("attributes", {}).get("blackbox"):
                child = f"{path}{cell_name}."
                stack.append((child, cell["type"]))
                for port, attributes in modules[cell["type"]].get("ports", {}).items():
                    for inner, outer in zip(attributes["bits"], connections.get(port, [])):
                        if isinstance(inner, int) and isinstance(outer, int):
                            a, b = find((child, inner)), find((path, outer))
                            if a != b:
                                parent[a] = b
                continue
            register = cell["type"] in REGISTER_TYPES
            clock_nets = {
                (path, bit) for pin in CLOCK_PINS for bit in connections.get(pin, []) if isinstance(bit, int)
            }
            clocked.extend((net, 1) for net in clock_nets)
            directions = cell.get("port_directions", {})
            inputs = clock_nets if register else {
                (path, bit) for pin, bits in connections.items() if directions.get(pin) == "input"
                for bit in bits if isinstance(bit, int)
            }
            stateful = register or cell["type"].startswith(("$mem", "$dlatch", "$adlatch"))
            for pin, bits in connections.items():
                if directions.get(pin) == "output":
                    for bit in bits:
                        if isinstance(bit, int):
                            drivers[(path, bit)] = (register, stateful, inputs)

    driver_of = {find(net): value for net, value in drivers.items()}
    port_of = {
        find(("", bit)): name
        for name, port in modules[top]["ports"].items() if port["direction"] == "input"
        for bit in port["bits"] if isinstance(bit, int)
    }
    sinks = Counter(find(net) for net, _ in clocked)

    direct = {port_of[net] for net in sinks if net in port_of}

    def sources(net, seen):
        """Ports and registers behind a clock net, looking through combinational cells."""
        net = find(net)
        if net in seen:
            return set(), set()
        seen.add(net)
        if net in port_of:
            return {port_of[net]}, set()
        if net not in driver_of:
            return set(), set()
        _, stateful, inputs = driver_of[net]
        if stateful:
            return set(), {net}
        ports, registers = set(), set()
        for item in inputs:
            more_ports, more_registers = sources(item, seen)
            ports |= more_ports
            registers |= more_registers
        return ports, registers

    result = Clocks(ports=[name for name in modules[top]["ports"] if name in direct])
    divider_sinks: Counter = Counter()
    unresolved: set = set()
    pending = [(net, count) for net, count in sinks.items() if net not in port_of]
    done = set()
    while pending:
        net, count = pending.pop()
        ports, registers = sources(net, set())
        if ports & direct:
            continue                      # a gated clock: timing follows it through the gate
        if ports or not registers:
            unresolved.add(net)           # gated by, or made from, something that is no known clock
            continue
        for register in registers:
            if driver_of[register][0]:
                divider_sinks[register] += count
            else:
                unresolved.add(net)

    wanted = set(divider_sinks) | unresolved
    names = defaultdict(list)
    if wanted:
        for path, module in instances:
            for net_name, net in modules[module].get("netnames", {}).items():
                for index, bit in enumerate(net["bits"]):
                    if isinstance(bit, int) and not net.get("hide_name"):
                        root = find((path, bit))
                        if root in wanted:
                            offset = index + net.get("offset", 0)
                            suffix = f"[{offset}]" if len(net["bits"]) > 1 else ""
                            names[root].append(f"{path}{net_name}{suffix}")
    for net, count in divider_sinks.items():
        behind = set()
        todo, seen = [net], set()
        while todo:                       # a divider clocked by a divider: follow to the port
            register = todo.pop()
            if register in seen:
                continue
            seen.add(register)
            for clock in driver_of[register][2]:
                ports, registers = sources(clock, set())
                behind |= ports & direct
                todo.extend(registers)
        if behind and names[net]:
            result.divided.append(DividedClock(sorted(names[net], key=len), sorted(behind), count))
        else:
            unresolved.add(net)
    result.divided.sort(key=lambda clock: clock.names[0])
    result.unknown = sorted((names[net] or ["(unnamed net)"])[0] for net in unresolved)
    return result


def write_sdc(path: Path, ports: list[str], divided: list[DividedClock]) -> None:
    """LibreLane's base.sdc, with every clock instead of the first one.

    Clocks on different ports are asynchronous to each other. A divided clock is constrained at
    half its source clock, the fastest one flip-flop can make: exact for a divide-by-two, and
    stricter than the design needs for a slower one. Ports are timed against the port clocks. A
    unit that needs more names its own file in LIBRELANE_SDC_FILE.
    """
    lines = [
        "# Written by run_librelane_unit.py: every clock the registers use (BUG-097)",
        "set period $::env(CLOCK_PERIOD)",
        "set io_delay [expr $period * $::env(IO_DELAY_CONSTRAINT) / 100]",
        *(f"create_clock -name {{{port}}} -period $period [get_ports {{{port}}}]" for port in ports),
    ]
    if divided:
        lines += [
            "# The register output driving a net, by any of the net's names",
            "proc iadtm_net_driver {names} {",
            "    foreach net [get_nets *] {",
            "        set name [string map {\\\\ {}} [get_property $net full_name]]",
            "        if {[lsearch -exact $names $name] < 0} { continue }",
            "        foreach pin [get_pins -of_objects $net] {",
            "            if {[get_property $pin direction] eq \"output\"} { return $pin }",
            "        }",
            "    }",
            "    error \"no driver found for divided clock [lindex $names 0]\"",
            "}",
        ]
    groups = {port: [port] for port in ports}
    for index, clock in enumerate(divided):
        source = clock.sources[0]
        name = f"div_{index}_{source}"
        lines.append(f"# {clock.names[0]}: {clock.sinks} clocked cell(s) before synthesis")
        lines.append(
            f"create_generated_clock -name {{{name}}} -source [get_ports {{{source}}}] -divide_by 2 "
            f"[iadtm_net_driver [list {' '.join('{' + item + '}' for item in clock.names)}]]"
        )
        groups[source].append(name)
    if len(ports) > 1:
        lines.append("set_clock_groups -asynchronous " + " ".join(
            "-group [get_clocks {" + " ".join(group) + "}]" for group in groups.values()))
    lines += [
        "set data_inputs {}",
        "foreach port [all_inputs] {",
        f"    if {{[lsearch -exact {{{' '.join(ports)}}} [get_property $port full_name]] < 0}} {{ lappend data_inputs $port }}",
        "}",
    ]
    for index, port in enumerate(ports):
        add = " -add_delay" if index else ""
        lines.append(f"if {{[llength $data_inputs]}} {{ set_input_delay $io_delay{add} -clock {{{port}}} $data_inputs }}")
        lines.append(f"set_output_delay $io_delay{add} -clock {{{port}}} [all_outputs]")
    lines += [
        "set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]",
        "if {[info exists ::env(MAX_TRANSITION_CONSTRAINT)]} { set_max_transition $::env(MAX_TRANSITION_CONSTRAINT) [current_design] }",
        "if {[info exists ::env(MAX_CAPACITANCE_CONSTRAINT)]} { set_max_capacitance $::env(MAX_CAPACITANCE_CONSTRAINT) [current_design] }",
        "if {![info exists ::env(SYNTH_CLK_DRIVING_CELL)]} { set ::env(SYNTH_CLK_DRIVING_CELL) $::env(SYNTH_DRIVING_CELL) }",
        "lassign [split $::env(SYNTH_DRIVING_CELL) /] cell pin",
        "if {[llength $data_inputs]} { set_driving_cell -lib_cell $cell -pin $pin $data_inputs }",
        "lassign [split $::env(SYNTH_CLK_DRIVING_CELL) /] cell pin",
        f"set_driving_cell -lib_cell $cell -pin $pin [get_ports {{{' '.join(ports)}}}]",
        "set_load [expr $::env(OUTPUT_CAP_LOAD) / 1000.0] [all_outputs]",
        "set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [all_clocks]",
        "set_clock_transition $::env(CLOCK_TRANSITION_CONSTRAINT) [all_clocks]",
        "set_timing_derate -early [expr 1.0 - $::env(TIME_DERATING_CONSTRAINT) / 100.0]",
        "set_timing_derate -late [expr 1.0 + $::env(TIME_DERATING_CONSTRAINT) / 100.0]",
        "if {[info exists ::env(OPENLANE_SDC_IDEAL_CLOCKS)] && $::env(OPENLANE_SDC_IDEAL_CLOCKS)} {",
        "    unset_propagated_clock [all_clocks]",
        "} else {",
        "    set_propagated_clock [all_clocks]",
        "}",
        "",
    ]
    path.write_text("\n".join(lines))
