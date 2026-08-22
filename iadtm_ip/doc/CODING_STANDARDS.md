# IADTM — SystemVerilog Coding Standards

**Reference file:** `iadtm_ip/units/axis/axis_to_axim_dma/hdl/axis_to_axim_dma.sv`  
**Last updated:** 2026-08-22  
**Status:** Active — all new and modified RTL must conform.

> **Reset policy (2026-06-19):** All resets are now **synchronous, active-low**
> (`i_rst_n`, sampled on the clock edge). Asynchronous resets are no longer
> permitted in new or modified RTL. See §6 and §11. Existing async-reset RTL is
> migrated as files are touched (§15).
>
> **Naming update (2026-08-22):** The canonical reset spelling is `rst_n`
> (not `rst_n`/`resetn`/`reset_n`), and `wr`/`rd`/`adr`/`phy` are the mandatory
> abbreviations for write/read/address/physical. See §12.1. Existing RTL still
> using the old spellings is corrected as files are touched, same as the
> async-reset migration (§15).

---

## 1. General Rules

| Rule | Value |
|------|-------|
| **Language** | SystemVerilog (IEEE 1800-2017). No VHDL in any `.sv` or `.svh` file. |
| **Indentation** | 4 spaces. No tabs. (Mass-reformatting of legacy files deferred.) |
| **Line width** | Soft limit of **90 columns**. Prefer wrapping over exceeding; never exceed 120. |
| **Naming — modules/files** | `snake_case`. One module per file; filename matches module name. |
| **Naming — parameters** | `UPPER_CASE`. |
| **Naming — ports** | Mandatory direction prefix: `i_` (input), `o_` (output), `t_` (inout/bidirectional). No exceptions — clocks and resets are `i_clk`, `i_rst_n`, etc. |
| **Naming — signals/variables** | `snake_case`. Use the canonical abbreviations in §12.1 for the terms they cover; prefer descriptive names for everything else. Internal (non-port) signals carry a mandatory storage-context prefix: `r_` (registered), `c_` (combinational), `w_` (wire/connectivity). |
| **Naming — generate blocks / named blocks** | `UPPER_CASE_WITH_UNDERSCORES`. |
| **Nettype** | Every file starts with `` `default_nettype none `` and ends with `` `default_nettype wire ``. |
| **`timescale`** | Do **not** include in synthesisable RTL. Use project-level timescale in simulation wrappers only. |

---

## 2. File Header

Every `.sv` RTL file begins with this exact header block (fill in `<…>` fields):

```systemverilog
//---------------------------------------------------------------------------------------
//  Copyright (c) <YEAR> It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        <filename>.sv
//  Module:      <module_name>
//  Description:
//      <One paragraph. Wrap at 90 columns. Indent continuation lines 6 spaces.>
//
//  Date:        YYYY-MM-DD
//---------------------------------------------------------------------------------------
`default_nettype none
```

---

## 3. Module Declaration

### 3.1 Parameter block

```systemverilog
module module_name
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      AXA = 32,            // Address bus width in bits
    parameter integer      AXD = 64,            // Data bus width in bits
    parameter integer      AXB = AXD/8          // Byte-strobe width (derived)
)
```

- Parameters go in a `#(…)` block, one per line.
- Two-column comment table: code left column, description right column, separated by `//`.
- Group related parameters under a sub-header comment pair.
- Derived parameters (e.g. `AXB = AXD/8`) placed at the end of their group.

### 3.2 Port block

All ports carry a mandatory direction prefix — **no exceptions**:
**`i_`** (input), **`o_`** (output), **`t_`** (inout/bidirectional).
Clocks and resets follow the same rule: `i_clk`, `i_rst_n`, etc.

```systemverilog
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,               // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // AXI-Stream slave                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axis_tvalid,      // Slave TVALID
    input  wire [AXD-1:0] i_s_axis_tdata,       // Slave TDATA
    output wire           o_s_axis_tready,      // Slave TREADY
    //------------------------------------------//---------------------------------------
    // General output                           // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [AXA-1:0] o_addr,               // Output address
    inout  wire           t_sda                 // I2C SDA bidirectional (no trailing comma)
);
```

- Port direction: `input wire`, `output wire`, `output reg`, `inout wire`.
- **Inputs are always `input wire` — never `input logic` or `input reg`.**
- Prefer `logic` for new **output** ports; `wire`/`reg` is acceptable in existing files.
- Column-align: direction (12), type (10), width (14), name+comma (28), comment.
- No blank line between the closing `)` of `#()` and the opening `(` of the port list.
- Last port has **no trailing comma**.
- Ports grouped by interface (clocks/resets first, then logical groups).

### 3.3 Module end

```systemverilog
endmodule : module_name
`default_nettype wire
```

Always use the named-endmodule form.

---

## 4. Internal Structure Order

Inside every module, sections appear in this fixed order:

```systemverilog
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
```

Omit sections that are empty. Do not re-order or rename section banners.

### 4.1 Section banners

```systemverilog
    //-----------------------------------------------------------------------------------
    //  Section Title
    //-----------------------------------------------------------------------------------
```

87 dashes on each side line, 4-space indent. Title is sentence-case.

---

## 5. Combinational Logic

Use `always_comb` (not `always @*`). Combinational signals driven inside
`always_comb` blocks carry the `c_` prefix:

```systemverilog
    always_comb begin : NEXT_STATE_DECODE
        c_next_state = r_state;
        case (r_state)
            S_IDLE:    if (start) c_next_state = S_ACTIVE;
            S_ACTIVE:  if (done)  c_next_state = S_IDLE;
            default:              c_next_state = S_IDLE;
        endcase
    end : NEXT_STATE_DECODE
```

---

## 6. Sequential Logic

Use `always_ff`. Active-low **synchronous** reset is standard.
All flip-flop outputs carry the `r_` prefix:

```systemverilog
    always_ff @(posedge i_clk) begin : STATE_REG
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            r_addr  <= '0;
        end
        else begin
            r_state <= c_next_state;
            r_addr  <= c_next_addr;
        end
    end : STATE_REG
```

- **Sensitivity list is `@(posedge i_clk)` only** — the reset is *not* in the
  sensitivity list. `i_rst_n` is sampled synchronously on the clock edge.
- **No asynchronous resets.** Do not write `@(posedge i_clk, negedge i_rst_n)`
  (or any `negedge`/`posedge` reset in the sensitivity list) in new or modified RTL.
- Named `begin…end` blocks: `UPPER_CASE`.
- The reset branch (`if (!i_rst_n)`) is the first branch and gives explicit
  assignments for every register driven by that block.
- Default assignments at the top of the `else` branch where multiple conditions override.
- A valid clock is required for reset to take effect; ensure the clock is free-running
  before/while reset is asserted (true for all on-chip PLL/oscillator clocks here).

---

## 7. Module Instantiation

```systemverilog
    some_module
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .PARAM_A            ( VALUE_A           ), // Description of PARAM_A
        .PARAM_B            ( VALUE_B           )) // Description of PARAM_B (no comma)
    u_some_module                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port Group                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   Clock
        .i_rst_n             ( i_rst_n            ), // [I][1]   Reset active-low
        .i_data             ( w_my_data         ), // [I][D]   Input data bus
        .o_result           ( w_result          )); // [O][D]   Output data bus
```

- Instance name prefix: `u_` followed by the module name (or a descriptive suffix for multiple instances of the same module).
- Port map tags: `[I]`, `[O]`, `[IO]` followed by `[width]` (use a number or parameter letter).
- Opening `(` of port map on the same line as `u_instance_name` is acceptable; prefer the style above.
- Closing `));` on the last port (no comma on last port).

---

## 8. Parameters and Localparams

```systemverilog
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int A   = $clog2(N);     // Address width derived from depth N
    localparam int P   = A + 1;         // Pointer width (extra MSB for wrap detection)
```

- Use `localparam` (not `parameter`) for internal constants.
- `UPPER_CASE` names; align `=` for groups of related constants.

---

## 9. Type Definitions (Enums / Structs)

```systemverilog
    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {          // FSM state encoding
        S_IDLE    = 2'b00,
        S_ACTIVE  = 2'b01,
        S_DONE    = 2'b10
    } state_t;
```

- Enum type names end with `_t`.
- State names: `S_` prefix, `UPPER_CASE`.
- Prefer one-hot or binary encoding explicitly declared (do not rely on tool defaults).

---

## 10. Generate Blocks

```systemverilog
    genvar gi;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_instance_name
            some_module u_inst (.i_clk(i_clk), .i_d(i_d[gi]), .o_q(o_q[gi]));
        end : gen_instance_name
    endgenerate
```

- Named generate blocks required.
- `genvar` declared outside the generate block.

---

## 11. Reset Convention — Synchronous, Active-Low

| Signal | Port name | Polarity | Timing |
|--------|-----------|----------|--------|
| System clock | `i_clk` | rising-edge | — |
| Reset | `i_rst_n` | active-low | **synchronous** (sampled on `posedge i_clk`) |

- **All synthesisable flip-flops use the single canonical reset `i_rst_n`:
  active-low, synchronous.**
- Sensitivity list is `@(posedge i_clk)` only — the reset is sampled on the
  clock edge, never in the sensitivity list.
- The active-high `i_rst` and the active-low *asynchronous* `i_rst_n` forms used by
  older RTL are **deprecated**. Keep the `i_rst_n` port name (active-low); convert
  the *timing* to synchronous.
- If a block genuinely needs an asynchronous reset (e.g. a reset synchroniser that
  generates `i_rst_n` itself, or a power-on path), it is the documented exception:
  add a `// async reset: <reason>` comment and a localized lint waiver. Everything
  downstream of the synchroniser uses the synchronous `i_rst_n`.

---

## 12. Signal Declarations (Local Nets)

All internal (non-port) signals carry a mandatory prefix that encodes their
driving context:

| Prefix | Meaning | Driven by |
|--------|---------|----------|
| `r_` | **Registered** — flip-flop output | `always_ff` block |
| `c_` | **Combinational** — pure logic, no storage | `always_comb` block or `assign` (multi-signal groups) |
| `w_` | **Wire / connectivity** — structural net between modules or simple `assign` pass-throughs | `assign` or sub-module output port |

Port signals carry `i_`/`o_`/`t_` direction prefixes (see §3.2) and do **not**
also carry a storage-context prefix.

```systemverilog
    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    reg  [AXA-1:0] r_addr;              // Registered address
    reg  [1:0]     r_state;             // FSM current state

    // Combinational signals (always_comb or simple assign expression)
    reg  [AXA-1:0] c_next_addr;         // Next address (combinational)
    reg  [1:0]     c_next_state;        // Next FSM state

    // Wire / connectivity signals (inter-module or pass-through assigns)
    wire           w_fifo_empty;        // FIFO empty flag (read-clock domain)
    wire [AXD-1:0] w_fifo_rdata;        // FIFO read data
```

- One declaration per line.
- `wire` for `w_` signals; `reg` or `logic` for `r_` and `c_` signals.
- Active-low variants append `_n` after the descriptive name, e.g. `w_valid_n`.
- Legacy files using `_r`/`_c` suffixes are updated to prefixes as they are touched.

### 12.1 Canonical Abbreviations

These short forms are mandatory wherever the term applies — do not spell them
out, and do not invent alternate abbreviations for the same term:

| Term | Canonical form | Not |
|------|-----------------|-----|
| Write (enable/strobe) | `wr` | `write` |
| Read (enable/strobe) | `rd` | `read` |
| Address | `adr` | `addr`, `address` |
| Physical (address) | `phy` | `physical` |
| Reset | `rst_n` | `rst_n`, `resetn`, `reset_n` |

These combine with the usual port/signal prefixes, e.g. `i_wr`, `i_rd`,
`i_adr`, `o_phy_adr`, `i_rst_n`. A caller and the module it instantiates must
always agree on the exact spelling — when they don't, treat it as a bug: fix
whichever side is the outlier relative to the rest of that signal's callers,
not just the one connection you're looking at.

---

## 13. Continuous Assignments

Simple single-expression assigns: port outputs use the `o_` prefix (same as in
the port declaration). Internal connectivity wires use the `w_` prefix; internal
combinational expressions that appear across multiple statements use `c_`:

```systemverilog
    // Port output driven directly — o_ prefix
    assign o_s_axis_tready = ~w_fifo_full;

    // Internal connectivity between sub-modules — w_ prefix
    assign w_fifo_wena     = i_s_axis_tvalid & o_s_axis_tready;

    // Combinational expression used by downstream always_ff — c_ prefix
    assign c_burst_done    = (r_beat_cnt == r_burst_len);
```

- Prefer `assign` over single-statement `always_comb` for simple expressions.
- Column-align `=` within related groups.

---

## 14. What to Avoid

| Anti-pattern | Preferred alternative |
|---|---|
| `always @(*)` | `always_comb` |
| `always @(posedge i_clk)` (bare procedural block) | `always_ff @(posedge i_clk)` with a synchronous `if (!i_rst_n)` reset branch |
| `always_ff @(posedge i_clk, negedge i_rst_n)` (async reset) | `always_ff @(posedge i_clk)` + synchronous `if (!i_rst_n)` (§6, §11) |
| Asynchronous reset in sensitivity list (`negedge i_rst_n`) | Synchronous reset sampled on the clock edge |
| Active-high reset `i_rst` | Active-low synchronous `i_rst_n` |
| Reset spelled `rst_n`, `resetn`, `reset_n` | `rst_n` (§12.1) |
| `_write`, `_read`, `_address`, `_physical` in a signal name | `_wr`, `_rd`, `_adr`, `_phy` (§12.1) |
| `wire` driven by procedural block | `reg` or `logic` |
| `integer` loop variable outside function | `genvar` in generate; `int` inside always |
| VHDL preamble in `.sv` file | Delete and replace with proper SV |
| Magic numbers inline | Named `localparam` |
| Tabs | 4 spaces |
| Lines > 120 columns | Wrap with alignment |
| `module foo;` (missing port list) | `module foo ( … );` |
| Double-colon label: `end : : NAME` | `end : NAME` |
| Duplicate port declarations in interface | Single declaration in port list only |
| `parameter` inside module body | `localparam` |
| `initial` in synthesisable RTL | Remove; initialise in reset branch |
| Suffix `signal_r` (registered) | Prefix `r_signal` |
| Suffix `signal_c` (combinational) | Prefix `c_signal` |
| Plain `wire foo` for internal connectivity | Prefix `w_foo` |
| Unprefixed port `data_in` | `i_data_in` (input), `o_data_out` (output), `t_name` (inout) |
| Unprefixed `clk` or `rst_n` port | Use `i_clk`, `i_rst_n` — no exceptions |
| `input logic` port | `input wire` — inputs are always wires |

---

## 15. Deferred / Phased Improvements

| Item | Status | Notes |
|------|--------|-------|
| Migrate async resets to synchronous active-low | In progress | All `always_ff @(posedge i_clk, negedge i_rst_n)` → `@(posedge i_clk)` with synchronous `if (!i_rst_n)`. Most existing RTL still uses async reset; convert per-unit as files are touched. Reset-synchroniser blocks that *generate* `i_rst_n` are the documented exception (§11) |
| Rename `rst_n`/`resetn`/`reset_n` → `rst_n`, and spell out `write`/`read`/`address`/`physical` → `wr`/`rd`/`adr`/`phy` | Not started | Repo-wide today; `i_rst_n` and the long forms are still the majority spelling. Convert per-unit as files are touched (§12.1) — when fixing a caller/callee mismatch on one of these terms, prefer the spelling most of that signal's callers already use |
| Mass-reindent legacy files to 4-space | Deferred | High churn; tackle per-unit as files are touched |
| Migrate all `wire`/`reg` ports to `logic` | Deferred | Outputs only — inputs stay `wire` (§3.2). New files use `logic` for outputs; existing files unchanged until rework |
| Enforce 90-column limit on legacy files | Soft / gradual | Apply to new and heavily-modified files only |
