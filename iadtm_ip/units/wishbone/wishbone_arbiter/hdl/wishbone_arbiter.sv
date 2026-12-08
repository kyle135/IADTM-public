//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        wishbone_arbiter.sv
//  Module:      wishbone_arbiter (deprecated; was `arbiter`)
//  Description:
//      Compatibility wrapper for the original `arbiter` module and its port names. The
//      logic lives in wishbone_address_decoder; new code should instantiate that module.
//---------------------------------------------------------------------------------------
`default_nettype none
module wishbone_arbiter
(   //------------------------------------------//---------------------------------------
    // Legacy ports                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0] memoryAddress_i,        // Wishbone address
    output wire  [ 1:0] chipEnable_o            // Bank chip enable
);

    wishbone_address_decoder u_decoder
    (   .i_adr     ( memoryAddress_i ),
        .o_chip_en ( chipEnable_o    ));

endmodule : wishbone_arbiter
`default_nettype wire
