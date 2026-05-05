//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Design Name:  MIPS32 Floating-Point Coprocessor (CP1) — Register File
// Module Name:  coprocessor_1
// Description:
//   Implements the MIPS32 CP1 architectural state that is accessible from the
//   integer pipeline via MFC1/MTC1 (GPR↔FPR) and CFC1/CTC1 (GPR↔Ctrl-Reg).
//
//   The module contains two storage elements:
//
//     1. FPR File — 32 × 32-bit floating-point registers (F0..F31).
//        Written by MTC1 (cp1_we + cp1_addr + cp1_wdata) one cycle after decode.
//        Read by MFC1 (cp1_addr → cp1_rdata) in the same EX cycle.
//
//     2. Control Registers
//        ┌──────┬──────────────────────────────────────────────────────────┐
//        │ Addr │ Register                                                 │
//        ├──────┼──────────────────────────────────────────────────────────┤
//        │   0  │ FIR — Implementation Register (read-only, = 0x0000_2600  │
//        │  31  │ FCSR — FPU Control/Status Register (read-write)          │
//        └──────┴──────────────────────────────────────────────────────────┘
//
// ── Architectural Overview ───────────────────────────────────────────────────
//
//                    MTC1 / MFC1 (FPR access)
//                    ────────────────────────
//
//   Decode/RD stage                    EX stage (this module)
//   ┌────────────────────────┐         ┌────────────────────────────────┐
//   │  Instr[25:21] = COP1   │         │  ┌──────────────────────────┐  │
//   │  rs = 5'b00000 (MFC1)  ├──en─────►  │                          │  │
//   │  rs = 5'b00100 (MTC1)  ├──we─────►  │  FPR File 32×32          │  │
//   │  fd = instr[15:11]  ───┼──addr───►  │  fpr[0..31]              │  │
//   │  GPR[rt]            ───┼──wdata──►  │                          │  │
//   └────────────────────────┘         │  └──────────────────────────┘  │
//                                      │         │ rdata                │
//                                      │         ▼                      │
//                                      │  ┌──────────────┐              │
//                                      │  │  Read mux    ├──cp1_rdata──►│
//                                      │  │  fpr[addr]   │              │
//                                      │  └──────────────┘              │
//                                      └────────────────────────────────┘
//
//
//                    CTC1 / CFC1 (Control-register access)
//                    ─────────────────────────────────────
//
//   Decode/RD stage                    EX stage (this module)
//   ┌────────────────────────┐           ┌──────────────────────────────────┐
//   │  Instr[25:21] = COP1   │           │ ┌──────────────────────────┐     │
//   │  rs = 5'b00010 (CFC1)  ├──ctrl_we─►│ │ FCSR [31] (R/W)          │     │
//   │  rs = 5'b00110 (CTC1)  ├──ctrl_a──►│ │ FIR  [0]  (R-only const) │     │
//   │  fs = instr[15:11]     ├──ctrl_a──►│ └──────────────────────────┘     │
//   │  GPR[rt]               ├──ctrl_w──►│         │                        │
//   └────────────────────────┘           │         ▼                        │
//                                        │  ┌──────────────────────────┐    │
//                                        │  │  Ctrl-reg read mux       │    │
//                                        │  │  0 → CP1_FIR_VALUE       ├───►│ cp1_ctrl_rdata
//                                        │  │  31 → fcsr               │    │
//                                        │  └──────────────────────────┘    │
//                                        └──────────────────────────────────┘
//
//
// ── FCSR Bit Field Layout ────────────────────────────────────────────────────
//
//  31   25  24  23  22 18 17    12 11     7 6     2 1    0
//  ┌──────┬───┬───┬──────┬────────┬────────┬───────┬──────┐
//  │FCC7:1│FS │FCC│ Rsvd │  Cause │ Enable │ Flags │  RM  │
//  │  [7] │[1]│[0]│  [5] │   [6]  │   [5]  │  [5]  │  [2] │
//  └──────┴───┴───┴──────┴────────┴────────┴───────┴──────┘
//
//    FCC[7:0]    — Floating-Point Condition Codes (set/cleared by FP compare)
//    FS          — Flush-to-zero: denormals are flushed to zero when set
//    Cause[5:0]  — Exception cause (cleared after completion): E/V/Z/O/U/I
//    Enable[4:0] — Exception enable mask (trap-on-exception for V/Z/O/U/I)
//    Flags[4:0]  — Sticky exception flags (set on first occurrence)
//    RM[1:0]     — Rounding mode (RN=00, RZ=01, RP=10, RM=11)
//
// ── Completion Roadmap ───────────────────────────────────────────────────────
//   1. Add COP1 unusable trap: assert exception when cp1_usable=0 and an FP
//      instruction executes (requires CP0 Status.CU1 gating).
//   2. Add FP operation pipeline: ADD.S/D, SUB.S/D, MUL.S/D, DIV.S/D,
//      CVT.*, C.cond.S/D — sourced from FPR, result written to FPR.
//   3. Add exception classification: IEEE-754 flags → FCSR.Cause/Flags,
//      propagate to CP0.Cause.FPE when FCSR.Enable is set.
//   4. Add 64-bit pair view semantics (FR=0 mode: F0/F1 → 64-bit double).
//---------------------------------------------------------------------------------------
import coprocessor_1_hdl_pkg::*;
`default_nettype none
module coprocessor_1
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Description(s)
    //---------------------------------------//------------------------------------------
    parameter integer D = 32,                // Data path width in bits
    parameter integer O = 5                  // FPR address width (log2 of FPR_COUNT)
)  (//---------------------------------------//------------------------------------------
    // Global Signals                        // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire          clk,                // Core clock
    input  wire          rstn,               // Async reset, active-low
    //---------------------------------------//------------------------------------------
    // FPR Interface (MFC1 / MTC1)           // Description(s)
    //---------------------------------------//------------------------------------------
    input  wire          cp1_en,             // CP1 operation enable (COP1 instruction)
    input  wire          cp1_we,             // FPR write enable (MTC1)
    input  wire [O-1:0]  cp1_addr,           // FPR address (instr[15:11], 5 bits)
    input  wire [D-1:0]  cp1_wdata,          // FPR write data (GPR[rt] forwarded)
    output logic [D-1:0] cp1_rdata,          // FPR read data → write-back mux (MFC1)
    output logic         cp1_ready,          // CP1 result ready (always 1 — 1-cycle latency)
    output logic         cp1_usable,         // CP1 available (Status.CU1 — always 1 for now)
    //---------------------------------------//------------------------------------------
    // Control-Register Interface (CFC1/CTC1)// Description(s)
    //---------------------------------------//------------------------------------------
    input  wire          cp1_ctrl_we,        // Control-register write enable (CTC1)
    input  wire [O-1:0]  cp1_ctrl_addr,      // Control-register address (instr[15:11])
    input  wire [D-1:0]  cp1_ctrl_wdata,     // Control-register write data (GPR[rt])
    output logic [D-1:0] cp1_ctrl_rdata      // Control-register read data → write-back (CFC1)
);

    //-----------------------------------------------------------------------------------
    // Internal Storage
    //-----------------------------------------------------------------------------------
    logic [D-1:0] fpr  [0:FPR_COUNT-1];      // 32 × 32-bit floating-point register file
    logic [D-1:0] fcsr;                      // FPU Control/Status Register (ctrl reg 31)

    //-----------------------------------------------------------------------------------
    // Sequential Logic — Clocked State
    //
    //   Reset:  All FPRs and FCSR cleared to zero.
    //           cp1_ready and cp1_usable asserted immediately after reset.
    //
    //   FPR write (MTC1):  Gated by cp1_en & cp1_we to prevent spurious writes
    //                      when the coprocessor is not the target instruction.
    //
    //   FCSR write (CTC1): Only address CP1_CTRL_FCSR (31) is writable.
    //                      Address CP1_CTRL_FIR (0) is silently ignored here
    //                      because FIR is read-only (value from package constant).
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            for (int i = 0; i < FPR_COUNT; i = i + 1)
                fpr[i]     <= '0;
            fcsr       <= '0;
            cp1_ready  <= 1'b1;
            cp1_usable <= 1'b1;
        end else begin
            cp1_ready  <= 1'b1;
            cp1_usable <= 1'b1;
            if (cp1_en && cp1_we)
                fpr[cp1_addr] <= cp1_wdata;
            if (cp1_ctrl_we && (cp1_ctrl_addr == CP1_CTRL_FCSR))
                fcsr <= cp1_ctrl_wdata;
        end
    end

    //-----------------------------------------------------------------------------------
    // Combinational Logic — FPR Read (MFC1)
    //
    //   Reads the FPR file asynchronously so the value is available to the
    //   write-back mux in the same EX cycle without adding pipeline latency.
    //   The read address cp1_addr is the fd field (instr[15:11]).
    //-----------------------------------------------------------------------------------
    always_comb
        cp1_rdata = fpr[cp1_addr];

    //-----------------------------------------------------------------------------------
    // Combinational Logic — Control-Register Read (CFC1)
    //
    //   Address 0  → FIR: constant from coprocessor_1_hdl_pkg (CP1_FIR_VALUE).
    //                Bit 13 (W=1): 32-bit fixed-point convert supported.
    //                Bit 10 (D=1): double-precision arithmetic supported.
    //                Bit  9 (S=1): single-precision arithmetic supported.
    //
    //   Address 31 → FCSR: full read-write register.
    //
    //   Other addresses return zero (reserved, undefined by MIPS32 spec).
    //-----------------------------------------------------------------------------------
    always_comb begin
        case (cp1_ctrl_addr)
            CP1_CTRL_FIR:  cp1_ctrl_rdata = CP1_FIR_VALUE;
            CP1_CTRL_FCSR: cp1_ctrl_rdata = fcsr;
            default:       cp1_ctrl_rdata = '0;
        endcase
    end

endmodule : coprocessor_1
`default_nettype wire
