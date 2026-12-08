//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_clkdiv.sv
//  Module:      snes_clkdiv
//  Description:
//      SNES master-clock cycle generator. i_clk is the 21.477 MHz master clock. Each CPU
//      bus cycle lasts 6 (fast), 8 (slow) or 12 (extra-slow) master clocks chosen from
//      the address of that cycle; o_rdy goes high on the last master clock of the cycle,
//      so wiring it to the CPU /RDY makes the core advance once per bus cycle:
//        banks $00-$3F/$80-$BF  $0000-$1FFF 8, $2000-$3FFF 6, $4000-$41FF 12,
//                               $4200-$5FFF 6, $6000-$7FFF 8, $8000-$FFFF 8 (6 in
//                               banks $80-$BF when $420D bit 0 is set)
//        banks $40-$7F          8
//        banks $C0-$FF          8 (6 when $420D bit 0 is set)
//      i_internal marks cycles with no valid address (VDA=VPA=0), which take 6 clocks.
//      o_dot_tick pulses every 4 master clocks, or 6 at dots 323 and 327 (the two long
//      dots), giving 1364 master clocks per 340-dot line. DRAM refresh (about 40 clocks
//      per line) is not modelled.
//      i_wait (a slow cartridge, e.g. a cache miss) stretches only the last clock of the
//      cycle: o_rdy stays low and the count holds until i_wait falls, so cycles that do
//      not wait keep their length.
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_clkdiv
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] Master clock
    input  wire          i_rst_n,               // Active-low synchronous reset
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [23:0]  i_adr,                 // CPU address of the current cycle (decode uses bits 23, 22, 15-9)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire          i_internal,            // Current cycle has no valid address
    input  wire          i_fastrom,             // $420D bit 0
    input  wire          i_hold,                // DMA owns the bus: freeze the CPU cycle, RDY low
    input  wire          i_wait,                // Data not valid yet: stretch the last clock
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_rdy,                 // Last master clock of the CPU cycle
    output logic         o_dot_tick,            // Dot boundary
    output logic [8:0]   o_dot                  // Dot number 0..339 of the current dot
);

    logic [3:0] r_cnt;
    logic [3:0] w_len;
    logic [2:0] r_dotcnt;
    logic [8:0] r_dot;
    logic       w_long_dot;
    logic       w_bank_lo;
    logic       w_end;
    logic       w_fast_bank;

    assign w_bank_lo   = !i_adr[22];            // banks $00-$3F and $80-$BF
    assign w_fast_bank = i_adr[23] && i_fastrom;

    always_comb begin : CYCLE_LENGTH
        if (i_internal) w_len = 4'd6;
        else if (!w_bank_lo) w_len = w_fast_bank ? 4'd6 : 4'd8;
        else if (i_adr[15]) w_len = w_fast_bank ? 4'd6 : 4'd8;
        else if (i_adr[14]) begin
            // $4000-$7FFF
            if (i_adr[13]) w_len = 4'd8;                       // $6000-$7FFF
            else if (i_adr[15:9] == 7'b0100000) w_len = 4'd12; // $4000-$41FF
            else w_len = 4'd6;                                 // $4200-$5FFF
        end
        else w_len = i_adr[13] ? 4'd6 : 4'd8;                  // $2000-$3FFF / $0000-$1FFF
    end : CYCLE_LENGTH

    assign w_end      = (r_cnt + 4'd1 >= w_len);
    assign o_rdy      = w_end && !i_hold && !i_wait;
    assign w_long_dot = (r_dot == 9'd323) || (r_dot == 9'd327);
    assign o_dot_tick = (r_dotcnt == (w_long_dot ? 3'd5 : 3'd3));
    assign o_dot      = r_dot;

    always_ff @(posedge i_clk) begin : COUNTERS
        if (!i_rst_n) begin
            r_cnt    <= 4'd0;
            r_dotcnt <= 3'd0;
            r_dot    <= 9'd0;
        end
        else begin
            if (!i_hold && !(w_end && i_wait)) r_cnt <= w_end ? 4'd0 : r_cnt + 4'd1;
            if (o_dot_tick) begin
                r_dotcnt <= 3'd0;
                r_dot    <= (r_dot == 9'd339) ? 9'd0 : r_dot + 9'd1;
            end
            else begin
                r_dotcnt <= r_dotcnt + 3'd1;
            end
        end
    end : COUNTERS

endmodule
`default_nettype wire
