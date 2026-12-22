//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_nvram.sv
//  Module:      ip4_nvram
//  Description:
//      The SGI IP4 board's 2 KB NVRAM with its DS1215 SmartWatch clock, at 0x1FBC_0000.
//      Behaviour follows the reference model, tools/ip4sim.py (class Ds1215 and the NVRAM
//      cases of IP4._dev_read/_dev_write); doc/prom_analysis.md has the layout.
//
//      Byte n is lane 0 (bits 31-24) of the word at 0x1FBC_0000 + 4n: i_adr is n. Other
//      lanes read 0 and are not written. Read data comes the clock after i_rd (block RAM).
//
//      Byte 0x7FF is shared with the clock. While the clock is closed, a write stores the
//      byte and offers its bit 0 to the recognition pattern (C5 3A A3 5C C5 3A A3 5C, each
//      byte least significant bit first; a wrong bit starts the match again), and a read
//      returns the byte and starts the match again. 64 matching writes open the clock,
//      which takes a copy of its registers; then each of the next 64 reads or writes
//      moves one bit through bit 0 (least significant bit of register 0 first), and the
//      byte itself is neither read nor written. If all 64 were writes, the clock takes
//      the time written and counts on from it. Registers: 0 hundredths, 1 seconds,
//      2 minutes, 3 hours (24-hour), 4 day of the week (1 = Sunday), 5 date, 6 month,
//      7 year, all BCD. Years 70-99 are 1970-1999, 00-69 are 2000-2069; a year divisible
//      by 4 is a leap year in both. As in the model, a written time sets hundredths to 0
//      and the day of the week from the date, and registers read back without control
//      bits (oscillator running, 24-hour mode).
//
//  Date:        2026-12-21
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_nvram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter              INIT_FILE = "",      // $readmemh image of the 2 KB, or none (zeros)
    parameter logic [55:0] INIT_TIME = 56'h90_01_01_00_00_00_01 // Power-on time, BCD:
                                                //   year month date hour minute second, then
                                                //   the day of the week (1990-01-01 was a Monday)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Power-on reset, active low, synchronous
    input  wire           i_tick_100hz,         // One clock in each hundredth of a second
    //------------------------------------------//---------------------------------------
    // Register bus                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write strobe, one clock an access
    input  wire           i_rd,                 // Read strobe, one clock an access
    input  wire  [10:0]   i_adr,                // NVRAM byte (word address in the window)
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [3:0]    i_be,                 // Byte lanes of the access (big-endian): lane 0 only
    input  wire  [31:0]   i_wdat,               // Write data: lane 0 only
    /* verilator lint_on UNUSEDSIGNAL */
    output logic [31:0]   o_rdat                // Read data, the clock after i_rd
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [10:0] CLOCK_BYTE = 11'h7FF;
    localparam logic [63:0] PATTERN    = 64'h5CA33AC5_5CA33AC5;   // bit n = the nth bit sent

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [7:0]  r_mem [0:2047];
    logic [7:0]  r_mem_q;                       // Block RAM read data
    logic        r_lane0_q;                     // The read was of lane 0...
    logic        r_clk_rd_q;                    // ... and returned a clock bit
    logic        r_clk_bit_q;

    // The clock's counters, BCD
    logic [7:0]  r_hsec, r_sec, r_min, r_hour, r_date, r_month, r_year;
    logic [2:0]  r_wday;                        // 1 = Sunday ... 7 = Saturday
    // The interface
    logic [5:0]  r_match;                       // Pattern bits matched
    logic        r_open;                        // The clock is open
    logic [5:0]  r_bit;                         // Next bit of the 64
    logic        r_all_wr;                      // Every access since opening was a write
    logic [63:0] r_shift;                       // The registers while open

    wire w_lane0 = i_be[0];
    wire w_clock = w_lane0 && (i_adr == CLOCK_BYTE);
    wire w_d0    = i_wdat[24];

    //-----------------------------------------------------------------------------------
    // Calendar helpers
    //-----------------------------------------------------------------------------------
    function automatic logic [6:0] unbcd(input logic [7:0] v);
        logic [6:0] r;
        r = {3'd0, v[7:4]} * 7'd10 + {3'd0, v[3:0]};
        unbcd = r;
    endfunction

    /* verilator lint_off UNUSEDSIGNAL */
    function automatic logic [7:0] last_date(input logic [7:0] month, input logic [7:0] year);
        case (month)
            8'h02:                      last_date = (year[4] ? (year[1:0] == 2'b10) : (year[1:0] == 2'b00))
                                               ? 8'h29 : 8'h28;   // BCD year divisible by 4
            8'h04, 8'h06, 8'h09, 8'h11: last_date = 8'h30;
            default:                    last_date = 8'h31;
        endcase
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */

    function automatic logic [7:0] bcd_inc(input logic [7:0] v);
        bcd_inc = (v[3:0] == 4'h9) ? {v[7:4] + 4'h1, 4'h0} : {v[7:4], v[3:0] + 4'h1};
    endfunction

    function automatic logic [2:0] sum_mod7(input logic [8:0] v);
        /* verilator lint_off UNUSEDSIGNAL */
        logic [8:0] m;
        /* verilator lint_on UNUSEDSIGNAL */
        m = v % 9'd7;
        sum_mod7 = m[2:0];
    endfunction

    // Day of the week, 1 = Sunday (Sakamoto's method). With off = year - 1900 (one less in
    // January and February), 1969-2069 gives year/400 - year/100 = -15 in every case, and
    // the sum reduces to 1 + off + off/4 + t + date, modulo 7.
    function automatic logic [2:0] weekday(input logic [7:0] year, input logic [7:0] month,
                                           input logic [7:0] date);
        logic [7:0] off;
        logic [2:0] t;
        logic [8:0] sum;
        logic [2:0] r;
        off = {1'b0, unbcd(year)} + ((year >= 8'h70) ? 8'd0 : 8'd100)
            - (((month == 8'h01) || (month == 8'h02)) ? 8'd1 : 8'd0);
        case (month)
            8'h01: t = 3'd0;  8'h02: t = 3'd3;  8'h03: t = 3'd2;  8'h04: t = 3'd5;
            8'h05: t = 3'd0;  8'h06: t = 3'd3;  8'h07: t = 3'd5;  8'h08: t = 3'd1;
            8'h09: t = 3'd4;  8'h10: t = 3'd6;  8'h11: t = 3'd2;  default: t = 3'd4;
        endcase
        sum = 9'd1 + {1'b0, off} + {3'd0, off[7:2]} + {6'd0, t} + {2'd0, unbcd(date)};
        r = sum_mod7(sum) + 3'd1;
        weekday = r;
    endfunction

    //-----------------------------------------------------------------------------------
    // NVRAM: one block RAM, byte 0x7FF stored only while the clock is closed
    //-----------------------------------------------------------------------------------
    initial begin
        for (int i = 0; i < 2048; i++) r_mem[i] = 8'h00;
        if (INIT_FILE != "") $readmemh(INIT_FILE, r_mem);
    end

    always_ff @(posedge i_clk) begin : p_mem
        if (i_wr && w_lane0 && !(w_clock && r_open))
            r_mem[i_adr] <= i_wdat[31:24];
        r_mem_q <= r_mem[i_adr];
    end : p_mem

    //-----------------------------------------------------------------------------------
    // The clock
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : p_clock
        if (!i_rst_n) begin
            {r_year, r_month, r_date, r_hour, r_min, r_sec} <= INIT_TIME[55:8];
            r_wday   <= INIT_TIME[2:0];
            r_hsec   <= 8'h00;
            r_match  <= '0;
            r_open   <= 1'b0;
            r_bit    <= '0;
            r_all_wr <= 1'b0;
            r_shift  <= '0;
        end else begin
            // Time
            if (i_tick_100hz) begin
                r_hsec <= bcd_inc(r_hsec);
                if (r_hsec == 8'h99) begin
                    r_hsec <= 8'h00;
                    r_sec  <= bcd_inc(r_sec);
                    if (r_sec == 8'h59) begin
                        r_sec <= 8'h00;
                        r_min <= bcd_inc(r_min);
                        if (r_min == 8'h59) begin
                            r_min  <= 8'h00;
                            r_hour <= bcd_inc(r_hour);
                            if (r_hour == 8'h23) begin
                                r_hour <= 8'h00;
                                r_wday <= (r_wday == 3'd7) ? 3'd1 : r_wday + 3'd1;
                                r_date <= bcd_inc(r_date);
                                if (r_date == last_date(r_month, r_year)) begin
                                    r_date  <= 8'h01;
                                    r_month <= bcd_inc(r_month);
                                    if (r_month == 8'h12) begin
                                        r_month <= 8'h01;
                                        r_year  <= (r_year == 8'h99) ? 8'h00 : bcd_inc(r_year);
                                    end
                                end
                            end
                        end
                    end
                end
            end

            // The interface at byte 0x7FF
            if ((i_rd || i_wr) && w_clock) begin
                if (r_open) begin
                    if (i_wr) r_shift[r_bit] <= w_d0;
                    if (i_rd) r_all_wr <= 1'b0;
                    r_bit <= r_bit + 1'b1;
                    if (r_bit == 6'd63) begin
                        r_open <= 1'b0;
                        if (i_wr && r_all_wr) begin             // a whole time written
                            r_hsec  <= 8'h00;
                            r_sec   <= {1'b0, r_shift[14:8]};
                            r_min   <= {1'b0, r_shift[22:16]};
                            r_hour  <= {2'b0, r_shift[29:24]};
                            r_date  <= {2'b0, r_shift[45:40]};
                            r_month <= {3'b0, r_shift[52:48]};
                            r_year  <= {w_d0, r_shift[62:56]};
                            r_wday  <= weekday({w_d0, r_shift[62:56]}, {3'b0, r_shift[52:48]},
                                               {2'b0, r_shift[45:40]});
                        end
                    end
                end else if (i_rd) begin
                    r_match <= '0;
                end else if (w_d0 == PATTERN[r_match]) begin
                    r_match <= r_match + 1'b1;
                    if (r_match == 6'd63) begin                 // open: a copy of the time
                        r_open   <= 1'b1;
                        r_bit    <= '0;
                        r_all_wr <= 1'b1;
                        r_shift  <= {r_year, r_month, r_date, 5'd0, r_wday, r_hour, r_min,
                                     r_sec, 8'h00};
                    end
                end else begin
                    r_match <= '0;
                end
            end
        end
    end : p_clock

    //-----------------------------------------------------------------------------------
    // Read data
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : p_read
        r_lane0_q   <= w_lane0;
        r_clk_rd_q  <= w_clock && r_open;
        r_clk_bit_q <= r_shift[r_bit];
    end : p_read

    assign o_rdat = !r_lane0_q ? 32'd0
                  : r_clk_rd_q ? {7'd0, r_clk_bit_q, 24'd0}
                  :              {r_mem_q, 24'd0};

endmodule : ip4_nvram
`default_nettype wire
