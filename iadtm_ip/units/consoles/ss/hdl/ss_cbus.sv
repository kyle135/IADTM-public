//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_cbus.sv
//  Module:      ss_cbus
//  Description:
//      C-bus arbiter: three masters (0 the SCU's DMA, 1 the master SH-2, 2 the slave
//      SH-2) share one device port. Every port in the Saturn core uses the same cycle:
//      the master raises req with adr/we/be/wdat and holds them until ready is high for
//      one clock; read data is valid in that clock.
//
//      Gate 0 arbitration: fixed priority 0 > 1 > 2, decided when the bus is idle; a
//      grant is held until its cycle's ready. The SH-2s' BREQ/BACK protocol and the SCU's
//      bus hold for DMA replace this at Gate 3.
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_cbus
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Masters (index 0 SCU DMA, 1 master, 2 slave)
    //------------------------------------------//---------------------------------------
    input  wire  [2:0]    i_m_req,              // Cycle requests
    input  wire  [26:0]   i_m_adr [3],          // Byte addresses
    input  wire  [2:0]    i_m_we,               // Write (1) or read (0)
    input  wire  [3:0]    i_m_be  [3],          // Byte enables, bit 3 = D31-D24
    input  wire  [31:0]   i_m_wdat[3],          // Write data
    output logic [2:0]    o_m_ready,            // Cycle done (one clock)
    output logic [31:0]   o_m_rdat,             // Read data, valid with o_m_ready
    //------------------------------------------//---------------------------------------
    // Device side
    //------------------------------------------//---------------------------------------
    output logic          o_req,                // Cycle request
    output logic [26:0]   o_adr,                // Byte address
    output logic          o_we,                 // Write
    output logic [3:0]    o_be,                 // Byte enables
    output logic [31:0]   o_wdat,               // Write data
    output logic [1:0]    o_owner,              // Master holding the bus
    input  wire           i_ready,              // Cycle done
    input  wire  [31:0]   i_rdat                // Read data
);
    logic       busy;
    logic [1:0] owner;
    logic [1:0] pick;

    always_comb begin
        if      (i_m_req[0]) pick = 2'd0;
        else if (i_m_req[1]) pick = 2'd1;
        else                 pick = 2'd2;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            busy  <= 1'b0;
            owner <= 2'd1;
        end else if (!busy) begin
            if (|i_m_req) begin
                busy  <= 1'b1;
                owner <= pick;
            end
        end else if (i_ready) begin
            busy  <= 1'b0;
        end
    end

    assign o_req    = busy && i_m_req[owner];
    assign o_adr    = i_m_adr [owner];
    assign o_we     = i_m_we  [owner];
    assign o_be     = i_m_be  [owner];
    assign o_wdat   = i_m_wdat[owner];
    assign o_owner  = owner;
    assign o_m_rdat = i_rdat;

    always_comb begin
        o_m_ready        = '0;
        o_m_ready[owner] = busy && i_ready;
    end
endmodule
`default_nettype wire
