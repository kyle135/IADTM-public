//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_fit.sv
//  Module:      sprite_engine_fit
//  Description:
//      The sprite engine between registers, on four pins, for a timing build only
//      (sprite_engine_project.tcl). It is no board demo: that is step 9 of the
//      specification.
//
//      The engine has more ports than the ZedBoard's part has pins. Its inputs come from one
//      long shift register here, and its outputs go into registers whose parity is the only
//      output. So each port has a register on its other side, all paths are timed register to
//      register, and the tools can take nothing away as unused. What a port's path would need
//      beyond that register, in an AXI interconnect say, is not in the numbers.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_fit
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low reset, synchronised here
    input  wire            i_ser,               // Fills the engine's inputs, bit by bit
    output logic           o_ser                // Parity of the engine's outputs
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int NI = 163;                    // Bits of the engine's inputs, less clock and reset
    localparam int NO = 105;                    // Bits of its outputs
    localparam int NG = (NO + 5) / 6;           // Groups of six of those

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_rst_n;       // Reset, synchronised
    (* shreg_extract = "no" *) logic [NI-1:0] r_in;     // The engine's inputs
    logic [NO-1:0]      r_out;                  // The engine's outputs
    logic [NG-1:0]      r_parity;               // Parity of each group

    // Wire / connectivity signals
    wire  [NO-1:0]      w_out;                  // The engine's outputs
    wire  [NG*6-1:0]    w_padded;               // The same in whole groups

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_padded = (NG*6)'(r_out);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : AROUND
        r_rst_n  <= {r_rst_n[0], i_rst_n};
        r_in     <= {r_in[NI-2:0], i_ser};
        r_out    <= w_out;
        for (int i = 0; i < NG; i++)
            r_parity[i] <= ^w_padded[i*6 +: 6];
        o_ser    <= ^r_parity;
    end : AROUND

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sprite_engine
    u_sprite_engine                                //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( r_rst_n[1]        ), // [I][1]    Reset active-low
        .i_psel             ( r_in[0]           ), // [I][1]    APB
        .i_penable          ( r_in[1]           ), // [I][1]
        .i_pwrite           ( r_in[2]           ), // [I][1]
        .i_paddr            ( r_in[14:3]        ), // [I][12]
        .i_pwdata           ( r_in[46:15]       ), // [I][32]
        .i_pstrb            ( r_in[50:47]       ), // [I][4]
        .o_pready           ( w_out[0]          ), // [O][1]
        .o_prdata           ( w_out[32:1]       ), // [O][32]
        .o_pslverr          ( w_out[33]         ), // [O][1]
        .o_irq              ( w_out[34]         ), // [O][1]    Interrupt
        .o_araddr           ( w_out[66:35]      ), // [O][32]   AXI
        .o_arlen            ( w_out[70:67]      ), // [O][4]
        .o_arsize           ( w_out[73:71]      ), // [O][3]
        .o_arburst          ( w_out[75:74]      ), // [O][2]
        .o_arvalid          ( w_out[76]         ), // [O][1]
        .i_arready          ( r_in[51]          ), // [I][1]
        .i_rdata            ( r_in[115:52]      ), // [I][64]
        .i_rresp            ( r_in[117:116]     ), // [I][2]
        .i_rlast            ( r_in[118]         ), // [I][1]
        .i_rvalid           ( r_in[119]         ), // [I][1]
        .o_rready           ( w_out[77]         ), // [O][1]
        .i_frame_go         ( r_in[120]         ), // [I][1]    Raster
        .i_line_go          ( r_in[121]         ), // [I][1]
        .i_line             ( r_in[132:122]     ), // [I][11]
        .i_bg_on            ( r_in[162]         ), // [I][1]    Incoming background
        .i_bg_valid         ( r_in[133]         ), // [I][1]
        .o_bg_ready         ( w_out[78]         ), // [O][1]
        .i_bg_rgb           ( r_in[157:134]     ), // [I][24]
        .i_bg_pri           ( r_in[160:158]     ), // [I][3]
        .o_pix_valid        ( w_out[79]         ), // [O][1]    Picture
        .i_pix_ready        ( r_in[161]         ), // [I][1]
        .o_pix_rgb          ( w_out[103:80]     ), // [O][24]
        .o_pix_last         ( w_out[104]        )); // [O][1]

endmodule : sprite_engine_fit
`default_nettype wire
