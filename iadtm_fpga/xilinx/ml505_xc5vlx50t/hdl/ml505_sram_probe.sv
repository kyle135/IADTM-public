//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_sram_probe.sv
//  Module:      ml505_sram_probe
//  Description:
//      Measures the ML505 ZBT SRAM's write and read latency on the board. While
//      active it owns every SRAM pin and clocks the SRAM at i_clk / 8, so board
//      trace delay and setup/hold cannot affect the result: outputs change at
//      the SRAM clock's falling edge and DQ is sampled 3/4 of the way through
//      each SRAM cycle.
//
//      SRAM cycle (one rising edge of the SRAM clock each):
//        0-3   write words 0x10-0x13 (CS#, WE#, BW# low)
//        4-7   deselect
//        0-7   the FPGA drives DQ with 0xC0DE_0000 | cycle in every cycle, so
//              word 0x10 + i ends up holding 0xC0DE_0000 | (i + write latency)
//        8-11  read words 0x10-0x13, OE# low from here on
//        12-19 deselect
//      DQ is sampled after the rising edges of cycles 8-19 (12 samples); the
//      first read's data appears in sample (read latency). o_samples holds
//      sample 0 in bits [31:0].
//
//  Date:        2026-11-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_sram_probe
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // System clock (100 MHz)
    input  wire            i_rst_n,             // Active-low reset; the probe starts when released
    input  wire            i_start,             // One-cycle pulse: run the probe again
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output reg             o_active,            // 1 = the probe owns the SRAM pins
    output reg             o_done,              // 1 = the last run finished
    output reg  [383:0]    o_samples,           // 12 DQ samples, sample 0 in [31:0]
    //------------------------------------------//---------------------------------------
    // SRAM pins (muxed onto the board pins in fpga_top while o_active)
    //------------------------------------------//---------------------------------------
    output reg             o_sram_clk,          // SRAM clock level for the clock-forwarding ODDR
    output reg  [23:0]     o_sram_word_a,       // Word address
    output reg             o_sram_cs_n,         // Chip select (active low)
    output reg             o_sram_oe_n,         // Output enable (active low)
    output reg             o_sram_we_n,         // Write enable (active low)
    output reg  [3:0]      o_sram_ben_n,        // Byte write enables (active low)
    output reg  [31:0]     o_sram_dq,           // Data driven onto DQ
    output reg             o_sram_dq_oe,        // 1 = drive o_sram_dq
    input  wire [31:0]     i_sram_dq            // DQ as seen at the FPGA pins
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [4:0] LAST_CYCLE   = 5'd19;     // Final SRAM cycle of the script
    localparam [4:0] FIRST_SAMPLE = 5'd8;      // First cycle whose rising edge is sampled

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [2:0] r_phase;                         // i_clk count within one SRAM cycle
    reg  [4:0] r_cycle;                         // SRAM cycle whose signals are on the pins
    reg        r_running;                       // Script in progress

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // SRAM clock: high for phases 1-4, low for 5-0 (one register, plus the
    // ODDR's own). Signals for cycle r_cycle are set at phase 4 and sampled by
    // the SRAM at the next period's rising edge; DQ is sampled at phase 6, about
    // 40 ns after that period's rising edge and 40 ns before the next.
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_phase       <= 3'd0;
            r_cycle       <= 5'd0;
            r_running     <= 1'b1;
            o_active      <= 1'b1;
            o_done        <= 1'b0;
            o_samples     <= {384{1'b0}};
            o_sram_clk    <= 1'b0;
            o_sram_word_a <= 24'd0;
            o_sram_cs_n   <= 1'b1;
            o_sram_oe_n   <= 1'b1;
            o_sram_we_n   <= 1'b1;
            o_sram_ben_n  <= 4'hF;
            o_sram_dq     <= 32'd0;
            o_sram_dq_oe  <= 1'b0;
        end
        else if (i_start) begin
            r_phase   <= 3'd0;
            r_cycle   <= 5'd0;
            r_running <= 1'b1;
            o_active  <= 1'b1;
            o_done    <= 1'b0;
        end
        else if (r_running) begin
            r_phase    <= r_phase + 3'd1;
            o_sram_clk <= ~r_phase[2];

            if (r_phase == 3'd4) begin
                // Drive the signals for cycle r_cycle; the SRAM samples them at
                // the rising edge at the next phase 0.
                o_sram_dq     <= {16'hC0DE, 11'd0, r_cycle};
                o_sram_dq_oe  <= (r_cycle < 5'd8);
                o_sram_oe_n   <= (r_cycle < 5'd8);
                o_sram_ben_n  <= (r_cycle < 5'd4) ? 4'h0 : 4'hF;
                o_sram_we_n   <= ~(r_cycle < 5'd4);
                if (r_cycle < 5'd4) begin
                    o_sram_cs_n   <= 1'b0;
                    o_sram_word_a <= 24'h10 + r_cycle;
                end
                else if (r_cycle >= 5'd8 && r_cycle < 5'd12) begin
                    o_sram_cs_n   <= 1'b0;
                    o_sram_word_a <= 24'h10 + (r_cycle - 5'd8);
                end
                else begin
                    o_sram_cs_n   <= 1'b1;
                end
            end

            if (r_phase == 3'd6) begin
                // The rising edge in this period was cycle r_cycle - 1's (cycle
                // r_cycle's signals were set at phase 4 and are sampled at the
                // next edge), so sample DQ here for edges 8-19.
                if (r_cycle > FIRST_SAMPLE)
                    o_samples <= {i_sram_dq, o_samples[383:32]};
                if (r_cycle == LAST_CYCLE + 5'd1) begin
                    r_running    <= 1'b0;
                    o_active     <= 1'b0;
                    o_done       <= 1'b1;
                    o_sram_cs_n  <= 1'b1;
                    o_sram_oe_n  <= 1'b1;
                    o_sram_dq_oe <= 1'b0;
                end
                else begin
                    r_cycle <= r_cycle + 5'd1;
                end
            end
        end
    end

endmodule : ml505_sram_probe
`default_nettype wire
