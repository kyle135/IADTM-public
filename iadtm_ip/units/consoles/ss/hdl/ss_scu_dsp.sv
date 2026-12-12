//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_scu_dsp.sv
//  Module:      ss_scu_dsp
//  Description:
//      SCU DSP: the fixed-point geometry DSP inside the SCU, with its 256-word program
//      RAM, four 64-word data RAMs and its own DMA. The SCU reaches it through its four
//      registers (program control, program RAM data, data RAM address, data RAM data:
//      SCU offsets 0x80-0x8C, i_reg_adr = offset[3:2]).
//
//      Gate 0: the port list; registers read 0. The DSP is Gate 4.
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scu_dsp
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // System clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Register port from the SCU               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_reg_req,            // Cycle request
    input  wire  [1:0]    i_reg_adr,            // Register: PPAF, PPD, PDA, PDD
    input  wire           i_reg_we,             // Write
    input  wire  [31:0]   i_reg_wdat,           // Write data
    output logic          o_reg_ready,          // Cycle done
    output logic [31:0]   o_reg_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // DSP DMA, through the SCU                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_dma_req,            // Cycle request
    output logic [26:0]   o_dma_adr,            // Byte address
    output logic          o_dma_we,             // Write
    output logic [31:0]   o_dma_wdat,           // Write data
    input  wire           i_dma_ready,          // Cycle done
    input  wire  [31:0]   i_dma_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_end_irq             // Program end (DSP end interrupt)
);
    assign o_reg_ready = i_reg_req;
    assign o_reg_rdat  = '0;
    assign o_dma_req   = 1'b0;
    assign o_dma_adr   = '0;
    assign o_dma_we    = 1'b0;
    assign o_dma_wdat  = '0;
    assign o_end_irq   = 1'b0;

    wire unused = &{1'b0, i_clk, i_ce, i_rst_n, i_reg_adr, i_reg_we, i_reg_wdat,
                    i_dma_ready, i_dma_rdat};
endmodule
`default_nettype wire
