//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_move_unit.sv
//  Module:      mot_68000_move_unit
//  Description:
//      Combinational data-movement datapath for MOVE/MOVEA/MOVEQ and SWAP. MOVE/MOVEQ
//      set CCR N/Z from the size-qualified result, clear V and C, and leave X
//      unaffected (MOVEA touches no flags at all -- the control unit simply does not
//      apply o_wr_ccr for it). SWAP exchanges a register's upper and lower 16-bit
//      halves and sets N/Z/clears-V/C from the 32-bit swapped result. Byte/word results
//      are evaluated from the low 8/16 bits of i_data; a byte/word destination register
//      write updates only that low field (the write-enable/merge behaviour lives in the
//      register file's caller, not here). Purely combinational: it performs no bus or
//      register-file access itself.
//
//  Date:        2026-09-01
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_move_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Register width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_data,                 // Source value (already fetched/selected)
    input  wire  [  1:0] i_size,                 // 00=byte, 01=word, 10=long
    //------------------------------------------//---------------------------------------
    // Outputs -- MOVE/MOVEQ CCR (N/Z from result, V/C cleared, X unaffected) //
    //------------------------------------------//---------------------------------------
    output logic          o_n,                   // Result MSB at the given size
    output logic          o_z,                   // Result is all-zero at the given size
    output logic          o_v,                   // Always 0
    output logic          o_c,                   // Always 0
    //------------------------------------------//---------------------------------------
    // Outputs -- SWAP                          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_swap_result           // {i_data[15:0], i_data[31:16]}
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_n = (i_size == 2'b00) ? i_data[7]
               : (i_size == 2'b01) ? i_data[15]
                                    : i_data[31];

    assign o_z = (i_size == 2'b00) ? (i_data[7:0]  == 8'h00)
               : (i_size == 2'b01) ? (i_data[15:0] == 16'h0000)
                                    : (i_data == '0);

    assign o_v = 1'b0;
    assign o_c = 1'b0;

    assign o_swap_result = {i_data[15:0], i_data[31:16]};

endmodule : mot_68000_move_unit
`default_nettype wire
