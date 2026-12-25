//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        alu_fast_add.sv
//  Module:      alu_fast_add
//  Description:
//      Parallel-prefix (Kogge-Stone) adder that stays one through an area-driven ASIC
//      synthesis, used on the core's slowest carry chains when mips32_1's FAST_ADD is 1.
//
//      In a flat netlist the synthesis rebuilds any adder, however it is written, as a ripple
//      chain (about 9.5 ns for 32 bits in sky130 HD). keep_hierarchy makes it optimize this
//      module on its own, where much of the prefix tree survives (about 2 to 3 ns). With
//      FAST_ADD_SKY130 defined the tree is made of sky130 cells instead, which synthesis
//      leaves alone (about 1.2 ns); IADTM_1000 has that module, sky130_prefix_add.
//
//      a - b is a + ~b + 1; o_carry is then "a >= b", unsigned.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
(* keep_hierarchy *)
module alu_fast_add
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Width in bits, at most 64 (kogge_stone_add)
)  (//------------------------------------------//---------------------------------------
    input  wire [D-1:0] i_a,                    // Operand A
    input  wire [D-1:0] i_b,                    // Operand B
    input  wire         i_carry,                // Carry in
    output wire [D-1:0] o_sum,                  // i_a + i_b + i_carry
    output wire         o_carry                 // Carry out
);

`ifdef FAST_ADD_SKY130
    sky130_prefix_add #(.D(D)) u_sky130_prefix_add
    (   .i_a     ( i_a     ),
        .i_b     ( i_b     ),
        .i_carry ( i_carry ),
        .o_sum   ( o_sum   ),
        .o_carry ( o_carry ));
`else
    kogge_stone_add #(.D(D)) u_kogge_stone_add
    (   .a  ( i_a     ),
        .b  ( i_b     ),
        .ci ( i_carry ),
        .c  ( o_sum   ),
        .co ( o_carry ));
`endif

`ifndef SYNTHESIS
    // synthesis translate_off
    // Every sum of every simulation is checked. Quartus 18 cannot parse a final assertion and
    // does not define SYNTHESIS, so it skips this between the translate pragmas.
    wire [D:0] w_check = {1'b0, i_a} + {1'b0, i_b} + {{D{1'b0}}, i_carry};
    always_comb
        if (!$isunknown(w_check))
            assert final ({o_carry, o_sum} == w_check)
            else $error("alu_fast_add: %h + %h + %b gave %b_%h", i_a, i_b, i_carry, o_carry, o_sum);
    // synthesis translate_on
`endif

endmodule : alu_fast_add
`default_nettype wire
