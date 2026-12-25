//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sky130_cell_stubs.sv
//  Description:
//      Black-box declarations of the sky130_fd_sc_hd cells that sky130_prefix_add instantiates,
//      so that the slang front end can elaborate it. LibreLane takes the cells themselves from
//      the PDK. Empty unless FAST_ADD_SKY130 is defined.
//
//  Date:        2026-12-25
//---------------------------------------------------------------------------------------
`ifdef FAST_ADD_SKY130
`default_nettype none

(* blackbox *)
module sky130_fd_sc_hd__inv_1 (input wire A, output wire Y);
endmodule

(* blackbox *)
module sky130_fd_sc_hd__inv_2 (input wire A, output wire Y);
endmodule

(* blackbox *)
module sky130_fd_sc_hd__nand2_1 (input wire A, input wire B, output wire Y);
endmodule

(* blackbox *)
module sky130_fd_sc_hd__nor2_1 (input wire A, input wire B, output wire Y);
endmodule

(* blackbox *)
module sky130_fd_sc_hd__o21ai_1 (input wire A1, input wire A2, input wire B1, output wire Y);
endmodule

(* blackbox *)
module sky130_fd_sc_hd__a21oi_1 (input wire A1, input wire A2, input wire B1, output wire Y);
endmodule

(* blackbox *)
module sky130_fd_sc_hd__xor2_1 (input wire A, input wire B, output wire X);
endmodule

(* blackbox *)
module sky130_fd_sc_hd__xor2_2 (input wire A, input wire B, output wire X);
endmodule

(* blackbox *)
module sky130_fd_sc_hd__xnor2_2 (input wire A, input wire B, output wire Y);
endmodule

`default_nettype wire
`endif
