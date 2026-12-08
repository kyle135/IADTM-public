//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_ahb_ddr2.sv
//  Module:      gx75_ahb_ddr2
//  Description:
//      AHB-Lite slave that passes one CPU transfer at a time to the DDR2 side
//      (gx75_ddr2_arb, then gx75_ddr2_controller's bus port). Adapted from the
//      ML505's ml505_ahb_ddr2: the AHB side takes the address phase, holds
//      HREADYOUT low through the data phase, and hands the request over with a
//      toggle that the DDR2 side synchronizes; the answer comes back as a toggle
//      the same way. The request fields and the read data stay still while the
//      toggles cross, so they need no synchronizers of their own.
//
//      The DDR2 side works in 64-bit beats: a 32-bit transfer becomes one beat
//      with the word in both halves and byte enables on the half that addr[2]
//      selects; read data comes back from that half.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_ahb_ddr2
(   //------------------------------------------//---------------------------------------
    // AHB-Lite slave (i_clk)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // CPU clock
    input  wire            i_rst_n,             // Active-low reset
    input  wire            HSEL,                // Slave select
    input  wire            HWRITE,              // 1 = write
    input  wire [1:0]      HTRANS,              // Transfer type
    input  wire [2:0]      HSIZE,               // 0 byte, 1 halfword, 2 word
    input  wire [29:0]     HADDR,               // DDR2 byte address (1 GiB map)
    input  wire [31:0]     HWDATA,              // Write data (data phase)
    input  wire            HREADY,              // Bus HREADY (address phase accepted)
    output wire [31:0]     HRDATA,              // Read data
    output wire            HREADYOUT,           // Low while this slave's data phase waits
    //------------------------------------------//---------------------------------------
    // DDR2 side (clk0)                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            clk0,                // DDR2 clock
    input  wire            i_rst0_n,            // DDR2-side active-low reset
    output reg             o_req,               // One-cycle pulse: a request is ready
    output wire            o_write,             // 1 = write
    output wire [29:0]     o_addr,              // Byte address
    output wire [63:0]     o_wdata,             // Write beat
    output wire [7:0]      o_be,                // Byte enables of the beat
    input  wire            i_ack,               // One-cycle pulse: the request finished
    input  wire [63:0]     i_rdata              // Read beat, held after i_ack
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg         r_dphase, r_wait, r_done;
    reg         r_write;
    reg  [29:0] r_addr;
    reg  [2:0]  r_size;
    reg  [31:0] r_wdata;
    reg  [3:0]  r_be;
    reg  [31:0] r_rdata;
    reg         r_req_tog;
    reg  [2:0]  r_ack_sync;
    reg  [2:0]  r_req_sync;
    reg         r_ack_tog;
    wire [3:0]  w_be = (r_size == 3'd0) ? (4'b0001 << r_addr[1:0]) :
                       (r_size == 3'd1) ? (r_addr[1] ? 4'b1100 : 4'b0011) : 4'b1111;

    assign HREADYOUT = ~r_dphase | r_done;
    assign HRDATA    = r_rdata;
    assign o_write   = r_write;
    assign o_addr    = r_addr;
    assign o_wdata   = {r_wdata, r_wdata};
    assign o_be      = r_addr[2] ? {r_be, 4'b0000} : {4'b0000, r_be};

    //-----------------------------------------------------------------------------------
    // AHB side
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_dphase   <= 1'b0;
            r_wait     <= 1'b0;
            r_done     <= 1'b0;
            r_write    <= 1'b0;
            r_addr     <= 30'd0;
            r_size     <= 3'd0;
            r_wdata    <= 32'd0;
            r_be       <= 4'd0;
            r_rdata    <= 32'd0;
            r_req_tog  <= 1'b0;
            r_ack_sync <= 3'd0;
        end
        else begin
            r_ack_sync <= {r_ack_sync[1:0], r_ack_tog};
            // First data-phase cycle: HWDATA is valid; send the request.
            if (r_dphase && !r_wait && !r_done) begin
                r_wdata   <= HWDATA;
                r_be      <= w_be;
                r_req_tog <= ~r_req_tog;
                r_wait    <= 1'b1;
            end
            if (r_wait && (r_ack_sync[2] != r_ack_sync[1])) begin
                r_wait  <= 1'b0;
                r_done  <= 1'b1;
                r_rdata <= r_addr[2] ? i_rdata[63:32] : i_rdata[31:0];
            end
            // A data phase ends, and an address phase is accepted, when HREADY is high.
            if (HREADY) begin
                r_done   <= 1'b0;
                r_dphase <= HSEL && HTRANS[1];
                if (HSEL && HTRANS[1]) begin
                    r_write <= HWRITE;
                    r_addr  <= HADDR;
                    r_size  <= HSIZE;
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // DDR2 side
    //-----------------------------------------------------------------------------------
    always @(posedge clk0 or negedge i_rst0_n) begin
        if (!i_rst0_n) begin
            r_req_sync <= 3'd0;
            o_req      <= 1'b0;
            r_ack_tog  <= 1'b0;
        end
        else begin
            r_req_sync <= {r_req_sync[1:0], r_req_tog};
            o_req      <= r_req_sync[2] ^ r_req_sync[1];
            if (i_ack)
                r_ack_tog <= ~r_ack_tog;
        end
    end

endmodule : gx75_ahb_ddr2
`default_nettype wire
