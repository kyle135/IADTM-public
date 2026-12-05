//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     coprocessor_1_hdl_pkg
// Description:     Common CP1 constants used by coprocessor_1.
//---------------------------------------------------------------------------------------
package coprocessor_1_hdl_pkg;
    parameter int D = 32;
    parameter int O = 5;
    parameter int FPR_COUNT = 32;

    //-------------------------------------------------------------------------
    // Control register addresses within the CP1 control register space.
    // These are selected by the fs field of CFC1/CTC1 instructions.
    //-------------------------------------------------------------------------
    localparam logic [O-1:0] CP1_CTRL_FIR  = 5'd0;   // FPU Implementation Register (read-only)
    localparam logic [O-1:0] CP1_CTRL_FCSR = 5'd31;  // FPU Control/Status Register

    //-------------------------------------------------------------------------
    // FIR — FPU Implementation Register (CP1 control reg 0, read-only).
    //
    // Bit layout (MIPS32 Release 2, the bits Linux's MIPS_FPIR_* masks test):
    //   [31:25]  0
    //   [24]     FC  = 0              no FCCR/FEXR/FENR control registers
    //   [23]     Has2008 = 0
    //   [22]     F64 = 1              64-bit FPRs: Status.FR is writable
    //   [21]     L   = 0              no 64-bit fixed-point
    //   [20]     W   = 1              32-bit fixed-point (CVT/ROUND/TRUNC/CEIL/FLOOR.W.S)
    //   [19]     3D  = 0              no MIPS-3D extension
    //   [18]     PS  = 0              no paired-single
    //   [17]     D   = 0              no double precision (.D traps with Cause.E)
    //   [16]     S   = 1              single precision
    //   [15:8]   ProcessorID          (0x00)
    //   [7:0]    Revision             (0x00)
    // Until 2026-12-05 this read 0x0000_2600 (W, D, S at bits 13, 10, 9), which software
    // decodes as ProcessorID 0x26 with no S or D.
    //-------------------------------------------------------------------------
    localparam logic [D-1:0] CP1_FIR_VALUE = 32'h0051_0000;

    //-------------------------------------------------------------------------
    // FCSR — FPU Control/Status Register (CP1 control reg 31).
    //
    // Bit layout (MIPS32 Vol. II):
    //   [31:25]  FCC[7:1]  — Floating-Point Condition Code bits 1–7
    //   [24]     FS        — Flush-to-zero mode
    //   [23]     FCC[0]    — Floating-Point Condition Code bit 0
    //   [22:18]  Reserved
    //   [17:12]  Cause     — Exception cause bits (cleared after instruction completes)
    //   [11:7]   Enable    — Exception enable (trap-on-exception) mask
    //   [6:2]    Flags     — Sticky exception flags
    //   [1:0]    RM        — Rounding mode
    //-------------------------------------------------------------------------
    localparam int CP1_FCSR_FCC_HI_MSB = 31;
    localparam int CP1_FCSR_FCC_HI_LSB = 25;
    localparam int CP1_FCSR_FS_BIT     = 24;
    localparam int CP1_FCSR_FCC0_BIT   = 23;
    localparam int CP1_FCSR_CAUSE_MSB  = 17;
    localparam int CP1_FCSR_CAUSE_LSB  = 12;
    localparam int CP1_FCSR_ENABLE_MSB = 11;
    localparam int CP1_FCSR_ENABLE_LSB =  7;
    localparam int CP1_FCSR_FLAGS_MSB  =  6;
    localparam int CP1_FCSR_FLAGS_LSB  =  2;
    localparam int CP1_FCSR_RM_MSB     =  1;
    localparam int CP1_FCSR_RM_LSB     =  0;

    // Rounding mode encodings (FCSR[1:0])
    localparam logic [1:0] CP1_RM_RN = 2'b00;   // Round to nearest (ties to even)
    localparam logic [1:0] CP1_RM_RZ = 2'b01;   // Round toward zero (truncate)
    localparam logic [1:0] CP1_RM_RP = 2'b10;   // Round toward +∞
    localparam logic [1:0] CP1_RM_RM = 2'b11;   // Round toward −∞

    // FCSR exception bit positions within the Cause / Enable / Flags groups
    localparam int CP1_EXC_I = 0;  // Inexact
    localparam int CP1_EXC_U = 1;  // Underflow
    localparam int CP1_EXC_O = 2;  // Overflow
    localparam int CP1_EXC_Z = 3;  // Division-by-zero
    localparam int CP1_EXC_V = 4;  // Invalid operation
    localparam int CP1_EXC_E = 5;  // Unimplemented operation (Cause only)

    //-------------------------------------------------------------------------
    // FPR register-map constants (logical names F0..F31)
    //-------------------------------------------------------------------------
    localparam logic [O-1:0] CP1_F0  = 5'd0;
    localparam logic [O-1:0] CP1_F1  = 5'd1;
    localparam logic [O-1:0] CP1_F2  = 5'd2;
    localparam logic [O-1:0] CP1_F3  = 5'd3;
    localparam logic [O-1:0] CP1_F4  = 5'd4;
    localparam logic [O-1:0] CP1_F5  = 5'd5;
    localparam logic [O-1:0] CP1_F6  = 5'd6;
    localparam logic [O-1:0] CP1_F7  = 5'd7;
    localparam logic [O-1:0] CP1_F8  = 5'd8;
    localparam logic [O-1:0] CP1_F9  = 5'd9;
    localparam logic [O-1:0] CP1_F10 = 5'd10;
    localparam logic [O-1:0] CP1_F11 = 5'd11;
    localparam logic [O-1:0] CP1_F12 = 5'd12;
    localparam logic [O-1:0] CP1_F13 = 5'd13;
    localparam logic [O-1:0] CP1_F14 = 5'd14;
    localparam logic [O-1:0] CP1_F15 = 5'd15;
    localparam logic [O-1:0] CP1_F16 = 5'd16;
    localparam logic [O-1:0] CP1_F17 = 5'd17;
    localparam logic [O-1:0] CP1_F18 = 5'd18;
    localparam logic [O-1:0] CP1_F19 = 5'd19;
    localparam logic [O-1:0] CP1_F20 = 5'd20;
    localparam logic [O-1:0] CP1_F21 = 5'd21;
    localparam logic [O-1:0] CP1_F22 = 5'd22;
    localparam logic [O-1:0] CP1_F23 = 5'd23;
    localparam logic [O-1:0] CP1_F24 = 5'd24;
    localparam logic [O-1:0] CP1_F25 = 5'd25;
    localparam logic [O-1:0] CP1_F26 = 5'd26;
    localparam logic [O-1:0] CP1_F27 = 5'd27;
    localparam logic [O-1:0] CP1_F28 = 5'd28;
    localparam logic [O-1:0] CP1_F29 = 5'd29;
    localparam logic [O-1:0] CP1_F30 = 5'd30;
    localparam logic [O-1:0] CP1_F31 = 5'd31;

endpackage : coprocessor_1_hdl_pkg
