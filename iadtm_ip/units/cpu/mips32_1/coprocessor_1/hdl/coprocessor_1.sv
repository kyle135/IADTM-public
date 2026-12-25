//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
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
//      │   0  │ FIR  — Implementation Register (read-only, 0x0051_0000) │
//      │  31  │ FCSR — FPU Control/Status Register (read-write)         │
//      └──────┴──────────────────────────────────────────────────────────┘
//      FCSR Cause and Flags bits are updated after every arithmetic
//      instruction; FCC bits are updated after every C.cond.S. An enabled
//      exception (Cause & Enable, or E) raises cp1_fp_except (CP0 FPE) on the
//      instruction's last EX cycle; it then sets Cause only, leaving Flags and
//      FPR[fd] unchanged. An FP operation the unit does not implement (FP_UNIMP)
//      sets Cause = E only and always traps.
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
//    Cause[17:12]:  {E=unimplemented op, V=invalid, Z=div_by_zero, O=overflow, U=underflow, I=inexact}
//    Flags[6:2]:    sticky OR of V/Z/O/U/I, for exceptions that do not trap (E has no flag)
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
//   3. [DONE] CVT.W.S, CVT.S.W, ABS.S, NEG.S, MOV.S, SQRT.S (this commit). ABS.S and
//      NEG.S of a signalling NaN give the default NaN and V (BUG-084).
//   4. [DONE] LWC1/SWC1: load/store FPR via data_memory.
//   5. [DONE] BC1T/BC1F: branch on cp1_fcc[cc] in RD-stage branch decoder.
//   6. [DONE] IEEE 754 rounding (BUG-066): guard/round/sticky in FCSR.RM in the
//      floating_point sub-units (ADD/SUB/MUL/DIV), fp_sqrt and fp_convert, with the
//      Inexact flag; FP functs the unit does not implement raise E.
//   7. [DONE] Exception propagation: cp1_fp_except → CP0.Cause.FPE → exception PC
//      (on the last EX cycle, with Cause set and FPR[fd] and Flags unchanged).
//   8. [DONE] MFHC1/MTHC1 upper-half move path (fpr_hi bank).
//   9. [DONE] ROUND/TRUNC/CEIL/FLOOR.W.S, MOVF/MOVT/MOVZ/MOVN.S and Status.FR
//      (cpu/fpu_integration, 2026-12-05). With FR = 1 MTHC1/MFHC1 use the high lane
//      of FPR[fs]; with FR = 0 they use FPR[fs | 1], the odd register of the pair.
//  10. [DONE] R3000A = 1: the R3010 FPA of the PlayStation-class R3000A (FEAT-051).
//      FCR0 reads 0x0000_0300 and FCSR keeps only C, Cause, Enables, Flags and RM
//      (mask 0x0083_FFFF). What IEEE leaves to a default result the R3010 hands to
//      software as E (Unimplemented): a denormal operand, a tiny result (exact or
//      not; U is never set), and an invalid operation (sNaN operand, inf - inf,
//      0 x inf, 0/0, inf/inf, a NaN, inf or out-of-range CVT.W.S, or an ordered
//      compare of a NaN) while Enable.V is clear. ABS.S and NEG.S write Cause (0,
//      V or E) like the arithmetic; MOV.S changes nothing. cp1_fpa_int is the FPA
//      interrupt line, Cause.E or an enabled Cause bit: the core delivers it on
//      Int(3) = Cause.IP5, the R3081's default, and an op that raises it traps at
//      that op when Status.IEc and IM5 are set. Double precision: ADD, SUB, MUL, DIV,
//      ABS, MOV, NEG, C.cond and CVT.W in D format, CVT.S.D, CVT.D.S and CVT.D.W, on
//      even/odd pairs (FPR[n] low word, FPR[n | 1] high), by a floating_point at
//      D = 64 and fp_convert_d, built only when R3000A = 1, under the same E rules.
//  11. [DONE] R2010 = 1 (with R3000A = 1): the R2010 of the SGI 4D/70. FCR0 reads
//      0x0000_0200, and the last-result latch makes some CVT.S.D and CVT.D.S E. A quiet
//      NaN operand is E too, unless the op is invalid and Enable.V traps it, and MOV
//      clears Cause.
//---------------------------------------------------------------------------------------
import coprocessor_1_hdl_pkg::*;
`default_nettype wire
// Quartus 18.0 ignores KEEP = "TRUE"
`ifdef ALTERA_RESERVED_QIS
`define FP_KEEP (* keep = 1 *)
`else
`define FP_KEEP (* KEEP = "TRUE" *)
`endif
module coprocessor_1
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Description(s)
    //---------------------------------------//------------------------------------------
    parameter integer D = 32,                // Data path width in bits
    parameter integer O = 5,                 // FPR address width (log2 of FPR_COUNT)
    parameter bit     R3000A = 1'b0,         // 1: R3010 FPA behaviour (roadmap item 10)
    parameter bit     R2010  = 1'b0,         // 1: with R3000A = 1, the R2010 instead (item 11)
    parameter bit     CMP_STAGE = 1'b0,      // 1: C.cond, ABS and NEG take two clocks in EX
                                             // (either mode), for a faster clock
    parameter bit     READ_STAGE = 1'b0      // 1: MFC1, MFHC1 and SWC1 read their FPR as they
                                             // leave RD, for a faster clock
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
    input  wire          cp1_rd_move,        // READ_STAGE: the instruction in RD goes to EX...
    input  wire [O-1:0]  cp1_rd_addr,        // ...this FPR address goes with it...
    input  wire          cp1_rd_hi_read,     // ...and this MFHC1 select
    input  wire          cp1_ex_read,        // READ_STAGE: EX holds an MFC1, MFHC1 or SWC1
    input  wire          cp1_ex_wr_status,   // READ_STAGE: EX holds a write of CP0 Status, so FR may change
    output wire          cp1_rd_wait,        // READ_STAGE: cp1_rdata is read again in this clock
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
    input  wire          cp1_fp_fmt_d,       // R3000A: the operands are doubles (fmt D)
    input  wire          cp1_fp_res_d,       // R3000A: the result is a double
    output wire [7:0]    cp1_fcc,            // FCC[7:0] consumed by BC1T/BC1F branch decode
    output wire          cp1_fp_except,      // Enabled FP exception or E → CP0.Cause.FPE
    output wire          cp1_fpa_int,        // R3000A: FPA interrupt line (Cause.E or an
                                             // enabled Cause bit); 0 otherwise
    //---------------------------------------//------------------------------------------
    // Mode                                  // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire          cp1_fr              // Status.FR: 1 = 64-bit FPRs (MTHC1/MFHC1 use
                                             // the high lane), 0 = pairs (they use fs | 1)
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
    localparam logic [3:0] FP_CVT_WS = 4'h9;  // CVT.W.S  — fp_convert sub-module
    localparam logic [3:0] FP_CVT_SW = 4'hA;  // CVT.S.W  — fp_convert sub-module
    localparam logic [3:0] FP_UNIMP  = 4'hB;  // any other S/W-format funct: Cause.E, FPE
    localparam logic [3:0] FP_RND_WS = 4'hC;  // ROUND/TRUNC/CEIL/FLOOR.W.S: CVT.W.S in RM = funct[1:0]
    localparam logic [3:0] FP_MOVC   = 4'hD;  // MOVF/MOVT.S (funct[1:0] = 1), MOVZ.S (2), MOVN.S (3)
    localparam logic [3:0] FP_CVT_FF = 4'hE;  // R3000A: CVT.S.D (cp1_fp_fmt_d) / CVT.D.S (cp1_fp_res_d)

    //   R3000A = 1 (R3010 FPA): FCR0 (Imp = 3, Rev = 0) and the FCSR bits it implements
    //   (C 23, Cause 17:12, Enables 11:7, Flags 6:2, RM 1:0).
    localparam logic [31:0] R3010_FCR0      = 32'h0000_0300;
    localparam logic [31:0] R2010_FCR0      = 32'h0000_0200;
    localparam logic [31:0] R3010_FCSR_MASK = 32'h0083_FFFF;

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

    //   Operand classes. NaNs are legacy MIPS (FIR.Has2008 = 0): fraction bit 22 set
    //   marks a signalling NaN. A denormal operand is Unimplemented (E) on the R3010.
    wire fp_snan_a  = (fpr_a_dat[30:23] == 8'hFF) && fpr_a_dat[22];
    wire fp_snan_b  = (fpr_b_dat[30:23] == 8'hFF) && fpr_b_dat[22];
    wire fp_dnorm_a = (fpr_a_dat[30:23] == 8'h00) && (fpr_a_dat[22:0] != '0);
    wire fp_dnorm_b = (fpr_b_dat[30:23] == 8'h00) && (fpr_b_dat[22:0] != '0);
    wire fp_nan_a   = (fpr_a_dat[30:23] == 8'hFF) && (fpr_a_dat[22:0] != '0);
    wire fp_nan_b   = (fpr_b_dat[30:23] == 8'hFF) && (fpr_b_dat[22:0] != '0);

    //   R3000A double precision (the R3010's D format): a double is the pair fs, fs | 1
    //   (fs is even: the core makes an odd one Unimplemented), low word in the even
    //   register. fp_dbl_in: the operands are doubles; fp_dbl_out: the result is one.
    //   The *_x classes are those of the operands in their format.
    wire          fp_dbl_in  = R3000A && cp1_fp_fmt_d;
    wire          fp_dbl_out = R3000A && cp1_fp_res_d;
    wire [O-1:0]  fp_fs_hi   = {cp1_fp_fs[O-1:1], 1'b1};
    wire [O-1:0]  fp_ft_hi   = {cp1_fp_ft[O-1:1], 1'b1};
    wire [O-1:0]  fp_fd_hi   = {cp1_fp_fd[O-1:1], 1'b1};
    wire [63:0]   fpr_a64    = {fpr[fp_fs_hi], fpr_a_dat};
    wire [63:0]   fpr_b64    = {fpr[fp_ft_hi], fpr_b_dat};
    wire fp_snan_a64  = (fpr_a64[62:52] == 11'h7FF) && fpr_a64[51];
    wire fp_snan_b64  = (fpr_b64[62:52] == 11'h7FF) && fpr_b64[51];
    wire fp_dnorm_a64 = (fpr_a64[62:52] == 11'h000) && (fpr_a64[51:0] != '0);
    wire fp_dnorm_b64 = (fpr_b64[62:52] == 11'h000) && (fpr_b64[51:0] != '0);
    wire fp_nan_a64   = (fpr_a64[62:52] == 11'h7FF) && (fpr_a64[51:0] != '0);
    wire fp_nan_b64   = (fpr_b64[62:52] == 11'h7FF) && (fpr_b64[51:0] != '0);
    //   CMP_STAGE = 1: these, the compare results and the R2010 latch's match are registered
    //   (r_*), so the way from the FPRs to a trap, which goes on through the core's exception
    //   logic, is cut in two. C.cond, ABS and NEG, which use them in their only clock, are
    //   held in EX for a second one (fp_cls_wait is their first, in which they do nothing).
    //   An arithmetic op uses them in its last clock and takes no longer.
    wire [5:0] w_cls = fp_dbl_in ? {fp_snan_a64, fp_snan_b64, fp_dnorm_a64, fp_dnorm_b64, fp_nan_a64, fp_nan_b64}
                                 : {fp_snan_a,   fp_snan_b,   fp_dnorm_a,   fp_dnorm_b,   fp_nan_a,   fp_nan_b};
    logic [5:0] r_cls;
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_cls <= '0;
        else          r_cls <= w_cls;
    wire fp_snan_a_x, fp_snan_b_x, fp_dnorm_a_x, fp_dnorm_b_x, fp_nan_a_x, fp_nan_b_x;
    assign {fp_snan_a_x, fp_snan_b_x, fp_dnorm_a_x, fp_dnorm_b_x, fp_nan_a_x, fp_nan_b_x} = CMP_STAGE ? r_cls : w_cls;
    wire fp_cls_op    = cp1_fp_en && ((cp1_fp_op == FP_CMP) || (cp1_fp_op == FP_ABS) || (cp1_fp_op == FP_NEG));
    wire fp_cls_wait  = CMP_STAGE && fp_cls_op && cp1_fp_first;

    //   Status.FR (cpu/fpu_integration): with FR = 1 the 32 FPRs are 64 bits wide and
    //   MTHC1/MFHC1 move the high lane of FPR[fs] (fpr_hi). With FR = 0 a 64-bit value
    //   lives in an even/odd pair, so they move FPR[fs | 1] in the low bank (an odd fs is
    //   UNPREDICTABLE in MIPS32; here it names itself) and fpr_hi is unused.
    wire         hi_to_pair = !cp1_fr;
    wire [O-1:0] cp1_pair_addr = {cp1_addr[O-1:1], 1'b1};
    wire         cp1_lo_we     = cp1_en && (cp1_we || (cp1_hi_we && hi_to_pair));
    wire [O-1:0] cp1_lo_wa     = cp1_hi_we ? cp1_pair_addr : cp1_addr;
    wire         cp1_hi_lane_we = cp1_en && cp1_hi_we && !hi_to_pair;

    //-----------------------------------------------------------------------------------
    // FP Operation Classification
    //
    //   * fp_is_cmp     — C.cond.S; updates FCSR.FCC, never writes FPR[fd]
    //   * fp_is_arith   — ADD/SUB/MUL/DIV/SQRT/CVT.W.S/CVT.S.W; multi-cycle, gated
    //                     by FPU_LATENCY, writes FPR[fd] and updates FCSR Cause/Flags.
    //                     The conversions were single-cycle until BUG-060: their
    //                     path (~58.6 ns on an EP4CGX75 -7) limited the CPU clock.
    //   * fp_is_unary   — MOV/NEG/ABS; single-cycle, writes FPR[fd] directly with
    //                     no FPU_LATENCY stall
    //   * fp_is_unimp   — an S/W-format funct the unit does not implement; single
    //                     cycle, sets FCSR.Cause = E and traps, writes nothing else
    //-----------------------------------------------------------------------------------
    wire fp_is_cmp   = cp1_fp_en && (cp1_fp_op == FP_CMP) && !fp_cls_wait;
    wire fp_is_arith = cp1_fp_en && (
        (cp1_fp_op == FP_ADD) || (cp1_fp_op == FP_SUB) ||
        (cp1_fp_op == FP_MUL) || (cp1_fp_op == FP_DIV) ||
        (cp1_fp_op == FP_SQRT) ||
        (cp1_fp_op == FP_CVT_WS) || (cp1_fp_op == FP_CVT_SW) || (cp1_fp_op == FP_RND_WS) ||
        (R3000A && (cp1_fp_op == FP_CVT_FF)));
    wire fp_is_unary = cp1_fp_en && !fp_cls_wait && (
        (cp1_fp_op == FP_MOV)    || (cp1_fp_op == FP_NEG) ||
        (cp1_fp_op == FP_ABS)    || (cp1_fp_op == FP_MOVC));

    //   FP_MOVC moves FPR[fs] to FPR[fd] only when its condition holds (cp1_fp_cond =
    //   funct[3:0]): MOVF/MOVT.S compare FCC[ft[4:2]] with tf = ft[0]; MOVZ.S/MOVN.S test
    //   GPR[rt], which the core forwards on cp1_wdata as for MTC1. Otherwise nothing is
    //   written; no conditional move changes FCSR.
    logic fp_movc_true;
    always_comb begin : fp_movc_eval
        unique case (cp1_fp_cond[1:0])
            2'd1:    fp_movc_true = (cp1_fcc[cp1_fp_ft[4:2]] == cp1_fp_ft[0]); // MOVF/MOVT.S
            2'd2:    fp_movc_true = (cp1_wdata == '0);                          // MOVZ.S
            2'd3:    fp_movc_true = (cp1_wdata != '0);                          // MOVN.S
            default: fp_movc_true = 1'b0;
        endcase
    end : fp_movc_eval

    //   R3010 (R3000A = 1): ops that read fs as a single or double (ADD..C.cond, ABS,
    //   NEG, CVT.W, CVT.S.D/CVT.D.S) and ft (ADD..C.cond) raise E for a denormal there.
    //   ABS and NEG also raise E for a signalling NaN with Enable.V clear, or trap V
    //   with it set; either way FPR[fd] keeps its value.
    wire fcsr_en_v     = fcsr[CP1_FCSR_ENABLE_LSB + CP1_EXC_V];
    wire fp_reads_a    = (cp1_fp_op <= FP_CMP) || (cp1_fp_op == FP_ABS) ||
                         (cp1_fp_op == FP_NEG) || (cp1_fp_op == FP_CVT_WS) ||
                         (cp1_fp_op == FP_CVT_FF);
    wire fp_reads_b    = (cp1_fp_op <= FP_CMP);
    wire r3k_dnorm     = R3000A && ((fp_reads_a && fp_dnorm_a_x) || (fp_reads_b && fp_dnorm_b_x));
    //   R2010: a quiet NaN operand is E as well, where the op is not a trapped Invalid
    wire r2k_qnan      = R3000A && R2010 && ((fp_reads_a && fp_nan_a_x && !fp_snan_a_x) ||
                                             (fp_reads_b && fp_nan_b_x && !fp_snan_b_x));
    wire r3k_sign_op   = R3000A && cp1_fp_en && !fp_cls_wait && ((cp1_fp_op == FP_ABS) || (cp1_fp_op == FP_NEG));
    wire r3k_sign_e    = r3k_sign_op && (r3k_dnorm || r2k_qnan || (fp_snan_a_x && !fcsr_en_v));
    wire r3k_sign_v    = r3k_sign_op && !r3k_dnorm && fp_snan_a_x && fcsr_en_v;
    wire r3k_sign_trap = r3k_sign_e || r3k_sign_v;
    wire r2k_mov       = R3000A && R2010 && cp1_fp_en && (cp1_fp_op == FP_MOV);     // clears Cause
    //   MIPS32 (R3000A = 0): ABS.S and NEG.S are arithmetic in legacy NaN mode. A
    //   signalling NaN in fs is Invalid: Cause.V, and the default NaN 0x7FBF_FFFF and
    //   Flags.V with Enable.V clear, or a trap with it set (FPR[fd] and Flags kept).
    //   Anything else, quiet NaNs included, changes only the sign, with Cause cleared.
    wire m32_sign_op   = !R3000A && cp1_fp_en && !fp_cls_wait && ((cp1_fp_op == FP_ABS) || (cp1_fp_op == FP_NEG));
    wire m32_sign_v    = m32_sign_op && fp_snan_a_x;
    wire m32_sign_trap = m32_sign_v && fcsr_en_v;
    wire fp_unary_wr = fp_is_unary && ((cp1_fp_op != FP_MOVC) || fp_movc_true) &&
                       !r3k_sign_trap && !m32_sign_trap;
    wire fp_is_unimp = cp1_fp_en && (cp1_fp_op == FP_UNIMP);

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
    assign      cp1_hold  = (fp_is_arith && !fp_done) || fp_cls_wait;

    //-----------------------------------------------------------------------------------
    // Module Instantiation — floating_point (IEEE 754 SP arithmetic unit)
    //
    //   All four sub-units (add_subtract, multiply, divide, compare) run in parallel
    //   every cycle.  The op field selects which arithmetic result is captured.
    //   Compare outputs (gt/eq/lt/unordered) are always valid regardless of op.
    //-----------------------------------------------------------------------------------
    // KEEP holds these nets through synthesis so a board's multicycle constraint
    // can name every path through the FP arithmetic by its outputs (the ML505 UCF
    // TPTHRU group); flattening otherwise renames the nets those paths use. The compare
    // outputs are not kept: they take one clock, and synthesis shares logic between the
    // compare and arithmetic units, so only these outputs tell the two apart.
    `FP_KEEP wire [D-1:0] fp_result;
    `FP_KEEP wire         fp_overflow, fp_underflow, fp_invalid, fp_div_by_zero, fp_inexact;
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
        .rm             ( fcsr[CP1_FCSR_RM_MSB:CP1_FCSR_RM_LSB] ), // [I][2] FCSR.RM (BUG-066)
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
        .inexact        ( fp_inexact        ), // [O][1]   Inexact exception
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
    //   Rounded in FCSR.RM (BUG-066). Raises `invalid` on −x / sNaN / -Inf and
    //   `inexact` on a root that is not exact, for FCSR.Cause.V and .I.
    //-----------------------------------------------------------------------------------
    `FP_KEEP wire [D-1:0] fp_sqrt_result;
    `FP_KEEP wire         fp_sqrt_invalid;
    `FP_KEEP wire         fp_sqrt_inexact;

    fp_sqrt
    #(  .D              ( D                  ))
    u_fp_sqrt
    (   .a              ( fpr_a_dat          ),
        .rm             ( fcsr[CP1_FCSR_RM_MSB:CP1_FCSR_RM_LSB] ),
        .result         ( fp_sqrt_result     ),
        .invalid        ( fp_sqrt_invalid    ),
        .inexact        ( fp_sqrt_inexact    ));

    //-----------------------------------------------------------------------------------
    // Single-cycle unary ops — MOV.S / NEG.S / ABS.S: bit manipulation of fpr_a_dat
    // (a signalling NaN in ABS.S/NEG.S gives the default NaN instead: m32_sign_v).
    // (CVT.W.S / CVT.S.W are multi-cycle; see u_fp_convert above.)
    //-----------------------------------------------------------------------------------
    wire [D-1:0] fp_mov_result = fpr_a_dat;
    wire [D-1:0] fp_neg_result = {~fpr_a_dat[31], fpr_a_dat[30:0]};
    wire [D-1:0] fp_abs_result = { 1'b0,          fpr_a_dat[30:0]};

    //-----------------------------------------------------------------------------------
    // CVT.W.S / CVT.S.W — fp_convert (see fp_convert.sv). Combinational; issued as
    // arithmetic ops, so they settle within the FPU_LATENCY window (BUG-060).
    // Both round in FCSR.RM (BUG-066). ROUND/TRUNC/CEIL/FLOOR.W.S (FP_RND_WS) use the
    // CVT.W.S path with the mode in funct[1:0] instead: 0x0C ROUND = nearest, 0x0D
    // TRUNC = zero, 0x0E CEIL = +inf, 0x0F FLOOR = -inf. ex_fp_cond holds it stable
    // for the whole multicycle window.
    //-----------------------------------------------------------------------------------
    // READ_STAGE = 1: the mode comes from a register, so that the way from ex_fp_cond to an FPR
    // in one clock is only MOVcond's; the conversion has the rest of its window either way.
    logic [1:0] r_rnd_rm;
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_rnd_rm <= '0;
        else          r_rnd_rm <= cp1_fp_cond[1:0];
    wire [1:0] fp_cvt_rm = (cp1_fp_op != FP_RND_WS) ? fcsr[CP1_FCSR_RM_MSB:CP1_FCSR_RM_LSB]
                         : READ_STAGE ? r_rnd_rm : cp1_fp_cond[1:0];
    `FP_KEEP wire [D-1:0] fp_cvt_ws_result;
    `FP_KEEP wire         fp_cvt_ws_invalid;
    `FP_KEEP wire         fp_cvt_ws_inexact;
    `FP_KEEP wire [D-1:0] fp_cvt_sw_result;
    `FP_KEEP wire         fp_cvt_sw_inexact;

    fp_convert
    #(  .D              ( D                  ))
    u_fp_convert
    (   .a              ( fpr_a_dat          ),
        .rm             ( fp_cvt_rm          ),
        .ws_result      ( fp_cvt_ws_result   ),
        .ws_invalid     ( fp_cvt_ws_invalid  ),
        .ws_inexact     ( fp_cvt_ws_inexact  ),
        .sw_result      ( fp_cvt_sw_result   ),
        .sw_inexact     ( fp_cvt_sw_inexact  ));

    //-----------------------------------------------------------------------------------
    // R3000A double precision: a binary64 floating_point (the same units at D = 64) and
    // fp_convert_d (CVT.S.D, CVT.D.S, CVT.D.W, CVT.W.D). Issued as arithmetic ops, held
    // in EX for FPU_LATENCY cycles like the single-precision ones. Not built otherwise.
    //-----------------------------------------------------------------------------------
    `FP_KEEP wire [63:0] fp_result_d;
    `FP_KEEP wire        fp_overflow_d, fp_underflow_d, fp_invalid_d, fp_div_by_zero_d, fp_inexact_d;
    wire        fp_gt_d, fp_eq_d, fp_lt_d, fp_unordered_d;
    `FP_KEEP wire [63:0] fp_cvt_ds_result, fp_cvt_dw_result;
    `FP_KEEP wire        fp_cvt_ds_invalid;
    `FP_KEEP wire [31:0] fp_cvt_sd_result, fp_cvt_wd_result;
    `FP_KEEP wire        fp_cvt_sd_invalid, fp_cvt_sd_overflow, fp_cvt_sd_underflow, fp_cvt_sd_inexact;
    `FP_KEEP wire        fp_cvt_wd_invalid, fp_cvt_wd_inexact;
    generate
        if (R3000A) begin : g_double
            floating_point
            #(  .D              ( 64                 ))
            u_floating_point_d
            (   .op             ( cp1_fp_op[2:0]     ),
                .rm             ( fcsr[CP1_FCSR_RM_MSB:CP1_FCSR_RM_LSB] ),
                .a              ( fpr_a64            ),
                .b              ( fpr_b64            ),
                .result         ( fp_result_d        ),
                .overflow       ( fp_overflow_d      ),
                .underflow      ( fp_underflow_d     ),
                .invalid        ( fp_invalid_d       ),
                .div_by_zero    ( fp_div_by_zero_d   ),
                .inexact        ( fp_inexact_d       ),
                .gt             ( fp_gt_d            ),
                .eq             ( fp_eq_d            ),
                .lt             ( fp_lt_d            ),
                .unordered      ( fp_unordered_d     ));

            fp_convert_d
            u_fp_convert_d
            (   .ad             ( fpr_a64            ),
                .as             ( fpr_a_dat          ),
                .rm             ( fcsr[CP1_FCSR_RM_MSB:CP1_FCSR_RM_LSB] ),
                .ds_result      ( fp_cvt_ds_result   ),
                .ds_invalid     ( fp_cvt_ds_invalid  ),
                .dw_result      ( fp_cvt_dw_result   ),
                .sd_result      ( fp_cvt_sd_result   ),
                .sd_invalid     ( fp_cvt_sd_invalid  ),
                .sd_overflow    ( fp_cvt_sd_overflow ),
                .sd_underflow   ( fp_cvt_sd_underflow),
                .sd_inexact     ( fp_cvt_sd_inexact  ),
                .wd_result      ( fp_cvt_wd_result   ),
                .wd_invalid     ( fp_cvt_wd_invalid  ),
                .wd_inexact     ( fp_cvt_wd_inexact  ));
        end else begin : g_no_double
            assign fp_result_d         = '0;
            assign {fp_overflow_d, fp_underflow_d, fp_invalid_d, fp_div_by_zero_d,
                    fp_inexact_d}      = '0;
            assign {fp_gt_d, fp_eq_d, fp_lt_d, fp_unordered_d} = '0;
            assign fp_cvt_ds_result    = '0;
            assign fp_cvt_dw_result    = '0;
            assign fp_cvt_ds_invalid   = 1'b0;
            assign fp_cvt_sd_result    = '0;
            assign fp_cvt_wd_result    = '0;
            assign {fp_cvt_sd_invalid, fp_cvt_sd_overflow, fp_cvt_sd_underflow,
                    fp_cvt_sd_inexact} = '0;
            assign {fp_cvt_wd_invalid, fp_cvt_wd_inexact} = '0;
        end
    endgenerate

    //   The arithmetic tree's outputs in the operands' format
    wire [63:0] fpt_result    = fp_dbl_in ? fp_result_d      : {32'h0, fp_result};
    wire        fpt_overflow  = fp_dbl_in ? fp_overflow_d    : fp_overflow;
    wire        fpt_underflow = fp_dbl_in ? fp_underflow_d   : fp_underflow;
    wire        fpt_invalid   = fp_dbl_in ? fp_invalid_d     : fp_invalid;
    wire        fpt_div_zero  = fp_dbl_in ? fp_div_by_zero_d : fp_div_by_zero;
    wire        fpt_inexact   = fp_dbl_in ? fp_inexact_d     : fp_inexact;
    wire [2:0]  w_fpc         = fp_dbl_in ? {fp_eq_d, fp_lt_d, fp_unordered_d}
                                          : {fp_eq,   fp_lt,   fp_unordered};
    logic [2:0] r_fpc;                                     // CMP_STAGE: see r_cls
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_fpc <= '0;
        else          r_fpc <= w_fpc;
    wire        fpc_eq, fpc_lt, fpc_unordered;
    assign {fpc_eq, fpc_lt, fpc_unordered} = CMP_STAGE ? r_fpc : w_fpc;

    //-----------------------------------------------------------------------------------
    // Unified FPR-write result mux — selects which sub-unit's output is
    // committed back to FPR[fd] this cycle. Only one of {arith, unary} is
    // active per cycle (the decoder is mutually exclusive); C.cond.S never
    // writes FPR.
    //-----------------------------------------------------------------------------------
    //   R3000A: a double result is 64 bits; fp_writeback goes to FPR[fd] and
    //   fp_writeback_hi to FPR[fd | 1] when fp_dbl_out.
    logic [D-1:0] fp_writeback;
    logic [D-1:0] fp_writeback_hi;
    always_comb begin : fpr_writeback_mux
        fp_writeback_hi = fpr_a64[63:32];
        unique case (cp1_fp_op)
            FP_SQRT  : fp_writeback = fp_sqrt_result;
            FP_ABS   : begin
                fp_writeback    = fp_dbl_in ? fpr_a_dat : m32_sign_v ? 32'h7FBF_FFFF : fp_abs_result;
                fp_writeback_hi = {1'b0, fpr_a64[62:32]};
            end
            FP_NEG   : begin
                fp_writeback    = fp_dbl_in ? fpr_a_dat : m32_sign_v ? 32'h7FBF_FFFF : fp_neg_result;
                fp_writeback_hi = {~fpr_a64[63], fpr_a64[62:32]};
            end
            FP_MOV   : fp_writeback = fp_mov_result;           // hi: fpr_a64[63:32]
            FP_MOVC  : fp_writeback = fp_mov_result;
            FP_CVT_WS: fp_writeback = fp_dbl_in ? fp_cvt_wd_result : fp_cvt_ws_result;
            FP_RND_WS: fp_writeback = fp_cvt_ws_result;
            FP_CVT_SW: {fp_writeback_hi, fp_writeback} = fp_dbl_out ? fp_cvt_dw_result
                                                                    : {32'h0, fp_cvt_sw_result};
            FP_CVT_FF: {fp_writeback_hi, fp_writeback} = fp_dbl_out ? fp_cvt_ds_result
                                                                    : {32'h0, fp_cvt_sd_result};
            default  : {fp_writeback_hi, fp_writeback} = fpt_result;   // ADD/SUB/MUL/DIV
        endcase
    end : fpr_writeback_mux

    //-----------------------------------------------------------------------------------
    // Combinational Logic — C.cond.S Condition Evaluation
    //
    //   Maps func[3:0] (cp1_fp_cond) to a single boolean result using the IEEE 754 / MIPS32
    //   comparison truth table.  cond[3]=1 selects the "signaling" variant of the
    //   same comparison: the same result, but any NaN operand raises Invalid. NaNs are
    //   legacy MIPS (FIR.Has2008 = 0): fraction bit 22 set marks a signalling NaN,
    //   which raises Invalid in every compare. A compare writes Cause (V or nothing)
    //   and ORs V into Flags; with Enable.V set it traps instead and FCC is unchanged.
    //-----------------------------------------------------------------------------------
    //   R3000A: a denormal operand, or Invalid with Enable.V clear, is E instead:
    //   Cause = E, FCC (C) and Flags unchanged.
    logic fp_cond_true;
    wire  fp_cmp_inv  = fp_snan_a_x | fp_snan_b_x | (cp1_fp_cond[3] & fpc_unordered);
    wire  r3k_cmp_e   = R3000A && fp_is_cmp && (r3k_dnorm || (fp_cmp_inv ? !fcsr_en_v : r2k_qnan));
    wire  fp_cmp_trap = fp_is_cmp && fp_cmp_inv && fcsr_en_v && !r3k_cmp_e;

    always_comb begin : fp_cond_eval
        case (cp1_fp_cond)
            4'h0, 4'h8: fp_cond_true = 1'b0;                            // F  / SF
            4'h1, 4'h9: fp_cond_true = fpc_unordered;                       // UN / NGLE
            4'h2, 4'hA: fp_cond_true = fpc_eq  & ~fpc_unordered;            // EQ / SEQ
            4'h3, 4'hB: fp_cond_true = fpc_eq  |  fpc_unordered;            // UEQ / NGL
            4'h4, 4'hC: fp_cond_true = fpc_lt  & ~fpc_unordered;            // OLT / LT
            4'h5, 4'hD: fp_cond_true = fpc_lt  |  fpc_unordered;            // ULT / NGE
            4'h6, 4'hE: fp_cond_true = (fpc_lt | fpc_eq) & ~fpc_unordered;  // OLE / LE
            4'h7, 4'hF: fp_cond_true = fpc_lt  | fpc_eq | fpc_unordered;    // ULE / NGT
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
    //   Maps the exception outputs to the MIPS32 FCSR exception bit positions:
    //   {E, V=invalid, Z=div_by_zero, O=overflow, U=underflow, I=inexact}. E is 0 here:
    //   an unimplemented op (FP_UNIMP) never reaches fp_done and sets Cause = E itself.
    //-----------------------------------------------------------------------------------
    //   The "V" (invalid) bit is the OR of the FPU-tree invalid, fp_sqrt's
    //   own invalid flag (SQRT.S), and CVT.W.S's saturation/NaN-input flag
    //   so the FCSR.Cause/Flags update is uniform across all sources.
    //   The tree's flags count only for its own ops (codes 0..7, op[3] = 0; it
    //   reports none for 4..7). MOV/CVT.W.S/CVT.S.W (8..A) reuse op[2:0] = 0..2
    //   and would otherwise pick up the flags of ADD/SUB/MUL on fs and ft.
    //   R3000A doubles: the tree's flags in the operands' format (fpt_*); CVT.W.D,
    //   CVT.S.D and CVT.D.S from fp_convert_d (CVT.D.W is exact).
    wire       fp_tree_op = ~cp1_fp_op[3];
    wire       fp_is_ff   = (cp1_fp_op == FP_CVT_FF);
    wire       fp_ff_sd   = fp_is_ff && fp_dbl_in;                                  // CVT.S.D
    wire [5:0] fp_cause_vec = {
        1'b0,                                                                       // Cause[5] = E (unimplemented)
        (fp_tree_op & fpt_invalid)
                   | (cp1_fp_op == FP_SQRT   ? fp_sqrt_invalid   : 1'b0)
                   | (cp1_fp_op == FP_CVT_WS ? (fp_dbl_in ? fp_cvt_wd_invalid
                                                          : fp_cvt_ws_invalid) : 1'b0)
                   | (cp1_fp_op == FP_RND_WS ? fp_cvt_ws_invalid : 1'b0)
                   | (fp_is_ff ? (fp_dbl_in ? fp_cvt_sd_invalid
                                            : fp_cvt_ds_invalid) : 1'b0),           // Cause[4] = V
        fp_tree_op & fpt_div_zero,                                                   // Cause[3] = Z
        (fp_tree_op & fpt_overflow)  | (fp_ff_sd & fp_cvt_sd_overflow),              // Cause[2] = O
        (fp_tree_op & fpt_underflow) | (fp_ff_sd & fp_cvt_sd_underflow),             // Cause[1] = U
        (fp_tree_op & fpt_inexact)
                   | (cp1_fp_op == FP_SQRT   ? fp_sqrt_inexact   : 1'b0)
                   | (cp1_fp_op == FP_CVT_WS ? (fp_dbl_in ? fp_cvt_wd_inexact
                                                          : fp_cvt_ws_inexact) : 1'b0)
                   | (cp1_fp_op == FP_RND_WS ? fp_cvt_ws_inexact : 1'b0)
                   | (cp1_fp_op == FP_CVT_SW && !fp_dbl_out ? fp_cvt_sw_inexact : 1'b0)
                   | (fp_ff_sd & fp_cvt_sd_inexact)                                 // Cause[0] = I
    };

    //   An arithmetic op traps when a Cause bit it sets is enabled (Enable[4:0] =
    //   {V, Z, O, U, I} lines up with Cause[4:0]). The trap is taken on its last EX
    //   cycle (fp_done), when the multicycle result and flags have settled; Cause is
    //   written and FPR[fd] and Flags are left unchanged.
    //   R3000A: E instead for a denormal operand, for Invalid with Enable.V clear,
    //   and for a tiny result. The floating_point unit's underflow is tiny before
    //   rounding and inexact; an exact tiny result is a denormal, so that is E too.
    //   Cause = E only; FPR[fd] and Flags unchanged, and the op always traps.
    //   Doubles: the same in binary64, CVT.S.D's tiny single included, and a quiet
    //   NaN converted between S and D (no result carries it bit for bit).
    wire fpt_res_dnorm = fp_dbl_in ? ((fp_result_d[62:52] == 11'h000) && (fp_result_d[51:0] != '0))
                                   : ((fp_result[30:23] == 8'h00) && (fp_result[22:0] != '0));
    wire fp_sd_dnorm   = (fp_cvt_sd_result[30:23] == 8'h00) && (fp_cvt_sd_result[22:0] != '0);
    wire r3k_tiny    = (fp_tree_op && (fpt_underflow || fpt_res_dnorm)) ||
                       (fp_ff_sd && (fp_cvt_sd_underflow || fp_sd_dnorm));
    wire r3k_ff_qnan = fp_is_ff && fp_nan_a_x && !fp_snan_a_x;
    wire r2k_latch_e;                                       // R2010: the last-result latch
    wire r3k_arith_e = R3000A && (r3k_dnorm || r3k_ff_qnan || r2k_latch_e ||
                       (fp_cause_vec[CP1_EXC_V] ? !fcsr_en_v : (r3k_tiny || r2k_qnan)));
    wire fp_trap = fp_done && (r3k_arith_e ||
        |(fp_cause_vec[CP1_EXC_V:CP1_EXC_I] & fcsr[CP1_FCSR_ENABLE_MSB:CP1_FCSR_ENABLE_LSB]));

    //-----------------------------------------------------------------------------------
    // R2010 last-result latch
    //
    //   The R2010 remembers the FPR pair and the format of its most recent result, and a
    //   CVT.S.D or CVT.D.S that reads that pair in the other format is E. Inferred from the
    //   SGI 4D/70 PROM's FPU test (computer/sgi_iris_4d70/doc/prom_analysis.md), not from a
    //   data sheet:
    //     * arithmetic and conversions set it, even when they trap and write nothing (a word
    //       result cannot disagree, so it just clears the latch);
    //     * MOV, ABS, NEG, a compare that traps and an encoding the FPA lacks leave it;
    //     * a compare that completes clears it;
    //     * it lapses while the pair holds another value (a load), and holds again once the
    //       value is back: the PROM's interrupt handler saves and restores the FPRs.
    //-----------------------------------------------------------------------------------
    generate
        if (R3000A && R2010) begin : g_r2010
            logic         r_lr_valid;                      // The last result was S or D...
            logic         r_lr_dbl;                        // ...D
            logic [O-2:0] r_lr_pair;                       // ...in this pair
            logic [63:0]  r_lr_val;                        // ...which held this after it
            always_ff @(posedge i_clk or negedge i_rst_n)
                if (!i_rst_n) begin
                    r_lr_valid <= 1'b0;
                    r_lr_dbl   <= 1'b0;
                    r_lr_pair  <= '0;
                    r_lr_val   <= '0;
                end else if (fp_done) begin
                    r_lr_valid <= (cp1_fp_op != FP_CVT_WS);
                    r_lr_dbl   <= fp_dbl_out;
                    r_lr_pair  <= cp1_fp_fd[O-1:1];
                    r_lr_val   <= {(fp_dbl_out && !fp_trap) ? fp_writeback_hi : fpr[fp_fd_hi],
                                   fp_trap ? fpr[cp1_fp_fd] : fp_writeback};
                end else if (fp_is_cmp && !r3k_cmp_e && !fp_cmp_trap)
                    r_lr_valid <= 1'b0;
            wire  w_lr_match = r_lr_valid && (r_lr_dbl != fp_dbl_in)
                               && (r_lr_pair == cp1_fp_fs[O-1:1]) && (r_lr_val == fpr_a64);
            logic r_lr_match;                              // CMP_STAGE: see r_cls
            always_ff @(posedge i_clk or negedge i_rst_n)
                if (!i_rst_n) r_lr_match <= 1'b0;
                else          r_lr_match <= w_lr_match;
            assign r2k_latch_e = fp_is_ff && (CMP_STAGE ? r_lr_match : w_lr_match);
        end else begin : g_no_r2010
            assign r2k_latch_e = 1'b0;
        end
    endgenerate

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
    wire         c_fpr_fp_wr = (fp_done && !fp_trap) || fp_unary_wr;
    wire         c_fpr_wr    = c_fpr_fp_wr || cp1_lo_we;
    wire [O-1:0] c_fpr_wa    = c_fpr_fp_wr ? cp1_fp_fd    : cp1_lo_wa;
    wire [D-1:0] c_fpr_wd    = c_fpr_fp_wr ? fp_writeback : cp1_wdata;
    // No reset: RAMs (see above).
    always_ff @(posedge i_clk) begin : FPR_WRITE
        if (c_fpr_wr)
            fpr[c_fpr_wa] <= c_fpr_wd;
        if (c_fpr_fp_wr && fp_dbl_out)                 // R3000A double: the odd register
            fpr[fp_fd_hi] <= fp_writeback_hi;
        if (cp1_hi_lane_we)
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
            // ── MTC1/LWC1: GPR → FPR; MTHC1 with FR = 0: GPR → FPR[fs | 1] ─────
            if (cp1_lo_we)
                fpr[cp1_lo_wa] <= cp1_wdata;

            // ── MTHC1 with FR = 1: GPR → high lane of FPR[fs] ──────────────────
            if (cp1_hi_lane_we)
                fpr_hi[cp1_addr] <= cp1_wdata;

            // ── FP result writeback: FPR[fd] ← arith / unary result ────────────
            //    (not when the op traps: the destination keeps its value)
            if ((fp_done && !fp_trap) || fp_unary_wr) begin
                fpr[cp1_fp_fd] <= fp_writeback;
                if (fp_dbl_out)                        // R3000A double: the odd register
                    fpr[fp_fd_hi] <= fp_writeback_hi;
            end
`endif

            // ── FCSR updates — priority chain ──────────────────────────────────
            if (cp1_ctrl_we && (cp1_ctrl_addr == CP1_CTRL_FCSR)) begin
                // CTC1: software full-write (highest priority); the R3010 keeps only
                // C, Cause, Enables, Flags and RM
                fcsr <= R3000A ? (cp1_ctrl_wdata & R3010_FCSR_MASK) : cp1_ctrl_wdata;
            end else if (fp_done) begin
                // FP arithmetic (incl. SQRT and the conversions): update Cause, and the
                // Flags unless the op traps
                fcsr[CP1_FCSR_CAUSE_MSB:CP1_FCSR_CAUSE_LSB] <= r3k_arith_e ? 6'b10_0000
                                                                           : fp_cause_vec;
                if (!fp_trap)
                    fcsr[CP1_FCSR_FLAGS_MSB:CP1_FCSR_FLAGS_LSB] <=
                        fcsr[CP1_FCSR_FLAGS_MSB:CP1_FCSR_FLAGS_LSB] | fp_cause_vec[4:0];
            end else if (r3k_sign_op) begin
                // R3000A ABS.S/NEG.S: Cause = E, V (trapped) or nothing; no Flags
                fcsr[CP1_FCSR_CAUSE_MSB:CP1_FCSR_CAUSE_LSB] <= {r3k_sign_e, r3k_sign_v, 4'b0000};
            end else if (r2k_mov) begin
                fcsr[CP1_FCSR_CAUSE_MSB:CP1_FCSR_CAUSE_LSB] <= '0;
            end else if (m32_sign_op) begin
                // MIPS32 ABS.S/NEG.S: Cause = V or nothing; unless that traps, V into Flags
                fcsr[CP1_FCSR_CAUSE_MSB:CP1_FCSR_CAUSE_LSB] <= {1'b0, m32_sign_v, 4'b0000};
                if (!m32_sign_trap)
                    fcsr[CP1_FCSR_FLAGS_MSB:CP1_FCSR_FLAGS_LSB] <=
                        fcsr[CP1_FCSR_FLAGS_MSB:CP1_FCSR_FLAGS_LSB] | {m32_sign_v, 4'b0000};
            end else if (fp_is_unimp || r3k_cmp_e) begin
                // Unimplemented operation, or an R3000A compare the R3010 leaves to
                // software: Cause = E only (E has no Enable or Flag bit)
                fcsr[CP1_FCSR_CAUSE_MSB:CP1_FCSR_CAUSE_LSB] <= 6'b10_0000;
            end else if (fp_is_cmp) begin
                // C.cond.S: Cause = V or nothing; unless that traps, V into Flags and
                // the addressed FCC bit set or cleared
                fcsr[CP1_FCSR_CAUSE_MSB:CP1_FCSR_CAUSE_LSB] <= {1'b0, fp_cmp_inv, 4'b0000};
                if (!fp_cmp_trap) begin
                    fcsr[CP1_FCSR_FLAGS_MSB:CP1_FCSR_FLAGS_LSB] <=
                        fcsr[CP1_FCSR_FLAGS_MSB:CP1_FCSR_FLAGS_LSB] | {fp_cmp_inv, 4'b0000};
                    fcsr[CP1_FCSR_FCC0_BIT] <= fcsr_fcc_mask[CP1_FCSR_FCC0_BIT] ? fp_cond_true
                                                                                 : fcsr[CP1_FCSR_FCC0_BIT];
                    fcsr[CP1_FCSR_FCC_HI_MSB:CP1_FCSR_FCC_HI_LSB] <=
                        (fcsr[CP1_FCSR_FCC_HI_MSB:CP1_FCSR_FCC_HI_LSB]
                         & ~fcsr_fcc_mask[CP1_FCSR_FCC_HI_MSB:CP1_FCSR_FCC_HI_LSB])
                        | (fcsr_fcc_mask[CP1_FCSR_FCC_HI_MSB:CP1_FCSR_FCC_HI_LSB]
                           & {7{fp_cond_true}});
                end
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
    //   An enabled exception of an arithmetic op (fp_trap, on its last EX cycle), or an
    //   unimplemented operation (always enabled). mips32_1 takes it as CP0 FPE.
    //   (Before BUG-066 this compared the 4-bit Cause[V:U] with the 5-bit Enable field,
    //   so each cause met the enable of the next lower exception, and it fired on the
    //   op's first EX cycle, before the multicycle flags had settled.)
    //-----------------------------------------------------------------------------------
    assign cp1_fp_except = fp_trap || fp_is_unimp || fp_cmp_trap || r3k_cmp_e || r3k_sign_trap ||
                           m32_sign_trap;

    //   R3000A: the FPA interrupt line, from FCSR as it stands: Cause.E, or a Cause bit
    //   whose Enable is set. It stays up until software rewrites FCSR (CTC1) or a later
    //   op clears Cause, so an op that raised it while interrupts were off is taken as
    //   an interrupt once they are on.
    assign cp1_fpa_int = R3000A && (fcsr[CP1_FCSR_CAUSE_MSB] ||
        |(fcsr[CP1_FCSR_CAUSE_LSB + CP1_EXC_V:CP1_FCSR_CAUSE_LSB]
          & fcsr[CP1_FCSR_ENABLE_MSB:CP1_FCSR_ENABLE_LSB]));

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
    //
    // READ_STAGE = 1: the read is made as the instruction leaves RD, into r_rdata, so that the
    // 32:1 mux is not in series with the forwarding and the ALU behind it. An FPR write in EX
    // on that same edge would be missed, and so would a new Status.FR: when it is to the pair
    // being read (or an MFHC1 follows a write of Status), cp1_rd_wait is high in the first EX
    // clock, and the FPR is read again. That is decided in RD: the wait holds back stores.
    wire [O-1:0]  c_rf_addr = !READ_STAGE || cp1_rd_wait ? cp1_addr    : cp1_rd_addr;
    wire          c_rf_hi   = !READ_STAGE || cp1_rd_wait ? cp1_hi_read : cp1_rd_hi_read;
    wire [O-1:0]  c_rf_lo   = (c_rf_hi && hi_to_pair) ? {c_rf_addr[O-1:1], 1'b1} : c_rf_addr;
    wire [D-1:0]  c_rf_dat  = (c_rf_hi && !hi_to_pair) ? fpr_hi[c_rf_addr] : fpr[c_rf_lo];
    logic [D-1:0] r_rdata;
    logic         r_rd_stale;                              // EX wrote the pair r_rdata came from, or FR
    //   What EX may write, whether or not it traps: a trap flushes the reader
    wire          c_wr_mt   = cp1_en && (cp1_we || cp1_hi_we) && (cp1_addr[O-1:1] == cp1_rd_addr[O-1:1]);
    wire          c_wr_fp   = cp1_fp_en && (cp1_fp_op != FP_CMP) && (cp1_fp_fd[O-1:1] == cp1_rd_addr[O-1:1]);
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            r_rdata    <= '0;
            r_rd_stale <= 1'b0;
        end else if (READ_STAGE && (cp1_rd_move || cp1_rd_wait)) begin
            r_rdata    <= c_rf_dat;
            r_rd_stale <= !cp1_rd_wait && (c_wr_mt || c_wr_fp || (cp1_ex_wr_status && cp1_rd_hi_read));
        end
    assign cp1_rd_wait = READ_STAGE && cp1_ex_read && r_rd_stale;
    assign cp1_rdata   = READ_STAGE ? r_rdata : c_rf_dat;

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Control-Register Read (CFC1)
    //
    // Single-cycle read assumption matches the MFC1 path above: cp1_ctrl_addr
    // is EX-stage stable when CFC1 selects cp1_ctrl_rdata in writeback.
    //-----------------------------------------------------------------------------------
    always_comb begin : ctrl_reg_read
        case (cp1_ctrl_addr)
            CP1_CTRL_FIR:  cp1_ctrl_rdata = R3000A ? (R2010 ? R2010_FCR0 : R3010_FCR0) : CP1_FIR_VALUE;
            CP1_CTRL_FCSR: cp1_ctrl_rdata = fcsr;
            default:       cp1_ctrl_rdata = '0;
        endcase
    end : ctrl_reg_read

endmodule : coprocessor_1
`undef FP_KEEP
`default_nettype wire
