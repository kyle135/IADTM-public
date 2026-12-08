//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_ahb_ddr2.sv
//  Module:      ml505_ahb_ddr2
//  Description:
//      AHB-Lite slave that passes one CPU transfer at a time to ml505_ddr2_controller
//      in the DDR2 clock domain. The AHB side (i_clk) takes the address phase, holds
//      HREADYOUT low through the data phase, and hands the request over with a toggle
//      that the DDR2 side (i_clk0) synchronizes. The controller answers with an
//      acknowledge pulse, sent back as a toggle the same way. The request fields and
//      the read data stay still while the toggles cross, so they need no synchronizers
//      of their own. The two clocks share an oscillator but have no fixed phase, so
//      the UCF ignores timing between them.
//
//      A transfer takes about 22 DDR2 clocks for the access plus four or five CPU
//      clocks for the two crossings.
//
//      Resets: i_rst_n is already synchronous to i_clk. i_rst0_n (the system reset
//      and the DDR2 PLL's lock) is not synchronous to i_clk0, so it goes through a
//      reset synchronizer first.
//
//  Date:        2026-11-26
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_ahb_ddr2
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low reset, synchronous to i_clk
    input  wire           i_clk0,               // DDR2 clock (150 MHz)
    input  wire           i_rst0_n,             // DDR2-side active-low reset (any timing)
    //------------------------------------------//---------------------------------------
    // AHB-Lite slave (i_clk)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_HSEL,               // Slave select
    input  wire           i_HWRITE,             // 1 = write
    input  wire [1:0]     i_HTRANS,             // Transfer type
    input  wire [2:0]     i_HSIZE,              // 0 byte, 1 halfword, 2 word
    input  wire [27:0]    i_HADDR,              // DDR2 byte address
    input  wire [31:0]    i_HWDATA,             // Write data (data phase)
    input  wire           i_HREADY,             // Bus HREADY (address phase accepted)
    output wire [31:0]    o_HRDATA,             // Read data
    output wire           o_HREADYOUT,          // Low while this slave's data phase waits
    //------------------------------------------//---------------------------------------
    // Controller port (i_clk0)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_req,                // One-cycle pulse: a request is ready
    output wire           o_wr,                 // 1 = write
    output wire [27:0]    o_adr,                // Byte address
    output wire [31:0]    o_wdata,              // Write data
    output wire [3:0]     o_be,                 // Byte enables
    input  wire           i_ack,                // One-cycle pulse: the request finished
    input  wire [31:0]    i_rdata               // Read data, held after i_ack
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] SIZE_BYTE = 3'd0;    // HSIZE encodings
    localparam logic [2:0] SIZE_HALF = 3'd1;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals: AHB side (i_clk)
    logic          r_dphase;                    // In this slave's data phase
    logic          r_wait;                      // Request sent, waiting for the acknowledge
    logic          r_done;                      // Acknowledged: complete the data phase
    logic          r_wr;                        // Transfer: write
    logic [27:0]   r_adr;                       // Transfer: address
    logic [2:0]    r_size;                      // Transfer: size
    logic [31:0]   r_wdata;                     // Transfer: write data
    logic [3:0]    r_be;                        // Transfer: byte enables
    logic [31:0]   r_rdata;                     // Read data
    logic          r_req_tog;                   // Request toggle
    logic [2:0]    r_ack_sync;                  // Acknowledge toggle synchronizer
    // Registered signals: controller side (i_clk0)
    logic [1:0]    r_rst0_sync;                 // i_rst0_n synchronizer
    logic [2:0]    r_req_sync;                  // Request toggle synchronizer
    logic          r_ack_tog;                   // Acknowledge toggle

    // Combinational signals
    logic [3:0]    c_be;                        // Byte enables from size and address
    logic          c_rst0_n;                    // Synchronized controller-side reset

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_HREADYOUT = ~r_dphase | r_done;
    assign o_HRDATA    = r_rdata;
    assign c_be        = (r_size == SIZE_BYTE) ? (4'b0001 << r_adr[1:0]) :
                         (r_size == SIZE_HALF) ? (r_adr[1] ? 4'b1100 : 4'b0011) : 4'b1111;
    assign c_rst0_n    = r_rst0_sync[1];
    assign o_wr        = r_wr;
    assign o_adr       = r_adr;
    assign o_wdata     = r_wdata;
    assign o_be        = r_be;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : AHB_SIDE
        if (!i_rst_n) begin
            r_dphase   <= 1'b0;
            r_wait     <= 1'b0;
            r_done     <= 1'b0;
            r_wr       <= 1'b0;
            r_adr      <= '0;
            r_size     <= '0;
            r_wdata    <= '0;
            r_be       <= '0;
            r_rdata    <= '0;
            r_req_tog  <= 1'b0;
            r_ack_sync <= '0;
        end
        else begin
            r_ack_sync <= {r_ack_sync[1:0], r_ack_tog};

            // First data-phase cycle: HWDATA is valid; send the request.
            if (r_dphase && !r_wait && !r_done) begin
                r_wdata   <= i_HWDATA;
                r_be      <= c_be;
                r_req_tog <= ~r_req_tog;
                r_wait    <= 1'b1;
            end

            if (r_wait && (r_ack_sync[2] != r_ack_sync[1])) begin
                r_wait  <= 1'b0;
                r_done  <= 1'b1;
                r_rdata <= i_rdata;
            end

            // A data phase ends, and an address phase is accepted, when HREADY is high.
            if (i_HREADY) begin
                r_done   <= 1'b0;
                r_dphase <= i_HSEL && i_HTRANS[1];
                if (i_HSEL && i_HTRANS[1]) begin
                    r_wr   <= i_HWRITE;
                    r_adr  <= i_HADDR;
                    r_size <= i_HSIZE;
                end
            end
        end
    end : AHB_SIDE

    // async reset: the reset synchronizer for the controller side (CODING_STANDARDS.md
    // §11): i_rst0_n includes the PLL lock and is not synchronous to i_clk0.
    always_ff @(posedge i_clk0 or negedge i_rst0_n) begin : RESET0_SYNC
        if (!i_rst0_n) r_rst0_sync <= 2'b00;
        else           r_rst0_sync <= {r_rst0_sync[0], 1'b1};
    end : RESET0_SYNC

    always_ff @(posedge i_clk0) begin : CONTROLLER_SIDE
        if (!c_rst0_n) begin
            r_req_sync <= '0;
            o_req      <= 1'b0;
            r_ack_tog  <= 1'b0;
        end
        else begin
            r_req_sync <= {r_req_sync[1:0], r_req_tog};
            o_req      <= r_req_sync[2] ^ r_req_sync[1];
            if (i_ack)
                r_ack_tog <= ~r_ack_tog;
        end
    end : CONTROLLER_SIDE
endmodule : ml505_ahb_ddr2
`default_nettype wire
