//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_ahb_ram.sv
//  Module:      gx75_ahb_ram
//  Description:
//      Block RAM shared by the CPU's instruction port (read only) and data port
//      (read/write, byte/halfword/word), both AHB-Lite on the same clock. With
//      WRITABLE = 0 it is a ROM on both ports (the boot ROM).
//
//      Reads happen on the edge that accepts the address phase, so read data is
//      ready in the data phase with no wait state (the ML505 boot-ROM timing).
//      A write is committed at the end of its data phase, when HWDATA is valid.
//      A data-port read accepted on that same edge cannot use the RAM port, so
//      it waits one cycle (HREADYOUT low) and reads then. The instruction port
//      never waits.
//
//      INIT_FILE ($readmemh, one 32-bit word per line) loads the contents at
//      configuration; leave it empty for an uninitialized RAM.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_ahb_ram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW        = 15,           // Word-address width (2^AW words)
    parameter integer WRITABLE  = 1,            // 0: read-only on both ports
    parameter         INIT_FILE = ""            // $readmemh image, or "" for none
)  (//------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        clk,                     // CPU clock
    input  wire        rst_n,                   // Active-low reset
    //------------------------------------------//---------------------------------------
    // Instruction port (AHB-Lite, read only)   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_HSEL,                  // Select
    input  wire [1:0]  i_HTRANS,                // Transfer type
    input  wire [31:0] i_HADDR,                 // Byte address
    output reg  [31:0] i_HRDATA,                // Read data (data phase)
    //------------------------------------------//---------------------------------------
    // Data port (AHB-Lite)                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        d_HSEL,                  // Select
    input  wire        d_HWRITE,                // 1 = write
    input  wire [1:0]  d_HTRANS,                // Transfer type
    input  wire [2:0]  d_HSIZE,                 // 0 byte, 1 halfword, 2 word
    input  wire [31:0] d_HADDR,                 // Byte address
    input  wire [31:0] d_HWDATA,                // Write data (data phase)
    input  wire        d_HREADY,                // Bus HREADY (address phase accepted)
    output reg  [31:0] d_HRDATA,                // Read data (data phase)
    output wire        d_HREADYOUT              // Low while a read waits for the port
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [3:0][7:0] r_ram [0:(1<<AW)-1];       // Bytes per word (byte-enable template)
    reg          r_dw;                          // Data phase: write (commits this cycle)
    reg          r_stall;                       // Data phase: read waiting for the port
    reg [AW-1:0] r_waddr, r_raddr;              // Write and stalled-read word addresses
    reg  [3:0]   r_be;                          // Write byte enables
    wire         w_accept = d_HREADY & d_HSEL & d_HTRANS[1];
    wire [AW-1:0] w_daddr = r_dw ? r_waddr : r_stall ? r_raddr : d_HADDR[AW+1:2];
    wire [3:0]   w_be     = (d_HSIZE == 3'd0) ? (4'b0001 << d_HADDR[1:0]) :
                            (d_HSIZE == 3'd1) ? (d_HADDR[1] ? 4'b1100 : 4'b0011) : 4'b1111;

    initial if (INIT_FILE != "") $readmemh(INIT_FILE, r_ram);

    assign d_HREADYOUT = ~r_stall;

    //-----------------------------------------------------------------------------------
    // RAM ports
    //-----------------------------------------------------------------------------------
    always @(posedge clk) begin                 // Data port
        if (WRITABLE && r_dw) begin
            if (r_be[0]) r_ram[r_waddr][0] <= d_HWDATA[ 7: 0];
            if (r_be[1]) r_ram[r_waddr][1] <= d_HWDATA[15: 8];
            if (r_be[2]) r_ram[r_waddr][2] <= d_HWDATA[23:16];
            if (r_be[3]) r_ram[r_waddr][3] <= d_HWDATA[31:24];
        end
        d_HRDATA <= r_ram[w_daddr];
    end

    always @(posedge clk)                       // Instruction port
        i_HRDATA <= r_ram[i_HADDR[AW+1:2]];

    //-----------------------------------------------------------------------------------
    // Data-port control
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_dw    <= 1'b0;
            r_stall <= 1'b0;
            r_waddr <= '0;
            r_raddr <= '0;
            r_be    <= 4'd0;
        end
        else begin
            r_dw    <= 1'b0;
            r_stall <= 1'b0;
            if (w_accept) begin
                if (d_HWRITE) begin
                    r_dw    <= 1'b1;
                    r_waddr <= d_HADDR[AW+1:2];
                    r_be    <= w_be;
                end
                else begin
                    r_raddr <= d_HADDR[AW+1:2];
                    r_stall <= r_dw;            // The port is busy with a write
                end
            end
        end
    end

    wire w_unused = &{1'b0, i_HSEL, i_HTRANS};

endmodule : gx75_ahb_ram
`default_nettype wire
