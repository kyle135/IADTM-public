//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_ml505_cells.sv
//  Description:
//      Our own functional models, without delays, of the cells netgen uses in the ML505
//      netlist, for `make gate11_sim_ml505`. Xilinx's simprims have delays and specify
//      blocks that Verilator ignores and Icarus 11 does not get through. trce checks the
//      timing; this checks that XST built what the RTL says.
//
//      Only what this netlist uses is modelled: the latch must be a route-through and the
//      DSP48E an unregistered multiplier, and a run stops if they are not. A cell that is
//      missing here stops the build.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module X_BUF #(parameter LOC="")(input I, output O); assign O=I; endmodule
module X_CKBUF #(parameter LOC="")(input I, output O); assign O=I; endmodule
module X_OBUF #(parameter LOC="")(input I, output O); assign O=I; endmodule
module X_INV #(parameter LOC="")(input I, output O); assign O=~I; endmodule
module X_OBUFT #(parameter LOC="")(input I, input CTL, output O); assign O = CTL ? 1'bz : I; endmodule
module X_ONE #(parameter LOC="")(output O); assign O=1'b1; endmodule
module X_ZERO #(parameter LOC="")(output O); assign O=1'b0; endmodule
module X_IPAD #(parameter LOC="")(input PAD); endmodule
module X_OPAD #(parameter LOC="")(input PAD); endmodule
module X_BPAD #(parameter LOC="")(inout PAD); endmodule
module X_MUX2 #(parameter LOC="")(input IA, input IB, input SEL, output O); assign O = SEL ? IB : IA; endmodule
module X_LUT5 #(parameter LOC="", parameter [31:0] INIT=0)(input ADR0,ADR1,ADR2,ADR3,ADR4, output O);
  assign O = INIT[{ADR4,ADR3,ADR2,ADR1,ADR0}]; endmodule
module X_LUT6 #(parameter LOC="", parameter [63:0] INIT=0)(input ADR0,ADR1,ADR2,ADR3,ADR4,ADR5, output O);
  assign O = INIT[{ADR5,ADR4,ADR3,ADR2,ADR1,ADR0}]; endmodule
module X_CARRY4 #(parameter LOC="")(input CI, input CYINIT, input [3:0] DI, input [3:0] S, output [3:0] CO, output [3:0] O);
  wire c0 = CI | CYINIT; wire [3:0] c /*verilator split_var*/;
  assign c[0] = S[0] ? c0 : DI[0]; assign c[1] = S[1] ? c[0] : DI[1];
  assign c[2] = S[2] ? c[1] : DI[2]; assign c[3] = S[3] ? c[2] : DI[3];
  assign CO = c; assign O = S ^ {c[2:0], c0}; endmodule
module X_FF #(parameter LOC="", parameter INIT=1'b0)(input I, input CE, input CLK, input SET, input RST, output reg O);
  initial O = INIT;
  always @(posedge CLK or posedge SET or posedge RST) if (RST) O <= 1'b0; else if (SET) O <= 1'b1; else if (CE) O <= I;
endmodule
// The netlist's one latch is a route-through: GE = 1 and the gate open.
module X_LATCHE #(parameter LOC="", parameter INIT=1'b0)(input I, input GE, input CLK, input SET, input RST, output O);
  assign O = I;
  always @(*) if ($time > 0 && !(GE && CLK && !SET && !RST)) $fatal(1, "X_LATCHE %m is not transparent"); endmodule
// Both DSP48Es are unregistered multipliers: P = A[24:0] x B.
module X_DSP48E #(parameter LOC="", AREG=1,ACASCREG=1,BREG=1,BCASCREG=1,CREG=1,PREG=1,MREG=1,OPMODEREG=1,ALUMODEREG=1,
  CARRYINREG=1,CARRYINSELREG=1,MULTCARRYINREG=1, B_INPUT="",A_INPUT="",USE_MULT="",USE_SIMD="",SEL_PATTERN="",SEL_MASK="",
  SEL_ROUNDING_MASK="",AUTORESET_PATTERN_DETECT="",AUTORESET_PATTERN_DETECT_OPTINV="",USE_PATTERN_DETECT="",
  parameter [47:0] PATTERN=0, MASK=0)
 (input CARRYIN,CEA1,CEA2,CEB1,CEB2,CEC,CECTRL,CEP,CEM,CECARRYIN,CEMULTCARRYIN,CLK,RSTA,RSTB,RSTC,RSTCTRL,RSTP,RSTM,
  RSTALLCARRYIN,CEALUMODE,RSTALUMODE,CARRYCASCIN,MULTSIGNIN, output PATTERNBDETECT,PATTERNDETECT,OVERFLOW,UNDERFLOW,
  CARRYCASCOUT,MULTSIGNOUT, input [29:0] A, input [47:0] PCIN, input [17:0] B, input [47:0] C, input [2:0] CARRYINSEL,
  input [6:0] OPMODE, input [17:0] BCIN, input [3:0] ALUMODE, input [29:0] ACIN, output [47:0] PCOUT, P,
  output [17:0] BCOUT, output [29:0] ACOUT, output [3:0] CARRYOUT);
  wire signed [47:0] p = $signed(A[24:0]) * $signed(B);
  assign P = p;
  initial if (AREG+BREG+MREG+PREG != 0) $fatal(1, "registered DSP48E");
  always @(*) if ($time > 0 && (OPMODE != 7'b0000101 || ALUMODE != 0 || CARRYIN)) $fatal(1, "DSP48E %m: OPMODE %b", OPMODE);
endmodule
