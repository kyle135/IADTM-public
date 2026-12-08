//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sysace_mpu_controller.sv
//  Module:      sysace_mpu_controller
//  Description:
//      Generic asynchronous microprocessor-bus (MPU) master: a fixed-timing
//      address/strobe/data sequencer for a 7-bit-address, 16-bit-data async
//      bus (CEN#/OEN#/WEN# + tri-state data), matching the Xilinx SystemACE
//      CompactFlash controller's MPU interface pin count. Deliberately holds
//      NO SystemACE register semantics - this module only knows how to run
//      one addressed read or write cycle with a parameterized number of
//      setup/strobe/hold clocks. Register offsets and bit meanings live in
//      sysace_bist.sv, one layer up.
//
//      Cycle shape (all times in i_clk cycles, each phase >= 1 clock):
//        SETUP:  drive o_mpa + o_cen_n, everything else deasserted
//        STROBE: assert o_oen_n (read) or o_wen_n + io_mpd (write)
//        HOLD:   deassert strobe, keep address/cen valid one more clock
//      A read captures io_mpd on the last STROBE clock into o_rdata, with
//      o_rdata_valid pulsing the cycle after.
//
//      SETUP_CYCLES/STROBE_CYCLES/HOLD_CYCLES default to a conservative 4
//      clocks each; size them from the target i_clk period and the
//      SystemACE datasheet's CEN/OEN/WEN pulse-width and access-time specs
//      before relying on this against real hardware.
//
//  Date:        2026-09-19
//---------------------------------------------------------------------------------------
`default_nettype none
module sysace_mpu_controller
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW            = 7,        // MPU address width (bits)
    parameter integer DW            = 16,       // MPU data width (bits)
    parameter integer SETUP_CYCLES  = 4,        // Clocks address/CEN# are valid before the strobe
    parameter integer STROBE_CYCLES = 4,        // Clocks OEN#/WEN# stay asserted
    parameter integer HOLD_CYCLES   = 4         // Clocks address/CEN# stay valid after the strobe
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // Bus clock (drives o_sysace_clk 1:1)
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Command interface                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_req,                 // 1 = issue one MPU cycle
    input  wire          i_wr_en,               // 1 = write, 0 = read
    input  wire [AW-1:0] i_addr,                 // Register (word) address
    input  wire [DW-1:0] i_wdata,                // Write data
    output reg  [DW-1:0] o_rdata,                // Read data (valid when o_rdata_valid)
    output reg           o_rdata_valid,          // 1-cycle pulse: o_rdata is valid this cycle
    output wire          o_busy,                 // 1 while a cycle is in flight (ignore i_req)
    //------------------------------------------//---------------------------------------
    // SysACE MPU bus pins                      // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [AW-1:0] o_mpa,                  // Address bus
    output reg            o_cen_n,               // Chip enable (active-low)
    output reg            o_oen_n,               // Output enable (active-low, read strobe)
    output reg            o_wen_n,               // Write enable (active-low, write strobe)
    output wire           o_sysace_clk,          // SysACE bus clock (= i_clk)
    output wire [DW-1:0]  o_mpd_out,             // Write data driven onto the bidirectional bus
    output reg            o_mpd_oe,              // 1 = drive o_mpd_out onto the bus this cycle
    input  wire [DW-1:0]  i_mpd_in               // Data sampled from the bidirectional bus
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int { S_IDLE, S_SETUP, S_STROBE, S_HOLD, S_DONE } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t      r_state;
    integer      r_cycle_cnt;
    reg          r_wr_en;
    reg [DW-1:0] r_wdata;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_sysace_clk = i_clk;
    assign o_mpd_out    = r_wdata;
    assign o_busy       = (r_state != S_IDLE);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state       <= S_IDLE;
            r_cycle_cnt   <= 0;
            r_wr_en       <= 1'b0;
            r_wdata       <= '0;
            o_mpa         <= '0;
            o_cen_n       <= 1'b1;
            o_oen_n       <= 1'b1;
            o_wen_n       <= 1'b1;
            o_mpd_oe      <= 1'b0;
            o_rdata       <= '0;
            o_rdata_valid <= 1'b0;
        end
        else begin
            o_rdata_valid <= 1'b0;

            case (r_state)
                S_IDLE: begin
                    o_cen_n <= 1'b1;
                    o_oen_n <= 1'b1;
                    o_wen_n <= 1'b1;
                    o_mpd_oe <= 1'b0;
                    if (i_req) begin
                        r_wr_en     <= i_wr_en;
                        r_wdata     <= i_wdata;
                        o_mpa       <= i_addr;
                        o_cen_n     <= 1'b0;
                        r_cycle_cnt <= 0;
                        r_state     <= S_SETUP;
                    end
                end
                S_SETUP: begin
                    if (r_cycle_cnt == SETUP_CYCLES - 1) begin
                        o_oen_n     <= r_wr_en ? 1'b1 : 1'b0;
                        o_wen_n     <= r_wr_en ? 1'b0 : 1'b1;
                        o_mpd_oe    <= r_wr_en;
                        r_cycle_cnt <= 0;
                        r_state     <= S_STROBE;
                    end
                    else begin
                        r_cycle_cnt <= r_cycle_cnt + 1;
                    end
                end
                S_STROBE: begin
                    if (r_cycle_cnt == STROBE_CYCLES - 1) begin
                        if (!r_wr_en)
                            o_rdata <= i_mpd_in;   // capture on the last strobe clock
                        o_oen_n     <= 1'b1;
                        o_wen_n     <= 1'b1;
                        o_mpd_oe    <= 1'b0;
                        r_cycle_cnt <= 0;
                        r_state     <= S_HOLD;
                    end
                    else begin
                        r_cycle_cnt <= r_cycle_cnt + 1;
                    end
                end
                S_HOLD: begin
                    if (r_cycle_cnt == HOLD_CYCLES - 1) begin
                        o_cen_n     <= 1'b1;
                        o_rdata_valid <= 1'b1;
                        r_state     <= S_DONE;
                    end
                    else begin
                        r_cycle_cnt <= r_cycle_cnt + 1;
                    end
                end
                S_DONE: begin
                    r_state <= S_IDLE;
                end
                default: begin
                    r_state <= S_IDLE;
                end
            endcase
        end
    end

endmodule : sysace_mpu_controller
`default_nettype wire
