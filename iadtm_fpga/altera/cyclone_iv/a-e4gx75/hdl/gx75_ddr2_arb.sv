//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_ddr2_arb.sv
//  Module:      gx75_ddr2_arb
//  Description:
//      Shares gx75_ddr2_controller's bus port between the CPU (gx75_ahb_ddr2:
//      request pulse, fields held until the acknowledge) and the host's BAR2
//      window (gx75_ddr2_port: show-ahead FIFO). One access is in flight at a
//      time. A grant is chosen while nothing is in flight (CPU first), stays
//      until the controller finishes that access, and routes the answer back.
//      The bus request is withdrawn while an access is in flight, so the
//      controller cannot take a second request from a stale grant.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_ddr2_arb
(   input  wire        clk0,                    // DDR2 clock
    input  wire        i_rst_n,                 // Active-low reset
    //------------------------------------------//---------------------------------------
    // CPU (gx75_ahb_ddr2)                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_cpu_req,               // Pulse: request (fields held)
    input  wire        i_cpu_write,
    input  wire [29:0] i_cpu_addr,
    input  wire [63:0] i_cpu_wdata,
    input  wire [7:0]  i_cpu_be,
    output reg         o_cpu_ack,               // Pulse: finished
    output reg  [63:0] o_cpu_rdata,             // Read beat, held
    //------------------------------------------//---------------------------------------
    // Host window (gx75_ddr2_port)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_host_valid,            // FIFO not empty (show-ahead)
    input  wire        i_host_write,
    input  wire [29:0] i_host_addr,
    input  wire [63:0] i_host_wdata,
    input  wire [7:0]  i_host_be,
    output wire        o_host_pop,              // FIFO read
    output wire        o_host_rvalid,           // Read data valid
    //------------------------------------------//---------------------------------------
    // Controller bus port                      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_bus_valid,
    output wire        o_bus_write,
    output wire [29:0] o_bus_addr,
    output wire [63:0] o_bus_wdata,
    output wire [7:0]  o_bus_be,
    input  wire        i_bus_pop,               // Controller took the request
    input  wire        i_bus_done,              // Controller finished it
    input  wire        i_bus_rvalid,            // Read data valid (with i_bus_done)
    input  wire [63:0] i_bus_rdata
);

    localparam [1:0] G_NONE = 2'd0, G_CPU = 2'd1, G_HOST = 2'd2;

    reg [1:0] r_grant;
    reg       r_inflight;
    reg       r_cpu_pend;
    wire      w_cpu  = (r_grant == G_CPU);

    assign o_bus_valid   = ~r_inflight & (w_cpu | ((r_grant == G_HOST) & i_host_valid));
    assign o_bus_write   = w_cpu ? i_cpu_write : i_host_write;
    assign o_bus_addr    = w_cpu ? i_cpu_addr  : i_host_addr;
    assign o_bus_wdata   = w_cpu ? i_cpu_wdata : i_host_wdata;
    assign o_bus_be      = w_cpu ? i_cpu_be    : i_host_be;
    assign o_host_pop    = i_bus_pop    & (r_grant == G_HOST);
    assign o_host_rvalid = i_bus_rvalid & (r_grant == G_HOST);

    always @(posedge clk0 or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_grant     <= G_NONE;
            r_inflight  <= 1'b0;
            r_cpu_pend  <= 1'b0;
            o_cpu_ack   <= 1'b0;
            o_cpu_rdata <= 64'd0;
        end
        else begin
            o_cpu_ack <= 1'b0;
            if (i_cpu_req)
                r_cpu_pend <= 1'b1;
            if (i_bus_pop) begin
                r_inflight <= 1'b1;
                if (w_cpu) r_cpu_pend <= 1'b0;
            end
            if (i_bus_done) begin
                r_inflight <= 1'b0;
                r_grant    <= G_NONE;
                if (w_cpu) begin
                    o_cpu_ack   <= 1'b1;
                    o_cpu_rdata <= i_bus_rdata;
                end
            end
            else if ((r_grant == G_NONE) && !r_inflight)
                r_grant <= r_cpu_pend ? G_CPU : i_host_valid ? G_HOST : G_NONE;
        end
    end

endmodule : gx75_ddr2_arb
`default_nettype wire
