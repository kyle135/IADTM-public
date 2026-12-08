//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_bit_unit.sv
//  Module:      mot_68000_bit_unit
//  Description:
//      Combinational bit-manipulation datapath for Gate 6's BTST/BCHG/BCLR/BSET and the
//      read-modify-write TAS. Bit number is taken modulo 32 against a data-register-
//      direct destination (i_is_long) or modulo 8 against a byte memory destination,
//      per the datasheet; Z is set from the tested bit's original value (Z=1 if the bit
//      was 0) for BTST/BCHG/BCLR/BSET. TAS instead evaluates N/Z from the whole
//      original byte, unconditionally sets bit 7, and always clears V/C (X unaffected).
//      Purely combinational: it performs no register-file or bus access itself.
//
//  Date:        2026-09-01
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_bit_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Operand width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  2:0] i_op,                   // 000=BTST,001=BCHG,010=BCLR,011=BSET,
                                                  // 100=TAS (i_bitnum/i_is_long ignored)
    input  wire  [D-1:0] i_data,                 // Destination operand
    input  wire  [  4:0] i_bitnum,               // Bit number before modulo reduction
    input  wire          i_is_long,              // 1=Dn destination (mod 32), 0=byte memory (mod 8)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_result,               // Result (BTST/TAS-tested value passthrough
                                                  // for BTST; low byte only valid for TAS)
    output logic          o_n,                   // Negative flag (TAS only; else 0)
    output logic          o_z,                   // Zero flag (~tested bit, or TAS's byte test)
    output logic          o_v,                   // Overflow flag (always 0)
    output logic          o_c                     // Carry flag (always 0)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [4:0] c_bit_eff;                        // Bit index after modulo reduction
    logic       c_tested_bit;                      // Value of the selected bit before the op
    logic       c_new_bit;                         // Value of the selected bit after the op
    logic [D-1:0] c_bit_result;                    // i_data with the selected bit replaced
    logic [D-1:0] c_tas_result;                     // TAS: low byte with bit 7 forced set

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_bit_eff    = i_is_long ? i_bitnum : {2'b00, i_bitnum[2:0]};
    assign c_tested_bit = i_data[c_bit_eff];

    assign c_new_bit = (i_op == 3'b000) ? c_tested_bit    // BTST: unchanged
                     : (i_op == 3'b001) ? ~c_tested_bit    // BCHG: toggle
                     : (i_op == 3'b010) ? 1'b0              // BCLR: clear
                                         : 1'b1;             // BSET: set

    assign c_bit_result = (i_data & ~(D'(1) << c_bit_eff)) | (D'(c_new_bit) << c_bit_eff);
    assign c_tas_result = {{(D-8){1'b0}}, i_data[7:0] | 8'h80};

    always_comb begin : RESULT_MUX
        if (i_op == 3'b100) begin                 // TAS
            o_result = c_tas_result;
            o_n      = i_data[7];
            o_z      = (i_data[7:0] == 8'h00);
            o_v      = 1'b0;
            o_c      = 1'b0;
        end
        else begin
            o_result = c_bit_result;
            o_n      = 1'b0;                      // BTST/BCHG/BCLR/BSET never touch N
            o_z      = ~c_tested_bit;
            o_v      = 1'b0;
            o_c      = 1'b0;
        end
    end : RESULT_MUX

endmodule : mot_68000_bit_unit
`default_nettype wire
