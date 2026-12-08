//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axis_to_fifo.sv
//  Module:      axis_to_fifo
//  Description: AXI-Stream to FIFO interface. Accepts AXI-Stream beats and writes them to
//               a FIFO write port through a one-entry holding register, so a word is
//               never dropped when the FIFO fills: the word waits in the register and
//               `axis_tready` drops until it has been written.
//
//               Optional sidebands (all off by default, interface unchanged):
//                 USE_TLAST - axis_tlast is carried to fifo_wlast
//                 USE_TKEEP - axis_tkeep is carried to fifo_wkeep
//                 USE_TID   - axis_tid   is carried to fifo_wid
//               The sideband bits are valid together with fifo_wdata whenever
//               fifo_wena is high. A disabled sideband ignores its input and its output
//               is constant: fifo_wlast = 0, fifo_wkeep = all ones, fifo_wid = 0.
//  Date:        2025-07-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axis_to_fifo
#(  //---------------------------------------//------------------------------------------
    // Parameters                            // Descriptions
    //---------------------------------------//------------------------------------------
    parameter integer     AXD       = 64,    // Read/Write Data bus width in bits
    parameter integer     USE_TLAST = 0,     // 1 = carry TLAST to the FIFO write side
    parameter integer     USE_TKEEP = 0,     // 1 = carry TKEEP to the FIFO write side
    parameter integer     USE_TID   = 0,     // 1 = carry TID to the FIFO write side
    parameter integer     IDW       = 1      // TID width in bits
)  (//---------------------------------------//------------------------------------------
    // Global Signals                        // Descriptions
    //---------------------------------------//------------------------------------------
    input  wire           axis_clk,          // AXI Stream clock
    input  wire           axis_rst_n,        // AXI Stream reset (active low)
    //---------------------------------------//------------------------------------------
    // AXI-Stream data                       // Direction, size and descriptions
    //---------------------------------------//------------------------------------------
    output wire           axis_tready,       // AXI Stream ready signal
    input  wire           axis_tvalid,       // AXI Stream valid signal
    input  wire [AXD-1:0] axis_tdata,        // AXI Stream data input
    input  wire           axis_tlast,        // AXI Stream last beat of a packet (USE_TLAST)
    input  wire [AXD/8-1:0] axis_tkeep,      // AXI Stream byte qualifiers (USE_TKEEP)
    input  wire [IDW-1:0] axis_tid,          // AXI Stream stream identifier (USE_TID)
    //---------------------------------------//------------------------------------------
    // FIFO Interface                        // Direction, size and descriptions
    //---------------------------------------//------------------------------------------
    output wire [AXD-1:0] fifo_wdata,        // FIFO data input
    output wire           fifo_wlast,        // FIFO sideband: TLAST of this word
    output wire [AXD/8-1:0] fifo_wkeep,      // FIFO sideband: TKEEP of this word
    output wire [IDW-1:0] fifo_wid,          // FIFO sideband: TID of this word
    output wire           fifo_wena,         // FIFO write enable signal
    input  wire           fifo_full          // FIFO full signal
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer KW = AXD / 8;         // TKEEP width

    //-----------------------------------------------------------------------------------
    // Internal signals and registers
    //-----------------------------------------------------------------------------------
    reg             r_valid;                 // Holding register contains a word
    reg [AXD-1:0]   r_data;                  // Held word
    reg             r_last;                  // Held TLAST
    reg [KW-1:0]    r_keep;                  // Held TKEEP
    reg [IDW-1:0]   r_id;                    // Held TID

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // The held word is written whenever the FIFO has room; a new beat is accepted when the
    // register is empty or is being written in this same clock.
    assign fifo_wena   = r_valid & ~fifo_full;
    assign axis_tready = ~r_valid | ~fifo_full;
    assign fifo_wdata  = r_data;
    assign fifo_wlast  = (USE_TLAST != 0) ? r_last : 1'b0;
    assign fifo_wkeep  = (USE_TKEEP != 0) ? r_keep : {KW{1'b1}};
    assign fifo_wid    = (USE_TID   != 0) ? r_id   : {IDW{1'b0}};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge axis_clk or negedge axis_rst_n) begin
        if (~axis_rst_n) begin
            r_valid <= 1'b0;
        end
        else if (axis_tready) begin
            r_valid <= axis_tvalid;
        end
    end

    always @(posedge axis_clk) begin
        if (axis_tready & axis_tvalid) begin
            r_data <= axis_tdata;
            r_last <= axis_tlast;
            r_keep <= axis_tkeep;
            r_id   <= axis_tid;
        end
    end

endmodule : axis_to_fifo
`default_nettype wire
