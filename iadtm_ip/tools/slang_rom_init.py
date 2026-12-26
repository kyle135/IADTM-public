#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Put the words of ``$readmemh`` / ``$readmemb`` files into a netlist from slang (BUG-105).

slang's Yosys front end (``read_slang``) accepts ``$readmemh`` and drops it without a message. A
ROM loaded that way reaches synthesis with no contents, its outputs become constants, and the
logic behind them goes, while the run still passes timing, DRC and LVS.

``find_loads`` elaborates the same sources with pyslang, the Python build of slang, and lists the
file loads that run in the design's ``initial`` blocks: the memory, the file and the address
range. ``read_words`` reads a file. ``initial_blocks`` matches the loads with the memories of the
elaborated design (Yosys JSON) and gives, per module, a Verilog ``initial`` block with the words.
A memory that the design also writes is a RAM, which has no contents at power-up in silicon, so
its file is left out and reported. Anything else that cannot be carried over stops the run.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from pathlib import Path

import slang_reset_ties

READMEM = re.compile(r"\$readmem[hb]\b")


@dataclass(frozen=True)
class Load:
    path: str             # hierarchical name of the memory, as slang writes it: top.inst.mem
    file: str             # as the design names it
    base: int             # 16 or 2
    width: int            # bits in a word
    left: int             # declared range of the array, [left:right]
    right: int
    start: int | None     # address range given in the call
    finish: int | None


def may_load(sources: list[Path], includes: list[Path]) -> bool:
    """False when no source or include file names $readmemh or $readmemb."""
    files = list(sources)
    for include in includes:
        files += [path for path in include.iterdir() if path.suffix in (".v", ".sv", ".vh", ".svh") and path.is_file()]
    return any(READMEM.search(path.read_text(errors="replace")) for path in files)


def find_loads(sources: list[Path], includes: list[Path], top: str, defines: list[str],
               extra_options: list[str]) -> list[Load]:
    """The $readmemh and $readmemb calls that the design's initial blocks run, in order."""
    compilation = slang_reset_ties.elaborate(
        sources, includes, top, defines, extra_options, "finding the $readmemh files (BUG-105)")
    import pyslang as ps

    source_manager = compilation.sourceManager
    loads: list[Load] = []

    def text(node) -> str:
        syntax = getattr(node, "syntax", None)
        return str(syntax) if syntax is not None else ""

    def fail(symbol, node, reason: str):
        line = source_manager.getLineNumber(node.sourceRange.start)
        raise SystemExit(f"$readmemh in {symbol.hierarchicalPath or top}, line {line}: {reason} (BUG-105)")

    def call(expr, symbol):
        name = getattr(expr, "subroutineName", "")
        if name not in ("$readmemh", "$readmemb"):
            return
        arguments = list(expr.arguments)
        file_value = arguments[0].eval(ps.ast.EvalContext(symbol))
        file_name = file_value.convertToStr().value if file_value else None
        if not isinstance(file_name, str) or not file_name:
            fail(symbol, expr, "the file name is not a constant")
        memory = arguments[1]
        while isinstance(memory, (ps.ast.ConversionExpression, ps.ast.AssignmentExpression)):
            memory = memory.operand if isinstance(memory, ps.ast.ConversionExpression) else memory.left
        array = memory.type.canonicalType
        if not isinstance(memory, ps.ast.ValueExpressionBase) or not isinstance(array, ps.ast.FixedSizeUnpackedArrayType) \
                or not array.elementType.isIntegral:
            fail(symbol, expr, "only a whole one-dimensional memory of packed words is supported")
        limits = []
        for argument in arguments[2:4]:
            value = slang_reset_ties._const(argument, symbol)
            if value is None:
                fail(symbol, expr, "the address range is not constant")
            limits.append(value)
        limits += [None] * (2 - len(limits))
        loads.append(Load(memory.symbol.hierarchicalPath, file_name, 16 if name == "$readmemh" else 2,
                          array.elementType.bitWidth, array.range.left, array.range.right, *limits))

    def walk(stmt, symbol):
        if isinstance(stmt, ps.ast.BlockStatement):
            walk(stmt.body, symbol)
        elif isinstance(stmt, ps.ast.StatementList):
            for item in stmt.list:
                walk(item, symbol)
        elif isinstance(stmt, ps.ast.ExpressionStatement):
            if isinstance(stmt.expr, ps.ast.CallExpression):
                call(stmt.expr, symbol)
        elif isinstance(stmt, ps.ast.ConditionalStatement):
            if not READMEM.search(text(stmt)):
                return
            taken = True
            for condition in stmt.conditions:
                value = condition.expr.eval(ps.ast.EvalContext(symbol))
                if not value or condition.pattern is not None:
                    fail(symbol, stmt, "the condition around it is not constant")
                taken = taken and value.isTrue()
            if taken:
                walk(stmt.ifTrue, symbol)
            elif stmt.ifFalse is not None:
                walk(stmt.ifFalse, symbol)
        elif READMEM.search(text(stmt)):
            fail(symbol, stmt, f"a call inside a {type(stmt).__name__} is not supported")

    def visit(symbol):
        if isinstance(symbol, ps.ast.GenerateBlockSymbol) and symbol.isUninstantiated:
            return ps.ast.VisitAction.Skip
        if not isinstance(symbol, ps.ast.ProceduralBlockSymbol):
            return ps.ast.VisitAction.Advance
        if symbol.procedureKind == ps.ast.ProceduralBlockKind.Initial:
            walk(symbol.body, symbol)
        return ps.ast.VisitAction.Skip

    # The root also holds modules that this design does not use, such as other tops in the file list
    for instance in compilation.getRoot().topInstances:
        instance.visit(visit)
    return loads


def read_words(load: Load, design_dir: Path) -> dict[int, str]:
    """{address: Verilog literal} from the file, placed as IEEE 1800 21.4 says."""
    path = Path(load.file)
    path = path if path.is_absolute() else design_dir / path
    if not path.is_file():
        raise SystemExit(f"{load.path} loads {load.file}, which is not there: {path} (BUG-105)")
    low, high = sorted((load.left, load.right))
    first = low if load.start is None else load.start
    last = high if load.finish is None else load.finish
    step = -1 if load.start is not None and load.finish is not None and last < first else 1
    span = range(min(first, last), max(first, last) + 1)
    digits, bits = ("0123456789abcdefxz?", 4) if load.base == 16 else ("01xz?", 1)
    contents = re.sub(r"/\*.*?\*/|//[^\n]*", " ", path.read_text(errors="replace"), flags=re.S)
    words: dict[int, str] = {}
    address = first
    for token in contents.split():
        if token.startswith("@"):
            address = int(token[1:].replace("_", ""), 16)
            continue
        word = token.replace("_", "").lower()
        if not word or word.strip(digits):
            raise SystemExit(f"{path}: {token!r} is not a base-{load.base} word (BUG-105)")
        if address not in span or not low <= address <= high:
            raise SystemExit(f"{path}: address {address} is outside {load.path}'s range (BUG-105)")
        word = word.replace("?", "z")
        if not re.search("[xz]", word):
            value = int(word, load.base)
            if value >> load.width:
                raise SystemExit(f"{path}: {token} does not fit {load.path}'s {load.width}-bit words (BUG-105)")
            words[address] = f"{load.width}'h{value:x}"
        else:
            words[address] = f"{load.width}'{'h' if bits == 4 else 'b'}{word[-(-(-load.width // bits)):]}"
        address += step
    return words


def initial_blocks(design_json: Path, loads: list[Load], design_dir: Path) -> tuple[dict[str, str], list[str]]:
    """Verilog initial blocks by module name, and a message for each load."""
    modules = json.loads(Path(design_json).read_text()).get("modules", {})
    memories: dict[str, tuple[str, str, dict]] = {}
    written: set[str] = set()
    other_names: set[str] = set()
    for module_name, module in modules.items():
        # With --keep-hierarchy each instance is a module of its own, named module$top.inst.inst
        prefix = module_name.partition("$")[2] or module_name
        for name, memory in module.get("memories", {}).items():
            memories[f"{prefix}.{name}"] = (module_name, name, memory)
        for cell in module.get("cells", {}).values():
            if cell.get("type", "").startswith("$memwr"):
                written.add(f"{prefix}.{cell['parameters']['MEMID'].lstrip(chr(92))}")
        other_names.update(f"{prefix}.{name}" for name in module.get("netnames", {}))
    blocks: dict[str, list[str]] = {}
    messages: list[str] = []
    for load in loads:
        if load.path not in memories:
            if any(name == load.path or name.startswith(load.path + "[") for name in other_names):
                raise SystemExit(f"{load.path} loads {load.file} but is not a memory in the netlist (BUG-105)")
            messages.append(f"{load.path} is not used, so {load.file} is not loaded")
            continue
        if load.path in written:
            messages.append(f"WARNING: {load.path} is a RAM, which powers up without {load.file} in silicon; not loaded")
            continue
        module_name, name, memory = memories[load.path]
        if memory["width"] != load.width or memory["size"] != abs(load.left - load.right) + 1:
            raise SystemExit(f"{load.path} has another shape in the netlist (BUG-105)")
        words = read_words(load, design_dir)
        offset = memory["start_offset"] - min(load.left, load.right)
        blocks.setdefault(module_name, []).extend(
            f"    \\{name} [{address + offset}] = {word};" for address, word in sorted(words.items()))
        messages.append(f"{load.path}: {len(words)} of {memory['size']} words from {load.file}")
    return {module: "  initial begin\n" + "\n".join(lines) + "\n  end\n" for module, lines in blocks.items()}, messages


def insert_blocks(verilog: Path, blocks: dict[str, str]) -> None:
    """Add each block at the end of its module."""
    text = verilog.read_text()
    for module, block in blocks.items():
        header = re.search(rf"^module (\\)?{re.escape(module)}\s*[(;#]", text, re.M)
        if header is None:
            raise SystemExit(f"{verilog}: module {module} is not there (BUG-105)")
        end = text.index("\nendmodule", header.end()) + 1
        text = text[:end] + block + text[end:]
    verilog.write_text(text)
