//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        wishbone_address_decoder.sv
//  Module:      wishbone_address_decoder
//  Description:
//      Two-bank Wishbone address decoder: decodes the high address nibble into a
//      two-bit chip enable. It is not a multi-master arbiter.
//
//          0x0000_0000 - 0x0FFF_FFFF   o_chip_en = 2'b01
//          0x8000_0000 - 0x8FFF_FFFF   o_chip_en = 2'b10
//          all other addresses         o_chip_en = 2'b00
//
//      This module was originally named `arbiter` (hdl/wishbone_arbiter.sv still provides
//      that name as a compatibility wrapper).
//---------------------------------------------------------------------------------------
`default_nettype none
module wishbone_address_decoder
(   //------------------------------------------//---------------------------------------
    // Decode                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0] i_adr,                  // Wishbone address
    output logic [ 1:0] o_chip_en               // Bank chip enable (2'b00 = no bank)
);

    always_comb begin : DECODE
        casez (i_adr)
            32'h0???????: o_chip_en = 2'b01;
            32'h8???????: o_chip_en = 2'b10;
            default     : o_chip_en = 2'b00;
        endcase
    end : DECODE

endmodule : wishbone_address_decoder
`default_nettype wire
