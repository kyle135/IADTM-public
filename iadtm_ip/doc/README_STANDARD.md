# IADTM — Unit `README.md` Standard

**Reference file:** `iadtm_ip/units/axim/axim_gpio/README.md`
**Last updated:** 2026-08-19
**Status:** Active — all new and modified unit READMEs must conform.

This document defines the structure and conventions for the `README.md` that
lives at the root of every IADTM IP unit (i.e.
`iadtm_ip/units/<group>/<unit>/README.md`). The aim is that a reader can scan
any unit README and find the same information in the same place.

---

## 1. General Rules

| Rule | Value |
|------|-------|
| **File location** | `iadtm_ip/units/<group>/<unit>/README.md`. Exactly one README per unit. |
| **File name** | Always `README.md` (uppercase R, lowercase `.md`). |
| **Format** | GitHub-flavored Markdown (CommonMark + GFM tables + fenced code blocks). |
| **Line width** | Soft-wrap at **90 columns** in source. Tables and code blocks may exceed; never wrap them mid-cell. |
| **Numbered sections** | Top-level sections **1–11** are numbered. Sub-sections use dotted numbers (`§4.2`, `§9.1`). The Appendix is unnumbered. |
| **Section dividers** | Between every top-level section, insert a `---` horizontal rule on its own line, blank line above and below. |
| **Anchor format** | GitHub auto-anchors. A heading such as `### 5.1 Address Decode` uses the fragment `#51-address-decode` — punctuation drops and spaces become `-`. |
| **Cross-refs to other docs** | Relative paths only. E.g. [`iadtm_ip/doc/CODING_STANDARDS.md`](CODING_STANDARDS.md). |
| **Issue tracking** | Category, priority, and open/closed status live only in the repository [`ISSUES.md`](../../ISSUES.md). |

---

## 2. Document Frame

Every unit README starts with the same opening four blocks, in this order:

```markdown
# <unit_name>

**Unit path:** `iadtm_ip/units/<group>/<unit>`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

<One short paragraph (2–4 sentences). What the unit *is*, the bus / protocol
it speaks, and what is parameterizable. No marketing language. No diagrams
here — those belong in §6.>

---

## Table of Contents
```

Rules:

- The H1 title is **only** the unit name (matches the top-level module name and
  the directory name). No tagline, no version.
- The unit path block uses inline code (backticks) around the path.
- The repository tracker block is required. Adjust the relative path for units nested
  more deeply than `units/<group>/<unit>`.
- The lead paragraph is a précis, not an overview — keep it to a few lines.
  The deeper "Overview" goes in §1.
- A `---` divider sits between the lead paragraph and the TOC.

---

## 3. Table of Contents

The TOC is a manually-maintained ordered list with sub-bullets for each
sub-section. Update it whenever a section is added/removed/renumbered.

```markdown
## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
   - 4.1 [Clocks and Resets](#41-clocks-and-resets)
   - 4.2 [<Interface group A>](#42-interface-group-a)
   - 4.<n> [<Interface group N>](#4n-interface-group-n)
5. [Register Map](#5-register-map)            <!-- omit for non-register-mapped units -->
   - 5.1 [Address Decode](#51-address-decode)
   - 5.<n> [<REGISTER_NAME> (0xNN)](#5n-register_name-0xnn)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [Write Protocol](#61-write-protocol)
   - 6.2 [Read Protocol](#62-read-protocol)
   - 6.3 [Reset](#63-reset)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
8. [Register-Map Generation (PeakRDL)](#8-register-map-generation-peakrdl)   <!-- omit if no RDL -->
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
  - 9.2 [Legacy Mapped Synthesis (sky130hd)](#92-orfs-mapped-synthesis-sky130hd)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)
- [Appendix: Recommended VS Code Extensions for This README](#appendix-recommended-vs-code-extensions-for-this-readme)
```

Required vs. optional sections:

| Section | Required? | Omit when… |
|---------|-----------|------------|
| 1 Overview | Required | — |
| 2 HDL Files | Required | — |
| 3 Parameters | Required | Unit has zero parameters — list as “_none_”. |
| 4 Port Map | Required | — |
| 5 Register Map | Conditional | Unit has no memory-mapped registers (e.g. a pure datapath block). |
| 6 Protocol Behavior | Required | — (always describe at least reset behavior) |
| 7 Verification | Required | — (if no TB, say so explicitly) |
| 8 Register-Map Generation (PeakRDL) | Conditional | Unit has no `rdl/*.rdl` source. |
| 9 Synthesis Results (Yosys) | Required | — |
| 10 Known Issues / TODO | Required | If none, say “No known functional issues.” |
| 11 Revision History | Required | — |
| Appendix: VS Code Extensions | Required when §6 contains WaveDrom blocks | Otherwise omit. |

When a conditional section is omitted, also remove its TOC entry and renumber
nothing — keep the remaining sections at their canonical numbers (i.e. §1–4
then §6 if §5 is dropped is **not** allowed; renumber so the remaining
sections are contiguous). The canonical numbers above are the target shape
for a fully-featured register-mapped unit; simpler units have fewer entries
but use the same titles.

---

## 4. Section Reference

### 4.1 §1 Overview

A 1–3 paragraph description aimed at someone who has never seen the unit.
Cover:

- What the unit does at a register / interface level (not implementation).
- The register count or interface count, and what each is for.
- The parameter constraints that matter (e.g. `N <= D`).
- Any datapath / pipeline shape that affects how a caller uses it.

Do **not** repeat the port map or register map here — link to §4 / §5 instead.

### 4.2 §2 HDL Files

A single table listing every `.sv` / `.svh` file under `hdl/` that the unit
contributes:

```markdown
| File | Module | Status |
|------|--------|--------|
| `hdl/<unit>.sv` | `<unit>` | **Complete** |
| `hdl/<helper>.sv` | `<helper>` | **WIP** |
```

`Status` is one of: **Complete**, **WIP**, **Deprecated**.

### 4.3 §3 Parameters

One row per `parameter` in the top module. Defaults must match the SV source.

```markdown
| Parameter | Default | Description |
|-----------|---------|-------------|
| `N`       | `8`     | <one-sentence description> |
```

If the unit has constraints between parameters (e.g. `N <= D`), state them
immediately under the table as a one-line `Constraint:` note.

### 4.4 §4 Port Map

Ports are grouped by interface — one sub-section per group. The first
sub-section (§4.1) is always **Clocks and Resets**. Subsequent sub-sections
follow the order of the port list in the SV source.

Each sub-section is a four-column table:

```markdown
| Port            | Dir | Width     | Description |
|-----------------|-----|-----------|-------------|
| `i_<name>`      | in  | 1         | <description> |
| `o_<name>`      | out | `[A-1:0]` | <description> |
| `t_<name>`      | inout | 1       | <description> |
```

Conventions:

- Port names carry the `i_` / `o_` / `t_` prefix exactly as declared in the SV
  source (see [`CODING_STANDARDS.md` §3.2](CODING_STANDARDS.md)).
- `Width` is a literal bit count for fixed-width ports, or an SV range
  expression in inline code (`` `[A-1:0]` ``, `` `[D/8-1:0]` ``) for
  parameterized widths.
- `Dir` values: `in`, `out`, `inout`.
- A short note immediately under the §4 banner (above §4.1) reminds readers
  of the prefix convention and links to the coding standard.

### 4.5 §5 Register Map (conditional)

Include this section only if the unit has memory-mapped registers. Structure:

- **§5.1 Address Decode** — a single offset-vs-name table, plus a sentence
  describing whether the decoder uses full-width compare or alias-style
  partial compare, and what happens on unmapped accesses (OKAY vs SLVERR).
- **§5.N <REGISTER_NAME> (0xNN)** — one sub-section per register. Each gives
  a 1–2 sentence prose description followed by a five-column bit-field table:

  ```markdown
  | Bits      | Name   | Access | Reset | Description |
  |-----------|--------|--------|-------|-------------|
  | `[D-1:N]` | —      | RO     | `0`   | Reserved. Reads as zero. |
  | `[N-1:0]` | `data` | R/W    | `0`   | <description> |
  ```

  - `Access` values: `R/W`, `RO`, `WO`, `R/W1C`, etc.
  - `Reset` is the reset value (or the source signal for live signals such
    as `i_gpio_in`).
  - Reserved bits **must** be shown explicitly as a row in the table.

If a SystemRDL source-of-truth exists, the §5 banner cites it:

```markdown
**Source of truth:** [`rdl/<unit>.rdl`](rdl/<unit>.rdl) (SystemRDL 2.0). This
README mirrors the RDL — regenerate IP-XACT / C-header / HTML artifacts via
the `rdl-*` Makefile targets (see [§8](#8-register-map-generation-peakrdl)).
```

### 4.6 §6 Protocol Behavior

Always present. Three required sub-sections:

- **§6.1 Write Protocol** (or master-driven channel) — prose + WaveDrom.
- **§6.2 Read Protocol** (or slave-response channel) — prose + WaveDrom.
- **§6.3 Reset** — prose only.

The §6 banner gives a one-line note on the WaveDrom format and links to the
online editor:

```markdown
Timing diagrams below are [WaveDrom](https://wavedrom.com/) JSON. Paste the
fenced block into <https://wavedrom.com/editor.html> for a rendered waveform,
or use a WaveDrom-aware Markdown preview.
```

Each protocol sub-section follows the pattern:

1. 1–2 paragraphs describing the handshake, capture flops, and edge cases.
2. A single ` ```wavedrom ` fenced JSON block (one diagram per sub-section).
3. Optional bullet list of commit/decode semantics if the case analysis is
   non-trivial.

**Do not** include ASCII-art fallbacks under WaveDrom blocks. Readers without
a WaveDrom-aware preview should use the online editor (linked in §6 banner
and in the Appendix).

WaveDrom block shape:

````markdown
```wavedrom
{ "signal": [
    { "name": "i_clk",        "wave": "p........" },
    { "name": "i_<input>",    "wave": "01...0..." },
    { "name": "o_<output>",   "wave": "10....1.." }
  ],
  "head":   { "text": "<one-line description of the scenario>" },
  "config": { "hscale": 1 }
}
```
````

Use the standard WaveDrom conventions: lowercase signals listed top-down,
clock first, then valids, then readys, then payloads. `head.text` is the
caption — a short imperative sentence describing the scenario.

§6.3 Reset describes reset polarity, sensitivity (`@(posedge i_clk, negedge
i_rst_n)` per the coding standard), and what state clears to which value.
Reference §5 if the reset row of the register table already documents the
register reset values.

### 4.7 §7 Verification

Three sub-sections:

- **§7.1 Files** — table of every TB / HVL file, status, one-line description.
- **§7.2 Test Cases** — table with one row per directed test case
  (`T1`, `T2`, …). Description should be one sentence each, action-oriented.
- **§7.3 How to Run** — fenced bash block showing the standard make targets,
  followed by the expected `=== SUMMARY: N PASS, 0 FAIL ===` line.

Standard make targets to list:

```bash
cd iadtm_ip/units/<group>/<unit>
make verilator_all    # Verilator (iadtm_ip/inc/tools.mk picks the version)
make xilinx_all       # Vivado xsim
make questa_all       # Questa / ModelSim
make clean
```

If the unit has a UVM environment, add a fourth sub-section §7.4 listing the
UVM tests and how to invoke them.

### 4.8 §8 Register-Map Generation (PeakRDL) (conditional)

Include only if the unit has a `rdl/*.rdl` source. List every PeakRDL `make`
target as a table:

```markdown
| Target | Output | Purpose |
|--------|--------|---------|
| `make rdl-regblock` | `rdl/gen/…` | Generated decode logic |
| `make rdl-header`   | `rdl/gen/<unit>_regs.h` | C header |
| `make rdl-html`     | `rdl/gen/docs/` | HTML reference |
| `make rdl-ipxact`   | `ipxact/memoryMap.xml` | IP-XACT memory-map |
| `make rdl-all`      | all of the above | One-shot generation |
| `make rdl-clean`    | — | Remove all generated artifacts |
```

State the pip install command for the PeakRDL toolchain at the top of the
section, and note whether the unit's SV currently uses hand-written decode or
the regblock target.

### 4.9 §9 Synthesis Results (Yosys)

Use two sub-sections: Flow (§9.1) and LibreLane Results (§9.2).

- **§9.1 Flow** — document the shared targets and any per-unit overrides:

  | Make target | Purpose |
  |-------------|---------|
  | `make librelane_prepare` | Elaborate the HDL closure with slang and generate `.librelane_prep/<top>_native/config.json` |
  | `make librelane_synth` | Run the native LibreLane flow through `Yosys.Synthesis` |
  | `make librelane` | Run the full LibreLane ASIC implementation flow |
  | `make synthesize_design` | Compatibility alias for `librelane_synth` |
  | `make layout` | Compatibility alias for `librelane` |

  Record `LIBRELANE_TOP`, `LIBRELANE_CLOCK_PORT`,
  `LIBRELANE_CLOCK_PERIOD`, and `LIBRELANE_SLANG_OPTS` when the unit
  overrides their defaults. `LIBRELANE_TOP` defaults to the unit's
  `FPGA_SYNTH_TOP` when the Makefile sets one before including `tools.mk`, and
  to `UNIT_NAME` otherwise; it may name several tops, prepared one after
  another. The clocks are traced from the design's registers, so
  `LIBRELANE_CLOCK_PORT` is not needed for a clock with an unusual name: with
  several clock ports, or a clock divided by a flip-flop, the runner writes
  `.librelane_prep/<top>_native/clocks.sdc` with all of them, ports
  asynchronous to each other and a divided clock at half its source. A unit
  that needs other constraints names its file in `LIBRELANE_SDC_FILE`. A unit
  with hard macros puts their views, placement and power hookup in a JSON file
  of LibreLane variables named in `LIBRELANE_CONFIG_FILE` (example:
  `units/memory/ecc_memory/syn/librelane.json`). The runner maps for speed
  (`SYNTH_STRATEGY` `DELAY 1`) and repairs setup to a margin of 1.2 ns after
  clock tree synthesis and 1.0 ns after global routing, so that 10 ns also
  holds at the slow corner. LibreLane only warns when just that corner misses,
  so read its slack. A few units come out faster mapped for area; those set
  `SYNTH_STRATEGY` in `LIBRELANE_CONFIG_OVERRIDES`, with a comment. The
  runner also keeps sky130's delay cells (`clkdlybuf*`, `dlymetal*`) out of
  the layout, because design repair used them as fanout buffers at about 1 ns
  each; hold repair uses `dlygate4sd3_1`, which stays. A unit that does better
  with them sets `EXTRA_EXCLUDED_CELLS=[]` the same way. Timing repair works on
  wire values fitted to extracted layouts for each corner (`LAYERS_RC`, in
  `sky130_wire_rc` of the runner), because the tech LEF's capacitance leaves out
  coupling and is about half of what is extracted after routing. Check
  the `Clock:` line and any `WARNING` the runner prints. The repository-wide
  preparation check is
  `make -C iadtm_ip librelane-prepare`; it skips directories marked with
  `NO_HDL.md`. On a host without the `/NAS` tool installs, set
  `LIBRELANE_PYTHON`, `LIBRELANE_PREPROCESS_YOSYS` (a Yosys with the slang
  plugin) and `LIBRELANE_PDK_ROOT` in the environment.
- **§9.2 LibreLane Results** — report the LibreLane version, PDK/SCL, run tag,
  synthesis cell count, area, timing summary, and final-view paths. Read the
  values from `runs/<top>_native/final/metrics.json` and the final LibreLane
  views; do not copy historical results from a different flow and relabel them.

  Refresh results with `make librelane_synth` for synthesis-only changes or
  `make librelane` for physical implementation changes. Any table generated by
  the retired flow must remain clearly labeled as a legacy baseline until it is
  replaced by measured LibreLane output.

§9's numbers are pre-place-and-route (not vendor P&R) and are intended as
regression guards. The mapped table is against sky130hd liberty but is still
pre-routing — it gives a foundry-realistic FF / area baseline.

§9 has exactly two sub-sections. Do **not** add generic-mapping, coverage,
FF-reconciliation, or vendor-target sub-sections — those belong in dedicated
follow-up sections or other documents.

### 4.10 §10 Known Issues / TODO

This section holds unit-local technical context only. Open/closed status, category, and
priority are maintained centrally in `ISSUES.md`; do not create a second task list here.
If there are no functional issues, state so explicitly:

```markdown
No known functional issues. See the [central issue index](<relative-path>/ISSUES.md) for
repository-wide work.
```

If the central tracker links here for detailed design context, use ordinary bullets rather
than GFM task-list syntax:

```markdown
- **<short title>.** <description, including cost and benefit>.
```

Conventions:

- Do not use GFM task-list syntax in unit READMEs. A checkbox outside `ISSUES.md` creates
  a second, unprioritized status source.
- Bold the title of each item; follow with one or two sentences of detail.
- The linked central row supplies the Bug, Feature, Verification, or Hardware category
  and its P0–P3 priority.
- Resolved items do **not** belong here. They live in §11 paired with the commit that
  resolved them. End §10 with a one-liner pointing to §11:

  ```markdown
  Closed items and the changes that resolved them are recorded in
  [§11 Revision History](#11-revision-history).
  ```

  **Closing-the-loop procedure** — required whenever a commit resolves a tracked item:

  1. **Delete** its row from `ISSUES.md`; do not leave a closed row in the open index.
  2. Delete or rewrite any corresponding context bullet in §10.
  3. Add (or extend, if `_pending_`) a row in §11 whose **Resolved Issues** column names
     the central issue ID. The Summary column captures the *what* and *why* of the change.
  4. After `git commit`, replace the row's `_pending_` / `_TBD_` cells
     with the real date and short hash.

  An issue must be in exactly one status source: present in `ISSUES.md` (open), or absent
  there and recorded in revision history (closed).

### 4.11 §11 Revision History

A four-column table, **newest entries on top**:

```markdown
| Date       | Commit    | Summary | Resolved Issues |
|------------|-----------|---------|-----------------|
| _pending_  | _TBD_     | **<title>.** <prose summary>. | • <issue 1> <br>• <issue 2> |
| 2026-04-30 | `69c28e5` | <summary>. | _n/a_ |
```

Rules:

- **Date** is the commit date in `YYYY-MM-DD` (ISO 8601). For unmerged work,
  use the literal `_pending_`.
- **Commit** is the short hash in backticks (e.g. `` `69c28e5` ``), or the
  literal `_TBD_` for unmerged work.
- **Summary** opens with a bolded title (the same title you'd use in the
  commit message subject), followed by a prose summary of the change.
  Mention every file touched at a high level and every behavioral change.
- **Resolved Issues** is the explicit link between this revision and any
  item that was previously listed in §10. Use one of:
  - A bulleted list (with `<br>` separators between bullets for table-cell
    rendering): `• <issue 1> <br>• <issue 2>`.
  - `_none_` if the revision did not resolve any §10 items (e.g. a pure
    refactor / style commit).
  - `_n/a_` for historical entries from before §10 was tracked.

The instruction sentence above the table is constant:

```markdown
Newest entries on top. Update each _pending_ row with the real commit hash
after `git commit`.
```

Do **not** restructure §11 as nested headings — the standard is a flat
four-column table. The Resolved Issues column ensures that closed §10 items
are paired with the commit that closed them; the table format keeps that
linkage scannable.

### 4.12 Appendix: VS Code Extensions

Include this appendix only if §6 contains WaveDrom blocks. The appendix is
unnumbered and sits below §11. Use the exact wording from the reference
README — both extensions, marketplace IDs, and the
`<https://wavedrom.com/editor.html>` no-install fallback.

---

## 5. Markdown Conventions

| Element | Convention |
|---------|------------|
| Tables | GFM pipes. Always include a header row and an alignment row. Pad cells with one space inside each pipe for readability in source; rendering ignores the padding. |
| Inline code | Single backticks for all signal names, register names, types, file paths, and tool commands. |
| Code fences | Triple backticks with an explicit language tag (` ```bash `, ` ```systemverilog `, ` ```wavedrom `, ` ```markdown `). Never untagged. |
| Bold | Use sparingly for the **first reference** to a defined concept, or to highlight a single metric in a results table. |
| Italic | Use for `_placeholder_` values in templates (e.g. `_pending_`, `_TBD_`, `_none_`, `_n/a_`). |
| Em-dash | Use `—` (Unicode U+2014) for parenthetical asides. Do not use `--`. |
| Section dividers | `---` on a line by itself, with a blank line above and below, between every top-level section. |
| Links to repo files | Relative paths from the README's location, in `[text](relative/path.md)` form. |
| External links | Auto-link form `<https://…>` for bare URLs; markdown link form `[text](https://example.com)` when wrapping prose. |

---

## 6. What to Avoid

| Anti-pattern | Preferred alternative |
|---|---|
| Multiple titles, taglines, or "version" lines under the H1 | H1 = unit name only. |
| Embedding the port map or register map inside §1 Overview | Link to §4 / §5 from §1. |
| ASCII-art timing diagrams under WaveDrom blocks | WaveDrom only; link to the online editor in §6 banner and Appendix. |
| `## 9.3` / `## 9.4` sub-sections in Synthesis | §9 is two sub-sections (Flow + Legacy Mapped Synthesis) only. |
| GFM issue checkboxes in unit READMEs | Track open status, category, and priority in `ISSUES.md`; keep only ordinary explanatory bullets in §10. |
| Recording resolved issues inside §10 | Delete or rewrite the context bullet; describe the resolution in §11's *Summary* + *Resolved Issues* columns, paired with the commit. See [§4.10](#410-10-known-issues--todo). |
| Restructuring §11 as nested H3 headings per revision | §11 is a flat four-column table. |
| Mixing bullet-list and table forms inside §11 cells | Cells use plain prose for *Summary*; bullets with `<br>` separators for *Resolved Issues*. |
| Coverage metrics, FF reconciliation tables, ltp output in §9 | §9 is a mapped yosys/ORFS summary table only. Coverage / vendor P&R results belong elsewhere. |
| Omitting `sky130_fd_sc_hd__df*` cell rows in §9.2, or quoting the stale pre-`abc -liberty` stat block | Show every `df*` cell that appears in the **final** stat block of `<top>_orfs_synth.log` (post-`abc -liberty`). A missing mapped table, or one that quotes pre-mapping counts, defeats the regression guard — `axim_uart`-style broken synth (all `$scopeinfo`, zero real cells) is exactly what §9.2 is meant to catch. See [§4.9](#49-9-synthesis-results-yosys). |
| Letting §9.2 numbers drift from the live `<top>_orfs_synth.log` | Every commit that touches `hdl/*.sv` (or a dependency the unit pulls into synth) must refresh the mapped table. Run `make librelane_synth` in the unit dir, or `make -C iadtm_ip orfs-survey` for the whole tree. Stale numbers are worse than no numbers — they look authoritative. |
| Auto-generated TOCs | TOC is maintained by hand. Out-of-sync TOC is a documentation bug. |
| README at any path other than the unit root | One README per unit, named `README.md`, at the unit's top-level directory. |

---

## 7. Deferred / Phased Improvements

| Item | Status | Notes |
|------|--------|-------|
| Auto-validate the TOC against actual headings | Deferred | Future CI lint; for now, manual review during code review. |
| Auto-render WaveDrom to SVG at commit time | Deferred | Would let GitHub render diagrams without a previewer. |
| Mandate `_pending_` row resolution before merge | Deferred | Currently checked at code review. |
