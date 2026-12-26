#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Tie register bits that slang's Yosys front end leaves undriven to their reset value (BUG-091).

Older builds of the slang front end (``read_slang``, seen with the one beside Yosys 0.62 and
0.63) drop a flip-flop whose only assignment in an ``always_ff`` is in its asynchronous reset
branch, for example a register whose other writes a parameter switches off. The wire is left
with no driver, so LibreLane's synthesis check stops the run, and synthesis may give the bit
any value, though after reset it should hold its reset value for ever. Newer front ends keep
the flip-flop.

``undriven_bits`` finds the bits in an elaborated design (Yosys JSON) that are read but have no
driver. ``reset_values`` elaborates the same sources with pyslang, the Python build of slang,
and finds each such bit's value in the reset branch of the ``always_ff`` that assigns it.
``connect_commands`` gives the Yosys commands that drive each bit with that constant, which is
what the flip-flop would hold from reset on. A bit with no constant reset value is left alone
and reported.
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path
import shlex


# yosys-slang's own read_slang options, which pyslang does not know; none takes a value
YOSYS_ONLY_OPTIONS = {
    "--best-effort-hierarchy", "--keep-hierarchy", "--no-proc", "--ignore-assertions",
    "--ignore-timing", "--ignore-initial", "--no-implicit-memories", "--empty-blackboxes",
    "--extern-modules", "--no-default-translate-off-format",
}


@dataclass(frozen=True)
class UndrivenBit:
    module: str
    netname: str
    index: int  # bit within the net, 0 = LSB
    path: str   # hierarchical name of the variable, as slang writes it: top.inst.var
    names: tuple[tuple[str, int], ...] = ()  # (path, index) of every net that shares the bit, this one first


def _cell_bits(cell: dict, wanted: set[str]) -> list[int]:
    directions = cell.get("port_directions", {})
    bits: list[int] = []
    for port, connection in cell.get("connections", {}).items():
        # A cell whose port directions are unknown is assumed to both read and drive
        direction = directions.get(port, "inout")
        if direction in wanted or direction == "inout":
            bits.extend(bit for bit in connection if isinstance(bit, int))
    return bits


def undriven_bits(design_json: Path, top: str) -> list[UndrivenBit]:
    """Bits of named nets that something reads but nothing drives."""
    design = json.loads(Path(design_json).read_text())
    found: list[UndrivenBit] = []
    for module_name, module in design.get("modules", {}).items():
        if module.get("attributes", {}).get("blackbox"):
            continue
        driven: set[int] = set()
        used: set[int] = set()
        for port in module.get("ports", {}).values():
            bits = [bit for bit in port.get("bits", []) if isinstance(bit, int)]
            if port.get("direction") in ("input", "inout"):
                driven.update(bits)
            if port.get("direction") in ("output", "inout"):
                used.update(bits)
        for cell in module.get("cells", {}).values():
            driven.update(_cell_bits(cell, {"output"}))
            used.update(_cell_bits(cell, {"input"}))
        missing = used - driven
        if not missing:
            continue
        # With --keep-hierarchy each instance is a module of its own, named module$top.inst.inst
        instance_path = module_name.partition("$")[2] or module_name
        # A wire assigned from the register shares its bits, and only the register has a reset value
        names: dict[int, list[tuple[str, int, str]]] = {}
        for netname, net in sorted(module.get("netnames", {}).items(), key=lambda item: item[1].get("hide_name", 0)):
            for index, bit in enumerate(net.get("bits", [])):
                if bit in missing:
                    hdlname = net.get("attributes", {}).get("hdlname", netname)
                    path = ".".join([instance_path, *hdlname.split(" ")])
                    names.setdefault(bit, []).append((netname, index, path))
        for aliases in names.values():
            netname, index, path = aliases[0]
            found.append(UndrivenBit(module_name, netname, index, path, tuple((a[2], a[1]) for a in aliases)))
    return found


#----------------------------------------------------------------------------------------
# Reset values from pyslang
#----------------------------------------------------------------------------------------
def _strip(expr):
    import pyslang as ps

    while True:
        if isinstance(expr, ps.ast.ConversionExpression):
            expr = expr.operand
        elif isinstance(expr, ps.ast.UnaryExpression):
            expr = expr.operand
        else:
            return expr


def _statements(stmt):
    """The assignments in a statement, through blocks and lists only."""
    import pyslang as ps

    if isinstance(stmt, ps.ast.BlockStatement):
        yield from _statements(stmt.body)
    elif isinstance(stmt, ps.ast.StatementList):
        for item in stmt.list:
            yield from _statements(item)
    elif isinstance(stmt, ps.ast.ExpressionStatement) and isinstance(stmt.expr, ps.ast.AssignmentExpression):
        yield stmt.expr


def _first_conditional(stmt):
    import pyslang as ps

    while True:
        if isinstance(stmt, ps.ast.BlockStatement):
            stmt = stmt.body
        elif isinstance(stmt, ps.ast.StatementList):
            if not stmt.list:
                return None
            stmt = stmt.list[0]
        elif isinstance(stmt, ps.ast.ConditionalStatement):
            return stmt
        else:
            return None


def _const(expr, scope) -> int | None:
    """The value of a constant expression as an int, or None."""
    import pyslang as ps

    svint = getattr(expr.eval(ps.ast.EvalContext(scope)), "value", None)
    if not isinstance(svint, ps.SVInt) or svint.hasUnknown:
        return None
    return int(svint.toString(ps.LiteralBase.Decimal, False))


def _fixed_range(type_):
    if type_ is not None and type_.hasFixedRange:
        return type_.fixedRange
    return None


def _lhs_parts(expr, scope) -> list[tuple[object, int, int]] | None:
    """(variable, LSB offset, width) for each piece of an assignment target, MSB first."""
    import pyslang as ps

    if isinstance(expr, ps.ast.NamedValueExpression):
        return [(expr.symbol, 0, expr.type.bitWidth)]
    if isinstance(expr, ps.ast.ConcatenationExpression):
        parts: list[tuple[object, int, int]] = []
        for operand in expr.operands:
            sub = _lhs_parts(operand, scope)
            if sub is None:
                return None
            parts.extend(sub)
        return parts
    if isinstance(expr, ps.ast.MemberAccessExpression):
        base = _lhs_parts(expr.value, scope)
        member = expr.member
        if base is None or len(base) != 1 or not hasattr(member, "bitOffset"):
            return None
        symbol, offset, _ = base[0]
        return [(symbol, offset + member.bitOffset, expr.type.bitWidth)]
    if isinstance(expr, (ps.ast.ElementSelectExpression, ps.ast.RangeSelectExpression)):
        base = _lhs_parts(expr.value, scope)
        span = _fixed_range(expr.value.type)
        if base is None or len(base) != 1 or span is None or span.width == 0:
            return None
        symbol, offset, base_width = base[0]
        element = base_width // span.width
        little = span.left >= span.right  # [hi:lo]: index `right` is the LSB
        if isinstance(expr, ps.ast.ElementSelectExpression):
            index = _const(expr.selector, scope)
            if index is None:
                return None
            lsb_index, count = index, 1
        else:
            left = _const(expr.left, scope)
            right = _const(expr.right, scope)
            if left is None or right is None:
                return None
            kind = expr.selectionKind.name
            if kind == "Simple":
                lsb_index, count = right, abs(left - right) + 1  # [a:b] runs the way the range does
            elif kind == "IndexedUp":
                lsb_index, count = (left if little else left + right - 1), right
            else:  # IndexedDown
                lsb_index, count = (left - right + 1 if little else left), right
        position = abs(lsb_index - span.right)
        return [(symbol, offset + position * element, count * element)]
    return None


def _bits_of(value, width: int) -> str | None:
    """MSB-first string of '0', '1' and 'x' for a constant, or None."""
    import pyslang as ps

    svint = getattr(value, "value", None)
    if not isinstance(svint, ps.SVInt):
        return None
    text = svint.toString(ps.LiteralBase.Binary, False).lower().replace("z", "x")
    if len(text) < width:
        fill = text[0] if svint.isSigned and text else "0"
        if text and text[0] == "x":
            fill = "x"
        text = fill * (width - len(text)) + text
    return text[-width:]


def elaborate(
    sources: list[Path],
    includes: list[Path],
    top: str,
    defines: list[str],
    extra_options: list[str],
    purpose: str,
):
    """The design elaborated by pyslang. ``purpose`` starts the message when pyslang is missing."""
    try:
        import pyslang as ps
    except ImportError as error:
        raise SystemExit(
            f"{purpose} needs pyslang in the Python that runs this script (pip install pyslang)"
        ) from error

    driver = ps.driver.Driver()
    driver.addStandardArgs()
    args = ["slang", "--std", "1800-2017", "--single-unit", "--top", top, "--disable-instance-caching"]
    for define in defines:
        args += ["-D", define]
    args += extra_options
    for include in includes:
        args += ["-I", str(include)]
    args += [str(source) for source in sources]
    if not driver.parseCommandLine(shlex.join(args), ps.driver.CommandLineOptions()):
        raise SystemExit("pyslang could not parse its command line")
    if not driver.processOptions() or not driver.parseAllSources():
        raise SystemExit("pyslang could not read the sources")
    return driver.createCompilation()


def reset_values(
    sources: list[Path],
    includes: list[Path],
    top: str,
    defines: list[str],
    extra_options: list[str],
    wanted_paths: set[str],
) -> dict[str, dict[int, str]]:
    """For each wanted variable, the reset value of each bit an asynchronous reset assigns.

    Returns {hierarchical path: {bit: '0' | '1' | 'x'}}. Only constant reset values are kept.
    """
    compilation = elaborate(
        sources, includes, top, defines, extra_options,
        "read_slang left register bits undriven (BUG-091); tying them to their reset value",
    )
    import pyslang as ps

    values: dict[str, dict[int, str]] = {}

    def visit(symbol):
        if not isinstance(symbol, ps.ast.ProceduralBlockSymbol):
            return ps.ast.VisitAction.Advance
        body = symbol.body
        if not isinstance(body, ps.ast.TimedStatement) or not isinstance(body.timing, ps.ast.EventListControl):
            return ps.ast.VisitAction.Skip
        events = set()
        for event in body.timing.events:
            target = _strip(event.expr)
            if isinstance(target, ps.ast.NamedValueExpression):
                events.add(target.symbol.hierarchicalPath)
        if len(events) < 2:
            return ps.ast.VisitAction.Skip
        conditional = _first_conditional(body.stmt)
        if conditional is None or len(conditional.conditions) != 1:
            return ps.ast.VisitAction.Skip
        condition = _strip(conditional.conditions[0].expr)
        if not isinstance(condition, ps.ast.NamedValueExpression) or condition.symbol.hierarchicalPath not in events:
            return ps.ast.VisitAction.Skip
        for assignment in _statements(conditional.ifTrue):
            parts = _lhs_parts(assignment.left, symbol)
            if parts is None or not any(part[0].hierarchicalPath in wanted_paths for part in parts):
                continue
            width = sum(part[2] for part in parts)
            bits = _bits_of(assignment.right.eval(ps.ast.EvalContext(symbol)), width)
            if bits is None:
                continue
            position = 0
            for variable, offset, part_width in parts:
                piece = bits[position:position + part_width]
                position += part_width
                path = variable.hierarchicalPath
                if path not in wanted_paths:
                    continue
                target = values.setdefault(path, {})
                for bit in range(part_width):
                    target[offset + bit] = piece[part_width - 1 - bit]
        return ps.ast.VisitAction.Skip

    compilation.getRoot().visit(visit)
    return values


def _yosys_id(name: str) -> str:
    return name if name.startswith("$") else "\\" + name


def connect_commands(bits: list[UndrivenBit], values: dict[str, dict[int, str]]) -> tuple[list[str], list[UndrivenBit]]:
    """Yosys commands that tie each bit to its reset value, and the bits left untied."""
    by_module: dict[str, list[str]] = {}
    untied: list[UndrivenBit] = []
    for bit in bits:
        candidates = (values.get(path, {}).get(index) for path, index in bit.names or ((bit.path, bit.index),))
        value = next((candidate for candidate in candidates if candidate in ("0", "1")), None)
        if value is None:
            untied.append(bit)
            continue
        by_module.setdefault(bit.module, []).append(
            f"connect -nounset -set {_yosys_id(bit.netname)}[{bit.index}] 1'{value}"
        )
    commands: list[str] = []
    for module, lines in by_module.items():
        commands.append(f"cd {_yosys_id(module)}")
        commands.extend(lines)
        commands.append("cd ..")
    return commands, untied
