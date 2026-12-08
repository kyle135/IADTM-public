//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_movem_unit.sv
//  Module:      mot_68000_movem_unit
//  Description:
//      MOVEM register-list mask decoder. The 16-bit mask extension word is scanned one
//      bit position per cycle by a future sequencer (i_step, 0-15); this module reports
//      whether that bit is set and which architectural register it names. Bit-to-
//      register order depends on the addressing mode: for every mode except
//      predecrement, bit 0-7 name D0-D7 and bit 8-15 name A0-A7 (low-to-high transfer
//      order matches the datasheet's D0->D7,A0->A7 sequence); for predecrement
//      (-(An), memory-to-register direction is illegal there so this is always a
//      register-to-memory store), the datasheet reverses both which bit names which
//      register and the transfer order, so bit 0-7 name A7-A0 and bit 8-15 name
//      D7-D0. Purely combinational: it does not iterate i_step itself or perform the
//      register file / memory access (Gate 9's sequencer drives both).
//
//  Date:        2026-09-01
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_movem_unit
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 15:0] i_mask,                 // Register-list mask extension word
    input  wire          i_predec,               // 1 if the EA mode is -(An)
    input  wire  [  3:0] i_step,                 // Which mask bit to decode this cycle (0-15)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_active,              // i_mask[i_step] is set: this register transfers
    output logic          o_is_a,                // Selected register is An (0=Dn)
    output logic [  2:0] o_reg_num                // Selected register number
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_active = i_mask[i_step];

    // Non-predecrement: step 0-7 -> D0-D7, step 8-15 -> A0-A7.
    // Predecrement:     step 0-7 -> A7-A0, step 8-15 -> D7-D0 (datasheet-reversed).
    assign o_is_a    = i_predec ? ~i_step[3] : i_step[3];
    assign o_reg_num = i_predec ? ~i_step[2:0] : i_step[2:0];

endmodule : mot_68000_movem_unit
`default_nettype wire
