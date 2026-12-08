//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_defs.svh
//  Description:
//      Shared 65C816 encodings (mnemonic IDs, addressing modes, operand width
//      selects, ALU operations). Included inside a module body; kept as
//      localparams rather than a package because unit filelists are sorted
//      alphabetically and a package file would not compile first.
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------

// Each includer uses only a subset of these constants.
// verilator lint_off UNUSEDPARAM

// Mnemonic IDs (alphabetical)
localparam logic [6:0] MN_ADC = 7'd0,  MN_AND = 7'd1,  MN_ASL = 7'd2,  MN_BCC = 7'd3;
localparam logic [6:0] MN_BCS = 7'd4,  MN_BEQ = 7'd5,  MN_BIT = 7'd6,  MN_BMI = 7'd7;
localparam logic [6:0] MN_BNE = 7'd8,  MN_BPL = 7'd9,  MN_BRA = 7'd10, MN_BRK = 7'd11;
localparam logic [6:0] MN_BRL = 7'd12, MN_BVC = 7'd13, MN_BVS = 7'd14, MN_CLC = 7'd15;
localparam logic [6:0] MN_CLD = 7'd16, MN_CLI = 7'd17, MN_CLV = 7'd18, MN_CMP = 7'd19;
localparam logic [6:0] MN_COP = 7'd20, MN_CPX = 7'd21, MN_CPY = 7'd22, MN_DEC = 7'd23;
localparam logic [6:0] MN_DEX = 7'd24, MN_DEY = 7'd25, MN_EOR = 7'd26, MN_INC = 7'd27;
localparam logic [6:0] MN_INX = 7'd28, MN_INY = 7'd29, MN_JML = 7'd30, MN_JMP = 7'd31;
localparam logic [6:0] MN_JSL = 7'd32, MN_JSR = 7'd33, MN_LDA = 7'd34, MN_LDX = 7'd35;
localparam logic [6:0] MN_LDY = 7'd36, MN_LSR = 7'd37, MN_MVN = 7'd38, MN_MVP = 7'd39;
localparam logic [6:0] MN_NOP = 7'd40, MN_ORA = 7'd41, MN_PEA = 7'd42, MN_PEI = 7'd43;
localparam logic [6:0] MN_PER = 7'd44, MN_PHA = 7'd45, MN_PHB = 7'd46, MN_PHD = 7'd47;
localparam logic [6:0] MN_PHK = 7'd48, MN_PHP = 7'd49, MN_PHX = 7'd50, MN_PHY = 7'd51;
localparam logic [6:0] MN_PLA = 7'd52, MN_PLB = 7'd53, MN_PLD = 7'd54, MN_PLP = 7'd55;
localparam logic [6:0] MN_PLX = 7'd56, MN_PLY = 7'd57, MN_REP = 7'd58, MN_ROL = 7'd59;
localparam logic [6:0] MN_ROR = 7'd60, MN_RTI = 7'd61, MN_RTL = 7'd62, MN_RTS = 7'd63;
localparam logic [6:0] MN_SBC = 7'd64, MN_SEC = 7'd65, MN_SED = 7'd66, MN_SEI = 7'd67;
localparam logic [6:0] MN_SEP = 7'd68, MN_STA = 7'd69, MN_STP = 7'd70, MN_STX = 7'd71;
localparam logic [6:0] MN_STY = 7'd72, MN_STZ = 7'd73, MN_TAX = 7'd74, MN_TAY = 7'd75;
localparam logic [6:0] MN_TCD = 7'd76, MN_TCS = 7'd77, MN_TDC = 7'd78, MN_TRB = 7'd79;
localparam logic [6:0] MN_TSB = 7'd80, MN_TSC = 7'd81, MN_TSX = 7'd82, MN_TXA = 7'd83;
localparam logic [6:0] MN_TXS = 7'd84, MN_TXY = 7'd85, MN_TYA = 7'd86, MN_TYX = 7'd87;
localparam logic [6:0] MN_WAI = 7'd88, MN_WDM = 7'd89, MN_XBA = 7'd90, MN_XCE = 7'd91;

// Addressing modes. Modes 16-31 are data-memory modes (bit 4 set); 0-15 are not.
localparam logic [4:0] AM_IMP      = 5'd0;   // Implied
localparam logic [4:0] AM_ACC      = 5'd1;   // Accumulator
localparam logic [4:0] AM_IMM_M    = 5'd2;   // Immediate, 1 byte if acc is 8-bit else 2
localparam logic [4:0] AM_IMM_X    = 5'd3;   // Immediate, 1 byte if index is 8-bit else 2
localparam logic [4:0] AM_IMM_8    = 5'd4;   // Immediate, always 1 byte (also BRK/COP/WDM signature)
localparam logic [4:0] AM_REL      = 5'd5;   // PC-relative, 8-bit offset
localparam logic [4:0] AM_RELL     = 5'd6;   // PC-relative long, 16-bit offset
localparam logic [4:0] AM_STK      = 5'd7;   // Stack push/pull/return, no operand
localparam logic [4:0] AM_STK_ABS  = 5'd8;   // PEA: 16-bit operand pushed
localparam logic [4:0] AM_STK_RELL = 5'd9;   // PER: 16-bit PC-relative operand
localparam logic [4:0] AM_ABSI     = 5'd10;  // (abs)   JMP pointer
localparam logic [4:0] AM_ABSIX    = 5'd11;  // (abs,X) JMP/JSR pointer
localparam logic [4:0] AM_ABSIL    = 5'd12;  // [abs]   JML pointer
localparam logic [4:0] AM_BM       = 5'd13;  // Block move (srcbk,dstbk)
localparam logic [4:0] AM_DP       = 5'd16;  // dp
localparam logic [4:0] AM_DPX      = 5'd17;  // dp,X
localparam logic [4:0] AM_DPY      = 5'd18;  // dp,Y
localparam logic [4:0] AM_DPI      = 5'd19;  // (dp)
localparam logic [4:0] AM_DPIX     = 5'd20;  // (dp,X)
localparam logic [4:0] AM_DPIY     = 5'd21;  // (dp),Y
localparam logic [4:0] AM_DPIL     = 5'd22;  // [dp]
localparam logic [4:0] AM_DPILY    = 5'd23;  // [dp],Y
localparam logic [4:0] AM_ABS      = 5'd24;  // abs
localparam logic [4:0] AM_ABSX     = 5'd25;  // abs,X
localparam logic [4:0] AM_ABSY     = 5'd26;  // abs,Y
localparam logic [4:0] AM_ABSL     = 5'd27;  // long
localparam logic [4:0] AM_ABSLX    = 5'd28;  // long,X
localparam logic [4:0] AM_SR       = 5'd29;  // sr,S
localparam logic [4:0] AM_SRIY     = 5'd30;  // (sr,S),Y
localparam logic [4:0] AM_STK_DPI  = 5'd31;  // PEI: (dp) pushed

// Operand width select
localparam logic [2:0] W_NONE = 3'd0;        // No sized datum
localparam logic [2:0] W_M    = 3'd1;        // Follows accumulator width (M / E)
localparam logic [2:0] W_X    = 3'd2;        // Follows index width (X / E)
localparam logic [2:0] W_8    = 3'd3;        // Always 8 bits
localparam logic [2:0] W_16   = 3'd4;        // Always 16 bits

// ALU operations
localparam logic [3:0] ALU_ADC  = 4'd0;      // A + B + C (binary or decimal)
localparam logic [3:0] ALU_SBC  = 4'd1;      // A - B - !C (binary or decimal)
localparam logic [3:0] ALU_AND  = 4'd2;
localparam logic [3:0] ALU_ORA  = 4'd3;
localparam logic [3:0] ALU_EOR  = 4'd4;
localparam logic [3:0] ALU_ASL  = 4'd5;      // Operates on B
localparam logic [3:0] ALU_LSR  = 4'd6;      // Operates on B
localparam logic [3:0] ALU_ROL  = 4'd7;      // Operates on B
localparam logic [3:0] ALU_ROR  = 4'd8;      // Operates on B
localparam logic [3:0] ALU_INC  = 4'd9;      // B + 1
localparam logic [3:0] ALU_DEC  = 4'd10;     // B - 1
localparam logic [3:0] ALU_CMP  = 4'd11;     // A - B, flags only (decimal ignored)
localparam logic [3:0] ALU_BIT  = 4'd12;     // A & B; N/V from B
localparam logic [3:0] ALU_TSB  = 4'd13;     // A | B; Z from A & B
localparam logic [3:0] ALU_TRB  = 4'd14;     // ~A & B; Z from A & B
localparam logic [3:0] ALU_PASS = 4'd15;     // B

// verilator lint_on UNUSEDPARAM
