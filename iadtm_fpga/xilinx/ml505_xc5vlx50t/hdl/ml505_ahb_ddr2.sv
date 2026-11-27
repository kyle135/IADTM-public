//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_ahb_ddr2.sv
//  Module:      ml505_ahb_ddr2
//  Description:
//      AHB-Lite slave that passes one CPU transfer at a time to ml505_ddr2_controller
//      in the DDR2 clock domain. The AHB side (i_clk) takes the address phase, holds
//      HREADYOUT low through the data phase, and hands the request over with a
//      toggle that the DDR2 side (clk0) synchronizes. The controller answers with an
//      acknowledge pulse, sent back as a toggle the same way. The request fields
//      and the read data stay still while the toggles cross, so they need no
//      synchronizers of their own. The two clocks share an oscillator but have no
//      fixed phase, so the UCF ignores timing between them.
//
//      A transfer takes about 22 DDR2 clocks for the access plus four or five CPU
//      clocks for the two crossings.
//
//  Date:        2026-11-26
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_ahb_ddr2
(   //------------------------------------------//---------------------------------------
    // AHB-Lite slave (i_clk)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // System clock
    input  wire            i_rst_n,             // Active-low reset
    input  wire            HSEL,                // Slave select
    input  wire            HWRITE,              // 1 = write
    input  wire [1:0]      HTRANS,              // Transfer type
    input  wire [2:0]      HSIZE,               // 0 byte, 1 halfword, 2 word
    input  wire [27:0]     HADDR,               // DDR2 byte address
    input  wire [31:0]     HWDATA,              // Write data (data phase)
    input  wire            HREADY,              // Bus HREADY (address phase accepted)
    output wire [31:0]     HRDATA,              // Read data
    output wire            HREADYOUT,           // Low while this slave's data phase waits
    //------------------------------------------//---------------------------------------
    // Controller port (clk0)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            clk0,                // DDR2 clock
    input  wire            i_rst0_n,            // DDR2-side active-low reset
    output reg             o_req,               // One-cycle pulse: a request is ready
    output wire            o_write,             // 1 = write
    output wire [27:0]     o_addr,              // Byte address
    output wire [31:0]     o_wdata,             // Write data
    output wire [3:0]      o_be,                // Byte enables
    input  wire            i_ack,               // One-cycle pulse: the request finished
    input  wire [31:0]     i_rdata              // Read data, held after i_ack
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg         r_dphase;                       // In this slave's data phase
    reg         r_wait;                         // Request sent, waiting for the acknowledge
    reg         r_done;                         // Acknowledged: complete the data phase
    reg         r_write;                        // Transfer: write
    reg  [27:0] r_addr;                         // Transfer: address
    reg  [2:0]  r_size;                         // Transfer: size
    reg  [31:0] r_wdata;                        // Transfer: write data
    reg  [3:0]  r_be;                           // Transfer: byte enables
    reg  [31:0] r_rdata;                        // Read data
    reg         r_req_tog;                      // Request toggle (i_clk)
    reg  [2:0]  r_ack_sync;                     // Acknowledge toggle synchronizer (i_clk)
    reg  [2:0]  r_req_sync;                     // Request toggle synchronizer (clk0)
    reg         r_ack_tog;                      // Acknowledge toggle (clk0)
    wire [3:0]  w_be;                           // Byte enables from size and address

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign HREADYOUT = ~r_dphase | r_done;
    assign HRDATA    = r_rdata;

    assign w_be = (r_size == 3'd0) ? (4'b0001 << r_addr[1:0]) :
                  (r_size == 3'd1) ? (r_addr[1] ? 4'b1100 : 4'b0011) : 4'b1111;

    assign o_write = r_write;
    assign o_addr  = r_addr;
    assign o_wdata = r_wdata;
    assign o_be    = r_be;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_dphase   <= 1'b0;
            r_wait     <= 1'b0;
            r_done     <= 1'b0;
            r_write    <= 1'b0;
            r_addr     <= 28'd0;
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
                r_rdata <= i_rdata;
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

endmodule : ml505_ahb_ddr2
`default_nettype wire
