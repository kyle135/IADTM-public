//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sdram_ram_adapter.sv
//  Module:      sdram_ram_adapter
//  Target:      rzrd Altera Cyclone IV E starter board V3.0 (EP4CE6E22C8)
//
//  Description:
//      Flat, byte-addressable RAM port on top of the single-request
//      sdram_hy57v641620_controller. Presents the SDRAM to the 8-bit MOS 6502
//      bus as ordinary wait-stated memory so the contiguous user RAM EhBASIC
//      expects ($0300..$BFFF) can live off-chip.
//
//      Byte <-> word mapping:
//        - SDRAM is x16, so one 16-bit word = two CPU bytes.
//        - word address = CPU byte address >> 1 (i_adr[15:1]).
//        - i_adr[0] selects the lane: 0 = low byte (DQ[7:0]), 1 = high byte (DQ[15:8]).
//        - Reads fetch the whole word; the selected lane is muxed back to the CPU.
//        - Byte writes drive both lanes with the byte replicated and use the
//          controller's per-lane strobe (LDQM/UDQM) so the companion byte is
//          left undisturbed (no read-modify-write needed).
//
//      Handshake:
//        - On a CPU access to the SDRAM window the CPU is stalled (o_ready low)
//          while one command is issued. o_cmd_valid is held until o_rsp_valid so
//          an auto-refresh that steals the controller's idle slot only lengthens
//          the stall - it never drops or duplicates the command.
//        - o_ready is asserted for exactly one cycle when the response arrives,
//          releasing the CPU; the captured read byte is valid in that same cycle.
//        - mos_6502 masks its write strobe while i_ready_n stalls it, so i_rd_wr_n
//          reads 1 for every stalled cycle, writes included. The direction is
//          only valid in the release cycle. Every access therefore starts as a
//          read; if the CPU turns out to be writing in the release cycle, the
//          adapter latches the byte and posts the write while the CPU moves on.
//          The next SDRAM access stalls until that write completes. The extra
//          read is harmless on SDRAM.
//        - Before SDRAM init completes the controller withholds o_cmd_ready, so an
//          early access simply stalls the CPU until the RAM is ready - no special
//          boot gating is required.
//
//  Date:        2026-06-19
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sdram_ram_adapter
(   //------------------------------------------//---------------------------------------
    // Clocks and reset                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                   // CPU / SDRAM controller clock (same domain)
    input  wire        i_rst_n,                  // Active-low reset
    //------------------------------------------//---------------------------------------
    // 6502 bus side                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_sel,                   // High when the CPU access targets the SDRAM window
    input  wire        i_rd_wr_n,               // 1 = read, 0 = write (valid only while o_ready is high)
    input  wire [15:0] i_adr,                   // CPU byte address (held stable while stalled)
    input  wire [ 7:0] i_wdata,                 // CPU write data
    output wire [ 7:0] o_rdata,                 // Read data to CPU (valid in the o_ready cycle)
    output wire        o_ready,                 // 1 = access complete this cycle (release the stall)
    //------------------------------------------//---------------------------------------
    // SDRAM controller command/response side   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_cmd_valid,             // Command valid (held until i_rsp_valid)
    output wire        o_cmd_write,             // 1 = write, 0 = read
    output wire [23:0] o_cmd_addr,              // 16-bit-word address
    output wire [15:0] o_cmd_wdata,             // Write data (byte replicated across both lanes)
    output wire [ 1:0] o_cmd_wstrb,             // Per-lane write strobe {high lane, low lane}
    input  wire        i_rsp_valid,             // Single-cycle completion pulse (read or write)
    input  wire [15:0] i_rsp_rdata              // Read data word (valid with i_rsp_valid)
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {
        S_IDLE = 2'd0,  // Wait for a CPU access to the SDRAM window
        S_REQ  = 2'd1,  // Command issued; wait for the controller response
        S_DONE = 2'd2   // Release the CPU for exactly one cycle; sample its direction
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t      r_state;                       // Adapter FSM state
    logic [15:0] r_adr;                         // Latched byte address (bit 0 selects the lane)
    logic        r_write;                       // Command in flight is a posted write
    logic [ 7:0] r_wdata;                       // Latched write byte
    logic [ 7:0] r_rdata;                       // Captured read byte to present to the CPU

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_cmd_valid = (r_state == S_REQ);
    assign o_cmd_write = r_write;
    assign o_cmd_addr  = {9'd0, r_adr[15:1]};   // byte address >> 1 -> word address
    assign o_cmd_wdata = {r_wdata, r_wdata};    // replicate byte across both lanes
    assign o_cmd_wstrb = r_adr[0] ? 2'b10       // odd  byte -> upper lane (UDQM)
                                  : 2'b01;       // even byte -> lower lane (LDQM)
    assign o_rdata     = r_rdata;
    assign o_ready     = (r_state == S_DONE);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : ADAPTER_FSM
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            r_adr   <= 16'd0;
            r_write <= 1'b0;
            r_wdata <= 8'd0;
            r_rdata <= 8'd0;
        end
        else begin
            unique case (r_state)
                S_IDLE: begin
                    // The CPU holds its address while stalled, but i_rd_wr_n
                    // reads 1 until it is released, so start every access as a read.
                    if (i_sel) begin
                        r_adr   <= i_adr;
                        r_write <= 1'b0;
                        r_state <= S_REQ;
                    end
                end

                S_REQ: begin
                    // o_cmd_valid stays asserted here until the controller responds.
                    // A posted write completes without releasing the CPU again.
                    if (i_rsp_valid) begin
                        if (!r_write)
                            r_rdata <= r_adr[0] ? i_rsp_rdata[15:8]
                                                : i_rsp_rdata[7:0];
                        r_state <= r_write ? S_IDLE : S_DONE;
                    end
                end

                S_DONE: begin
                    // One ready cycle. The CPU is released, so i_rd_wr_n and
                    // i_wdata are valid: post a write to the same address, or
                    // return to IDLE after a read.
                    if (!i_rd_wr_n) begin
                        r_write <= 1'b1;
                        r_wdata <= i_wdata;
                        r_state <= S_REQ;
                    end
                    else begin
                        r_state <= S_IDLE;
                    end
                end

                default: r_state <= S_IDLE;
            endcase
        end
    end : ADAPTER_FSM

endmodule : sdram_ram_adapter
`default_nettype wire
