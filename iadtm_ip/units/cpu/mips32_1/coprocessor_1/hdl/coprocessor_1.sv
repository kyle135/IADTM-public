//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name:  MIPS32 Floating-Point Coprocessor (CP1)
// Module Name:  coprocessor_1
// Description:
//   Implements the MIPS32 CP1 architectural state and the IEEE 754 single-precision
//   arithmetic pipeline.  The module contains three functional sections:
//
//   1. FPR File — split low/high 32-bit lanes per architectural register.
//      Low lane:  written by MTC1 (cp1_we), read by MFC1.
//      High lane: written by MTHC1 (cp1_hi_we), read by MFHC1 (cp1_hi_read).
//      Arithmetic writes target the low lane (cp1_fp_fd ← fp_result).
//
//   2. Control Registers
//      ┌──────┬──────────────────────────────────────────────────────────┐
//      │ Addr │ Register                                                 │
//      ├──────┼──────────────────────────────────────────────────────────┤
//      │   0  │ FIR  — Implementation Register (read-only, 0x0000_2600) │
//      │  31  │ FCSR — FPU Control/Status Register (read-write)         │
//      └──────┴──────────────────────────────────────────────────────────┘
//      FCSR Cause and Flags bits are updated after every arithmetic
//      instruction; FCC bits are updated after every C.cond.S.
//
//   3. FP Arithmetic Unit — instantiates floating_point, which internally
//      instantiates floating_point_add_subtract, floating_point_multiply,
//      floating_point_divide, and floating_point_compare.  All four units
//      evaluate combinationally every cycle; the op selector (cp1_fp_op)
//      chooses which result is written back.
//
// ── MTC1/MFC1 and MTHC1/MFHC1 Datapath ──────────────────────────────────────
//
//   Decode/RD stage                    EX stage (this module)
//   ┌────────────────────────┐         ┌────────────────────────────────┐
//   │  Instr[25:21] = COP1   │         │  ┌──────────────────────────┐  │
//   │  rs = 5'b00000 (MFC1)  ├──en─────►  │                          │  │
//   │  rs = 5'b00100 (MTC1)  ├──we─────►  │  FPR Low  32×32          │  │
//   │  rs = 5'b00011 (MFHC1) ├─hi_rd──►  │  FPR High 32×32          │  │
//   │  rs = 5'b00111 (MTHC1) ├─hi_we──►  │                          │  │
//   │  fd = instr[15:11]     ├──addr───►  │  fpr[0..31]              │  │
//   │  GPR[rt]               ├──wdata──►  │                          │  │
//   └────────────────────────┘         │  └──────────────────────────┘  │
//                                      │         │ rdata                │
//                                      │         ▼                      │
//                                      │  ┌──────────────┐              │
//                                      │  │  fpr[addr]   ├──cp1_rdata──►│
//                                      │  └──────────────┘              │
//                                      └────────────────────────────────┘
//
// ── CO-format FP Arithmetic Datapath ────────────────────────────────────────
//
//   Decode/RD stage                    EX stage (this module)
//   ┌────────────────────────┐         ┌────────────────────────────────────┐
//   │  rs = 5'b10000 (fmt=S) │         │  fpr_a_dat = fpr[cp1_fp_fs]       │
//   │  func[5:0]:            │         │  fpr_b_dat = fpr[cp1_fp_ft]       │
//   │    000000 = ADD.S      ├─fp_en──►│                                   │
//   │    000001 = SUB.S      ├─fp_op──►│  ┌───────────────────────────┐    │
//   │    000010 = MUL.S      ├─fp_fs──►│  │  floating_point u_fp      │    │
//   │    000011 = DIV.S      ├─fp_ft──►│  │  (ADD/SUB/MUL/DIV/CMP)   │    │
//   │    11xxxx = C.cond.S   ├─fp_fd──►│  └────────────┬──────────────┘    │
//   │  instr[10:8] = cc      ├─fp_cc──►│               │ fp_result         │
//   └────────────────────────┘         │  fpr[fp_fd] ◄─┘  (arithmetic)    │
//                                      │  FCSR.Cause/Flags ← exceptions    │
//                                      │  FCSR.FCC[cc] ← fp_cond_true      │
//                                      └────────────────────────────────────┘
//
// ── CFC1 / CTC1 Datapath ────────────────────────────────────────────────────
//
//   Decode/RD stage                    EX stage (this module)
//   ┌────────────────────────┐         ┌──────────────────────────────────┐
//   │  rs = 5'b00010 (CFC1)  ├─ctrl_we►│ FCSR [31] (R/W)                 │
//   │  rs = 5'b00110 (CTC1)  ├─ctrl_a─►│ FIR  [0]  (R-only const)        │
//   │  fs = instr[15:11]     │         │         │                        │
//   │  GPR[rt]               ├─ctrl_w─►│         ▼                        │
//   └────────────────────────┘         │  ┌──────────────────────────┐    │
//                                      │  │  Ctrl-reg read mux       ├───►│ cp1_ctrl_rdata
//                                      │  └──────────────────────────┘    │
//                                      └──────────────────────────────────┘
//
// ── FCSR Bit Field Layout ────────────────────────────────────────────────────
//
//  31   25  24  23  22 18 17    12 11     7 6     2 1    0
//  ┌──────┬───┬───┬──────┬────────┬────────┬───────┬──────┐
//  │FCC7:1│FS │FCC│ Rsvd │  Cause │ Enable │ Flags │  RM  │
//  │  [7] │[1]│[0]│  [5] │   [6]  │   [5]  │  [5]  │  [2] │
//  └──────┴───┴───┴──────┴────────┴────────┴───────┴──────┘
//
//  Exception bit positions (per CP1_EXC_* from package):
//    Cause[17:12]:  {E=0, V=fp_invalid, Z=fp_div_by_zero, O=fp_overflow, U=fp_underflow, I=0}
//    Flags[6:2]:    sticky OR of the same (no E/I for now)
//    FCC[7:0]:      condition codes from C.cond.S; FCC[0]=fcsr[23], FCC[7:1]=fcsr[31:25]
//
// ── C.cond.S Condition Encoding (func[3:0]) ─────────────────────────────────
//
//   cond  Mnemonic  Result (cond[3] = signaling variant, same arithmetic result)
//   ────────────────────────────────────────────────────────────────────────────
//   0 / 8   F/SF    0
//   1 / 9   UN/NGLE unordered
//   2 / A   EQ/SEQ  eq & !unordered
//   3 / B   UEQ/NGL eq | unordered
//   4 / C   OLT/LT  lt & !unordered
//   5 / D   ULT/NGE lt | unordered
//   6 / E   OLE/LE  (lt|eq) & !unordered
//   7 / F   ULE/NGT lt | eq | unordered
//
// ── Completion Roadmap ───────────────────────────────────────────────────────
//   1. COP1 unusable trap: assert exception when cp1_usable=0 (CP0 Status.CU1).
//   2. [DONE] FP arithmetic pipeline: ADD.S/SUB.S/MUL.S/DIV.S/C.cond.S.
//   3. [DONE] CVT.W.S, CVT.S.W, ABS.S, NEG.S, MOV.S, SQRT.S (this commit).
//   4. [DONE] LWC1/SWC1: load/store FPR via data_memory.
//   5. [DONE] BC1T/BC1F: branch on cp1_fcc[cc] in RD-stage branch decoder.
//   6. Full IEEE 754 rounding: guard/round/sticky in floating_point sub-units
//      and round-to-nearest-even / etc. in fp_sqrt and CVT.W.S.
//   7. Exception propagation: cp1_fp_except → CP0.Cause.FPE → exception PC.
//   8. [DONE] MFHC1/MTHC1 upper-half move path (fpr_hi bank).
//---------------------------------------------------------------------------------------
import coprocessor_1_hdl_pkg::*;
`default_nettype wire
module coprocessor_1
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Description(s)
    //---------------------------------------//------------------------------------------
    parameter integer D = 32,                // Data path width in bits
    parameter integer O = 5                  // FPR address width (log2 of FPR_COUNT)
)  (//---------------------------------------//------------------------------------------
    // Global Signals                        // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire          i_clk,                // Core clock
    input  wire          i_rst_n,               // Async reset, active-low
    //---------------------------------------//------------------------------------------
    // FPR Interface (MFC1 / MTC1)           // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire          cp1_en,             // CP1 operation enable (COP1 instruction)
    input  wire          cp1_we,             // FPR low-half write enable (MTC1)
    input  wire          cp1_hi_we,          // FPR upper-half write enable (MTHC1)
    input  wire          cp1_hi_read,        // FPR upper-half read select (MFHC1)
    input  wire [O-1:0]  cp1_addr,           // FPR address (instr[15:11], 5 bits)
    input  wire [D-1:0]  cp1_wdata,          // FPR write data (GPR[rt] forwarded)
    output logic [D-1:0] cp1_rdata,          // FPR read data → write-back mux (MFC1)
    output logic         cp1_ready,          // CP1 result ready (low for FPU_LATENCY-1 cycles during FP arithmetic)
    output logic         cp1_hold,           // Hold EX: an FP arithmetic op is in EX and not in its last cycle
    output logic         cp1_usable,         // CP1 available (Status.CU1 — always 1 for now)
    //---------------------------------------//------------------------------------------
    // Control-Register Interface (CFC1/CTC1)// Description(s)
    //---------------------------------------//------------------------------------------
    input  wire          cp1_ctrl_we,        // Control-register write enable (CTC1)
    input  wire [O-1:0]  cp1_ctrl_addr,      // Control-register address (instr[15:11])
    input  wire [D-1:0]  cp1_ctrl_wdata,     // Control-register write data (GPR[rt])
    output logic [D-1:0] cp1_ctrl_rdata,     // Control-register read data → write-back (CFC1)
    //---------------------------------------//------------------------------------------
    // FP Arithmetic Interface               // Description(s)
    // CO-format: ADD.S / SUB.S / MUL.S     //
    //            DIV.S / C.cond.S           //
    //---------------------------------------//------------------------------------------
    input  wire          cp1_fp_en,          // FP arithmetic instruction enable
    input  wire          cp1_fp_first,       // First EX cycle of the instruction in EX
    input  wire [3:0]    cp1_fp_op,          // FP operation; see FP_* localparams
    input  wire [O-1:0]  cp1_fp_fs,          // Source FPR fs (instr[15:11])
    input  wire [O-1:0]  cp1_fp_ft,          // Source FPR ft (instr[20:16])
    input  wire [O-1:0]  cp1_fp_fd,          // Dest FPR fd (instr[10:6]); unused for C.cond.S
    input  wire [2:0]    cp1_fp_cc,          // Condition code index (C.cond.S instr[10:8])
    input  wire [3:0]    cp1_fp_cond,        // Condition type (C.cond.S func[3:0])
    output wire [7:0]    cp1_fcc,            // FCC[7:0] consumed by BC1T/BC1F branch decode
    output wire          cp1_fp_except       // Enabled FP exception raised → CP0.Cause.FPE (future)
);

    //-----------------------------------------------------------------------------------
    // Local Parameters — FP Operation Codes
    //
    //   Codes 0..4 line up with floating_point.sv's 3-bit op selector so the
    //   lower three bits drop straight in. Codes 5..A are new single-cycle
    //   (or fixed-latency) ops that bypass the floating_point arithmetic
    //   tree — handled directly in this module.
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] FP_ADD    = 4'h0;  // ADD.S    — floating_point unit
    localparam logic [3:0] FP_SUB    = 4'h1;  // SUB.S    — floating_point unit
    localparam logic [3:0] FP_MUL    = 4'h2;  // MUL.S    — floating_point unit
    localparam logic [3:0] FP_DIV    = 4'h3;  // DIV.S    — floating_point unit
    localparam logic [3:0] FP_CMP    = 4'h4;  // C.cond.S — floating_point unit
    localparam logic [3:0] FP_SQRT   = 4'h5;  // SQRT.S   — fp_sqrt sub-module
    localparam logic [3:0] FP_ABS    = 4'h6;  // ABS.S    — clear sign bit
    localparam logic [3:0] FP_NEG    = 4'h7;  // NEG.S    — flip sign bit
    localparam logic [3:0] FP_MOV    = 4'h8;  // MOV.S    — copy FPR[fs] → FPR[fd]
    localparam logic [3:0] FP_CVT_WS = 4'h9;  // CVT.W.S  — single  → signed int32
    localparam logic [3:0] FP_CVT_SW = 4'hA;  // CVT.S.W  — signed int32 → single

    //-----------------------------------------------------------------------------------
    // Internal Storage
    //-----------------------------------------------------------------------------------
    logic [D-1:0] fpr    [0:FPR_COUNT-1];    // 32 × 32-bit FPR low halves
    logic [D-1:0] fpr_hi [0:FPR_COUNT-1];    // 32 × 32-bit FPR upper halves (MFHC1/MTHC1)
    logic [D-1:0] fcsr;                       // FPU Control/Status Register (ctrl reg 31)


    //-----------------------------------------------------------------------------------
    // Dual Async FPR Reads — FP Arithmetic Operands
    //
    //   Two independent async reads for the fs and ft source registers.
    //   These feed directly into the floating_point unit combinationally,
    //   so the result is available within the same EX cycle.
    //-----------------------------------------------------------------------------------
    wire [D-1:0] fpr_a_dat = fpr[cp1_fp_fs];  // FPR[fs] — first  source operand
    wire [D-1:0] fpr_b_dat = fpr[cp1_fp_ft];  // FPR[ft] — second source operand

    //-----------------------------------------------------------------------------------
    // FP Operation Classification
    //
    //   * fp_is_cmp     — C.cond.S; updates FCSR.FCC, never writes FPR[fd]
    //   * fp_is_arith   — ADD/SUB/MUL/DIV/SQRT; multi-cycle, gated by FPU_LATENCY,
    //                     writes FPR[fd] and updates FCSR Cause/Flags
    //   * fp_is_unary   — MOV/NEG/ABS/CVT.W.S/CVT.S.W; single-cycle, writes
    //                     FPR[fd] directly with no FPU_LATENCY stall
    //-----------------------------------------------------------------------------------
    wire fp_is_cmp   = cp1_fp_en && (cp1_fp_op == FP_CMP);
    wire fp_is_arith = cp1_fp_en && (
        (cp1_fp_op == FP_ADD) || (cp1_fp_op == FP_SUB) ||
        (cp1_fp_op == FP_MUL) || (cp1_fp_op == FP_DIV) ||
        (cp1_fp_op == FP_SQRT));
    wire fp_is_unary = cp1_fp_en && (
        (cp1_fp_op == FP_MOV)    || (cp1_fp_op == FP_NEG) ||
        (cp1_fp_op == FP_ABS)    ||
        (cp1_fp_op == FP_CVT_WS) || (cp1_fp_op == FP_CVT_SW));

    //-----------------------------------------------------------------------------------
    // FPU Multi-Cycle Latency Control
    //
    //   The combinatorial FPU (add/sub/mul/div in parallel) has ~231 ns of logic
    //   depth (dominated by the non-restoring divider).  At 100 MHz (10 ns period),
    //   that is ~23 clock cycles.  A set_multicycle_path -setup 25 constraint in the
    //   SDC/XDC allows 250 ns for fp_result to settle with ~19 ns of margin.
    //   cp1_ready goes low for FPU_LATENCY-1 cycles after an FP op is issued,
    //   stalling the pipeline so fpr[] operands remain stable for all 25 cycles.
    //-----------------------------------------------------------------------------------
    localparam integer FPU_LATENCY = 25;       // must match SDC/XDC set_multicycle_path
    logic [4:0] fp_cyc;                        // countdown: 0 = idle/ready (5-bit for latency up to 33)
    // The core holds an arithmetic op in EX for all FPU_LATENCY cycles (cp1_hold), so its
    // operands stay stable for the multicycle path; it issues on its first EX cycle and
    // writes FPR[fd] and FCSR once, on its last (BUG-049). Before, the op left EX after one
    // cycle, wrote a result the timing constraint gives 25 cycles to settle, and EX then
    // captured the instruction held in RD on every stall cycle.
    wire        fp_issued = fp_is_arith && cp1_ready && cp1_fp_first; // first cycle of new FP op
    wire        fp_done   = fp_is_arith && cp1_ready && !cp1_fp_first; // last cycle: write result
    assign      cp1_hold  = fp_is_arith && !fp_done;

    //-----------------------------------------------------------------------------------
    // Module Instantiation — floating_point (IEEE 754 SP arithmetic unit)
    //
    //   All four sub-units (add_subtract, multiply, divide, compare) run in parallel
    //   every cycle.  The op field selects which arithmetic result is captured.
    //   Compare outputs (gt/eq/lt/unordered) are always valid regardless of op.
    //-----------------------------------------------------------------------------------
    // KEEP holds these nets through synthesis so a board's multicycle constraint
    // can name every path through the FP arithmetic by its outputs (the ML505 UCF
    // TPTHRU group); flattening otherwise renames the nets those paths use.
    (* KEEP = "TRUE" *) wire [D-1:0] fp_result;
    (* KEEP = "TRUE" *) wire         fp_overflow, fp_underflow, fp_invalid, fp_div_by_zero;
    wire         fp_gt, fp_eq, fp_lt, fp_unordered;

    floating_point
    #(  //------------------------------------//----------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//----------------------------------------
        .D              ( D                 )) // 32-bit IEEE 754 SP
    u_floating_point
    (   //------------------------------------//----------------------------------------
        // Inputs                             // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .op             ( cp1_fp_op[2:0]    ), // [I][3]   ADD/SUB/MUL/DIV/CMP slot
        .a              ( fpr_a_dat         ), // [I][D]   FPR[fs] — operand A
        .b              ( fpr_b_dat         ), // [I][D]   FPR[ft] — operand B
        //------------------------------------//----------------------------------------
        // Arithmetic Output                  // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .result         ( fp_result         ), // [O][D]   IEEE 754 SP arithmetic result
        //------------------------------------//----------------------------------------
        // Exception Flags                    // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .overflow       ( fp_overflow       ), // [O][1]   Overflow exception
        .underflow      ( fp_underflow      ), // [O][1]   Underflow exception
        .invalid        ( fp_invalid        ), // [O][1]   Invalid / NaN exception
        .div_by_zero    ( fp_div_by_zero    ), // [O][1]   Divide-by-zero exception
        //------------------------------------//----------------------------------------
        // Comparison Outputs (always valid)  // Direction, Size & Descriptions
        //------------------------------------//----------------------------------------
        .gt             ( fp_gt             ), // [O][1]   a > b
        .eq             ( fp_eq             ), // [O][1]   a == b
        .lt             ( fp_lt             ), // [O][1]   a < b
        .unordered      ( fp_unordered      )); // [O][1]   NaN operand present

    //-----------------------------------------------------------------------------------
    // SQRT.S — IEEE 754 single-precision square root (see fp_sqrt.sv).
    //
    //   Combinational; settles within the FPU_LATENCY window managed below.
    //   Raises `sqrt_invalid` on −x / sNaN / -Inf so FCSR.Cause.V can pick it
    //   up on the same write cycle as the FPU-unit ops.
    //-----------------------------------------------------------------------------------
    (* KEEP = "TRUE" *) wire [D-1:0] fp_sqrt_result;
    (* KEEP = "TRUE" *) wire         fp_sqrt_invalid;

    fp_sqrt
    #(  .D              ( D                  ))
    u_fp_sqrt
    (   .a              ( fpr_a_dat          ),
        .result         ( fp_sqrt_result     ),
        .invalid        ( fp_sqrt_invalid    ));

    //-----------------------------------------------------------------------------------
    // Single-cycle unary ops — MOV.S / NEG.S / ABS.S / CVT.W.S / CVT.S.W.
    //
    //   * MOV.S / NEG.S / ABS.S — pure bit manipulation of fpr_a_dat.
    //   * CVT.W.S — float → signed int32, round-toward-zero, saturating on
    //     overflow per MIPS32 PRA Volume II §6.5 (CVT.W).
    //   * CVT.S.W — signed int32 → IEEE 754 single, round-toward-zero. Uses
    //     a priority encoder over the magnitude to find the leading bit.
    //-----------------------------------------------------------------------------------
    wire [D-1:0] fp_mov_result = fpr_a_dat;
    wire [D-1:0] fp_neg_result = {~fpr_a_dat[31], fpr_a_dat[30:0]};
    wire [D-1:0] fp_abs_result = { 1'b0,          fpr_a_dat[30:0]};

    // CVT.W.S: float → signed 32-bit integer (round-to-zero with saturation).
    logic [D-1:0] fp_cvt_ws_result;
    logic         fp_cvt_ws_invalid;
    always_comb begin : cvt_ws_eval
        automatic logic        s    = fpr_a_dat[31];
        automatic logic [7:0]  e    = fpr_a_dat[30:23];
        automatic logic [22:0] f    = fpr_a_dat[22:0];
        automatic logic        nan  = (e == 8'hFF) && (f != 23'h0);
        automatic logic        inf  = (e == 8'hFF) && (f == 23'h0);
        automatic logic        zero = (e == 8'h00);                       // includes subnormals → 0
        automatic logic signed [9:0] e_unb = $signed({2'b00, e}) - 10'sd127;
        automatic logic [55:0] mant_full   = {1'b1, f, 32'h0}; // bit 55 = implicit 1, padded
        automatic logic [55:0] mant_shft;
        automatic logic [31:0] mag_u;
        fp_cvt_ws_invalid = 1'b0;
        if (nan || inf) begin
            fp_cvt_ws_result  = 32'h7FFF_FFFF;                            // MIPS "indeterminate" pattern
            fp_cvt_ws_invalid = 1'b1;
        end else if (zero) begin
            fp_cvt_ws_result  = 32'h0;
        end else if (e_unb < 0) begin
            fp_cvt_ws_result  = 32'h0;                                    // |x| < 1 → 0
        end else if (e_unb > 30) begin
            // Magnitude doesn't fit in 31 unsigned bits → saturate.
            fp_cvt_ws_result  = s ? 32'h8000_0000 : 32'h7FFF_FFFF;
            fp_cvt_ws_invalid = 1'b1;
        end else begin
            // Shift right so the implicit '1' lands at bit (23 + e_unb).
            mant_shft = mant_full >> (6'd55 - 6'(23 + e_unb[5:0]));
            mag_u     = mant_shft[31:0];
            fp_cvt_ws_result = s ? -$signed(mag_u) : $signed(mag_u);
        end
    end : cvt_ws_eval

    // CVT.S.W: signed 32-bit integer → IEEE 754 single (round-to-zero).
    logic [D-1:0] fp_cvt_sw_result;
    always_comb begin : cvt_sw_eval
        automatic logic [31:0] x_abs;
        automatic logic        sign;
        automatic logic [5:0]  msb_pos;       // 0..31
        automatic logic [22:0] frac;
        automatic logic [7:0]  exp_biased;
        automatic logic [54:0] shifted;
        sign  = fpr_a_dat[31];
        x_abs = sign ? (~fpr_a_dat + 32'd1) : fpr_a_dat;
        if (x_abs == 32'h0) begin
            fp_cvt_sw_result = 32'h0;
        end else begin
            // Locate the most-significant set bit of x_abs in [0, 31].
            msb_pos = 6'd0;
            for (int i = 31; i >= 0; i = i - 1)
                if ((x_abs[i] == 1'b1) && (msb_pos == 6'd0))
                    msb_pos = 6'(i);
            // Normalize: left-shift x_abs so bit 30 holds the implicit '1';
            // the next 23 bits supply the fraction. Round-to-zero truncates.
            shifted    = {x_abs, 23'h0} << (6'd31 - msb_pos);
            frac       = shifted[53:31];
            exp_biased = 8'(127 + msb_pos);
            fp_cvt_sw_result = {sign, exp_biased, frac};
        end
    end : cvt_sw_eval

    //-----------------------------------------------------------------------------------
    // Unified FPR-write result mux — selects which sub-unit's output is
    // committed back to FPR[fd] this cycle. Only one of {arith, unary} is
    // active per cycle (the decoder is mutually exclusive); C.cond.S never
    // writes FPR.
    //-----------------------------------------------------------------------------------
    logic [D-1:0] fp_writeback;
    always_comb begin : fpr_writeback_mux
        unique case (cp1_fp_op)
            FP_SQRT  : fp_writeback = fp_sqrt_result;
            FP_ABS   : fp_writeback = fp_abs_result;
            FP_NEG   : fp_writeback = fp_neg_result;
            FP_MOV   : fp_writeback = fp_mov_result;
            FP_CVT_WS: fp_writeback = fp_cvt_ws_result;
            FP_CVT_SW: fp_writeback = fp_cvt_sw_result;
            default  : fp_writeback = fp_result;          // ADD/SUB/MUL/DIV
        endcase
    end : fpr_writeback_mux

    //-----------------------------------------------------------------------------------
    // Combinational Logic — C.cond.S Condition Evaluation
    //
    //   Maps func[3:0] (cp1_fp_cond) to a single boolean result using the IEEE 754 / MIPS32
    //   comparison truth table.  cond[3]=1 selects the "signaling" variant of the
    //   same comparison (same arithmetic result; future: signal Invalid on QNaN input).
    //-----------------------------------------------------------------------------------
    logic fp_cond_true;

    always_comb begin : fp_cond_eval
        case (cp1_fp_cond)
            4'h0, 4'h8: fp_cond_true = 1'b0;                            // F  / SF
            4'h1, 4'h9: fp_cond_true = fp_unordered;                     // UN / NGLE
            4'h2, 4'hA: fp_cond_true = fp_eq  & ~fp_unordered;           // EQ / SEQ
            4'h3, 4'hB: fp_cond_true = fp_eq  |  fp_unordered;           // UEQ / NGL
            4'h4, 4'hC: fp_cond_true = fp_lt  & ~fp_unordered;           // OLT / LT
            4'h5, 4'hD: fp_cond_true = fp_lt  |  fp_unordered;           // ULT / NGE
            4'h6, 4'hE: fp_cond_true = (fp_lt | fp_eq) & ~fp_unordered;  // OLE / LE
            4'h7, 4'hF: fp_cond_true = fp_lt  | fp_eq | fp_unordered;    // ULE / NGT
            default:    fp_cond_true = 1'b0;
        endcase
    end : fp_cond_eval

    //-----------------------------------------------------------------------------------
    // Combinational Logic — FCC Bit-Select Mask for FCSR Update
    //
    //   FCSR FCC layout: FCC[0] = fcsr[23], FCC[7:1] = fcsr[31:25].
    //   Bit 24 (FS) and bits [22:18] (reserved) sit between FCC[0] and FCC[7:1].
    //
    //   mask has exactly one bit set corresponding to FCC[cp1_fp_cc].
    //-----------------------------------------------------------------------------------
    logic [D-1:0] fcsr_fcc_mask;

    always_comb begin : fcc_mask_gen
        fcsr_fcc_mask = '0;
        if (cp1_fp_cc == 3'd0)
            fcsr_fcc_mask[CP1_FCSR_FCC0_BIT]                           = 1'b1; // FCC[0] = bit 23
        else
            fcsr_fcc_mask[CP1_FCSR_FCC_HI_LSB + (cp1_fp_cc - 3'd1)]   = 1'b1; // FCC[1..7] = bits 25..31
    end : fcc_mask_gen

    //-----------------------------------------------------------------------------------
    // Continuous Assignments — Exception Cause Vector
    //
    //   Maps the four floating_point exception outputs to the MIPS32 FCSR exception
    //   bit positions: {E=0, V=invalid, Z=div_by_zero, O=overflow, U=underflow, I=0}.
    //   E (unimplemented) and I (inexact) are reserved until full rounding is added.
    //-----------------------------------------------------------------------------------
    //   The "V" (invalid) bit is the OR of the FPU-tree invalid, fp_sqrt's
    //   own invalid flag (SQRT.S), and CVT.W.S's saturation/NaN-input flag
    //   so the FCSR.Cause/Flags update is uniform across all sources.
    wire [5:0] fp_cause_vec = {
        1'b0,                                                                       // Cause[5] = E (unimplemented)
        fp_invalid | (cp1_fp_op == FP_SQRT   ? fp_sqrt_invalid   : 1'b0)
                   | (cp1_fp_op == FP_CVT_WS ? fp_cvt_ws_invalid : 1'b0),           // Cause[4] = V
        fp_div_by_zero,                                                              // Cause[3] = Z
        fp_overflow,                                                                 // Cause[2] = O
        fp_underflow,                                                                // Cause[1] = U
        1'b0                                                                         // Cause[0] = I (inexact)
    };

`ifdef XILINX_ISE
    //-----------------------------------------------------------------------------------
    // FPRs as LUT RAM (XST 14.7)
    //
    //   With the reset loop and two write ports in cp1_state, XST made fpr and fpr_hi
    //   2048 flip-flops with 32:1 read multiplexers. Here they have no reset and one
    //   write port each, so XST builds them as distributed RAM: zero after
    //   configuration (the initial block is the INIT value: a
    //   documented exception to CODING_STANDARDS.md's no-initial rule, since a RAM
    //   cannot be cleared in a reset branch), not after a later reset.
    //   fpr's two writers, MTC1/LWC1 and the FP result, are never in the same cycle
    //   (the result is written while its own instruction holds EX); the FP result
    //   takes priority, as it does in cp1_state.
    //-----------------------------------------------------------------------------------
    initial begin : FPR_INIT
        for (int fi = 0; fi < FPR_COUNT; fi++) begin
            fpr[fi]    = '0;
            fpr_hi[fi] = '0;
        end
    end : FPR_INIT
    wire         c_fpr_fp_wr = fp_done || fp_is_unary;
    wire         c_fpr_wr    = c_fpr_fp_wr || (cp1_en && cp1_we);
    wire [O-1:0] c_fpr_wa    = c_fpr_fp_wr ? cp1_fp_fd    : cp1_addr;
    wire [D-1:0] c_fpr_wd    = c_fpr_fp_wr ? fp_writeback : cp1_wdata;
    // No reset: RAMs (see above).
    always_ff @(posedge i_clk) begin : FPR_WRITE
        if (c_fpr_wr)
            fpr[c_fpr_wa] <= c_fpr_wd;
        if (cp1_en && cp1_hi_we)
            fpr_hi[cp1_addr] <= cp1_wdata;
    end : FPR_WRITE
`endif

    //-----------------------------------------------------------------------------------
    // Sequential Logic — Clocked State
    //
    //   Write priority (highest → lowest):
    //     CTC1 full FCSR write  >  FP arithmetic Cause/Flags update  >  C.cond.S FCC update
    //
    //   FPR write priority:
    //     MTC1 (cp1_we) and FP result (fp_is_arith) target independent registers in
    //     the common case (same-cycle writes to the same FPR are a software hazard).
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : cp1_state
        if (!i_rst_n) begin
`ifndef XILINX_ISE
            for (int i = 0; i < FPR_COUNT; i = i + 1)
                begin
                    fpr[i]    <= '0;
                    fpr_hi[i] <= '0;
                end
`endif
            fcsr       <= '0;
            cp1_ready  <= 1'b1;
            cp1_usable <= 1'b1;
            fp_cyc     <= '0;
        end else begin
            cp1_usable <= 1'b1;
            // FPU latency counter: count down FPU_LATENCY-1 cycles after FP op issued
            if (fp_issued) begin
                fp_cyc    <= 5'(FPU_LATENCY) - 5'd2; // count (FPU_LATENCY-2)..0
                cp1_ready <= 1'b0;
            end else if (fp_cyc != '0) begin
                fp_cyc    <= fp_cyc - 5'd1;
                cp1_ready <= (fp_cyc == 5'd1);
            end else begin
                cp1_ready <= 1'b1;
            end

`ifndef XILINX_ISE                   // (XILINX_ISE: the FPR RAM block above)
            // ── MTC1: GPR → FPR ────────────────────────────────────────────────
            if (cp1_en && cp1_we)
                fpr[cp1_addr] <= cp1_wdata;

            // ── MTHC1: GPR → FPR upper half (FR=1 style high word access) ──────
            if (cp1_en && cp1_hi_we)
                fpr_hi[cp1_addr] <= cp1_wdata;

            // ── FP result writeback: FPR[fd] ← arith / unary result ────────────
            if (fp_done || fp_is_unary)
                fpr[cp1_fp_fd] <= fp_writeback;
`endif

            // ── FCSR updates — priority chain ──────────────────────────────────
            if (cp1_ctrl_we && (cp1_ctrl_addr == CP1_CTRL_FCSR)) begin
                // CTC1: software full-write (highest priority)
                fcsr <= cp1_ctrl_wdata;
            end else if (fp_done || (cp1_fp_op == FP_CVT_WS && cp1_fp_en)) begin
                // FP arithmetic (incl. SQRT) and CVT.W.S: update Cause / Flags
                fcsr[CP1_FCSR_CAUSE_MSB:CP1_FCSR_CAUSE_LSB] <= fp_cause_vec;
                fcsr[CP1_FCSR_FLAGS_MSB:CP1_FCSR_FLAGS_LSB] <=
                    fcsr[CP1_FCSR_FLAGS_MSB:CP1_FCSR_FLAGS_LSB] | fp_cause_vec[4:0];
            end else if (fp_is_cmp) begin
                // C.cond.S: set or clear the addressed FCC bit
                if (fp_cond_true)
                    fcsr <= fcsr |  fcsr_fcc_mask;
                else
                    fcsr <= fcsr & ~fcsr_fcc_mask;
            end
        end
    end : cp1_state

    //-----------------------------------------------------------------------------------
    // Continuous Assignments — FCC Output
    //
    //   Reconstruct FCC[7:0] from fcsr: FCC[0]=fcsr[23], FCC[7:1]=fcsr[31:25].
    //-----------------------------------------------------------------------------------
    assign cp1_fcc = {fcsr[CP1_FCSR_FCC_HI_MSB:CP1_FCSR_FCC_HI_LSB],  // FCC[7:1]
                      fcsr[CP1_FCSR_FCC0_BIT]};                          // FCC[0]

    //-----------------------------------------------------------------------------------
    // Continuous Assignments — FP Exception Output
    //
    //   An enabled exception is one where the corresponding Enable bit in FCSR is set.
    //   This signal is available for future routing to CP0.Cause.FPE.
    //-----------------------------------------------------------------------------------
    assign cp1_fp_except = cp1_fp_en &&
        |(fp_cause_vec[CP1_EXC_V:CP1_EXC_U] & // V/Z/O/U subset of cause
          fcsr[CP1_FCSR_ENABLE_MSB:CP1_FCSR_ENABLE_LSB]);

    //-----------------------------------------------------------------------------------
    // Combinational Logic — FPR Read (MFC1)
    //
    // Single-cycle read assumption:
    //   cp1_addr is provided by EX-stage registered decode in the top-level
    //   pipeline, so this combinational read is consumed in the same cycle by
    //   the WB mux without additional staging.
    //-----------------------------------------------------------------------------------
    // A continuous assign, not always_comb: XST 14.7's automatic sensitivity-
    // list inference for `always @(*)` mishandles a memory-array read here
    // ("Unexpected fpr event in always block sensitivity list"), confirmed
    // while bringing up ml505_xc5vlx50t. An assign has no sensitivity list
    // to get wrong and is semantically identical for a pure combinational mux.
    assign cp1_rdata = cp1_hi_read ? fpr_hi[cp1_addr] : fpr[cp1_addr];

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Control-Register Read (CFC1)
    //
    // Single-cycle read assumption matches the MFC1 path above: cp1_ctrl_addr
    // is EX-stage stable when CFC1 selects cp1_ctrl_rdata in writeback.
    //-----------------------------------------------------------------------------------
    always_comb begin : ctrl_reg_read
        case (cp1_ctrl_addr)
            CP1_CTRL_FIR:  cp1_ctrl_rdata = CP1_FIR_VALUE;
            CP1_CTRL_FCSR: cp1_ctrl_rdata = fcsr;
            default:       cp1_ctrl_rdata = '0;
        endcase
    end : ctrl_reg_read

endmodule : coprocessor_1
`default_nettype wire
