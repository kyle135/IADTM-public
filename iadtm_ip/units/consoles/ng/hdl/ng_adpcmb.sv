//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_adpcmb.sv
//  Module:      ng_adpcmb
//  Description:
//      The YM2610's ADPCM-B (Gate 8): one channel of 4-bit delta-T ADPCM from its own
//      ROM port, at a rate set by Delta-N, output at the FM sample rate (144 YM2610
//      clocks, 55.5 kHz at 8 MHz).
//
//        Port A     Bits
//        $10        D7 start, D4 repeat, D0 reset (stop)
//        $11        D7 left on, D6 right on
//        $12-$13    start address, low and high, in 256-byte units
//        $14-$15    end address, low and high: the last byte is {high, low} x 256 + 255
//        $19-$1A    Delta-N, low and high
//        $1B        level
//        $1C        D7: a 1 clears the end flag and masks it, a 0 unmasks it
//        Status 1   D7 the end flag (port $06 read, through ng_ym2610)
//
//      A write of $10 acts at the next sample: with D0 set the channel stops; else with
//      D7 set it starts at the start byte, high nibble first, with the position, both
//      accumulator values at 0 and the step at 127 (that sample only starts it). At each
//      later sample of a playing channel:
//        - the position adds Delta-N; when it passes 65535 it drops 65536 and the next
//          nibble is decoded. Before a new byte, a channel at the byte after its end
//          (all 24 bits compared) sets the end flag (unless masked) and then, with
//          repeat, starts over at the start byte (position kept; accumulators 0, step
//          127) or, without, stops and outputs 0 from this sample;
//        - a nibble n: delta = (2 (n & 7) + 1) x step / 8, negated if n & 8; the last
//          accumulator value becomes the previous one, and the accumulator adds delta,
//          clamped to -32768..32767; the step becomes step x M[n & 7] / 64, clamped to
//          127..24576, with M = 57, 57, 57, 57, 77, 102, 128, 153;
//        - the output is the previous and current accumulator values interpolated by
//          the position, (prev (65536 - pos) + acc pos) / 65536, times the level / 256,
//          on the sides whose enables are set (shifts are arithmetic).
//      The interpolation and the level scale are this design's choices, after ymfm's
//      approach; the decoder is the delta-T ADPCM of the YM2608's documentation.
//
//      ROM port (Gate 7): at most one read a sample. A read pulses o_rom_req with the
//      byte address on o_rom_adr, held until the system answers with one i_rom_ack
//      pulse, 1 or more clocks later, the byte on i_rom_dat in that clock. The output
//      comes OUT_CE (128) YM2610 clocks into each sample, with o_tick, which leaves the
//      read 382 master clocks from request to ack. A sample whose read is not done by
//      then is late, a broken contract: o_late pulses and the output comes when the
//      read finishes.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_adpcmb
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // YM2610 clock enable, 8 MHz
    //------------------------------------------//---------------------------------------
    // Registers                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write pulse, port A register i_adr
    input  wire  [ 7:0]   i_adr,                // Port A register
    input  wire  [ 7:0]   i_dat,                // Data
    output logic          o_flag,               // End flag
    //------------------------------------------//---------------------------------------
    // ROM                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_rom_req,            // Pulse: read the byte at o_rom_adr
    output logic [23:0]   o_rom_adr,            // Byte address, held until the ack
    input  wire           i_rom_ack,            // Pulse: i_rom_dat holds the byte
    input  wire  [ 7:0]   i_rom_dat,            // Byte, valid with i_rom_ack
    output logic          o_late,               // Pulse: the sample's read missed OUT_CE
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tick,               // Pulse: a new sample below
    output logic signed [15:0] o_l,             // Left
    output logic signed [15:0] o_r              // Right
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int          SAMPLE_CE = 144;          // YM2610 clocks a sample
    localparam logic [7:0]  OUT_CE    = 8'd128;       // Output this far into the sample:
                                                      // S_OUT by clock 5 + L for the
                                                      // output at 3 (OUT_CE + 1), so
                                                      // L <= 382 clocks
    localparam logic [14:0] STEP_MIN  = 15'd127;
    localparam logic [14:0] STEP_MAX  = 15'd24576;
    localparam logic [7:0]  M [8]     = '{8'd57, 8'd57, 8'd57, 8'd57,
                                          8'd77, 8'd102, 8'd128, 8'd153};

    typedef enum logic [2:0] {
        S_IDLE = 3'd0,                          // Waiting for the sample time
        S_CTRL = 3'd1,                          // Start or stop; advance the position
        S_CHK  = 3'd2,                          // A nibble is due: low, or a new byte
        S_ADR  = 3'd3,                          // The request goes out
        S_RD   = 3'd4,                          // Wait for the ack and its byte
        S_DEC  = 3'd5,                          // Decode r_nib
        S_OUT  = 3'd6                           // Output at OUT_CE (or now, if late)
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 7:0]  r_reg [0:11];                 // Port A $10-$1B
    logic         r_mask;                       // End flag mask
    logic         r_flag;                       // End flag
    logic         r_start;                      // $10 written with D7, pending
    logic         r_stop;                       // $10 written with D0, pending
    logic [ 7:0]  r_cnt;                        // YM2610 clocks into the sample
    state_t       r_state;                      // Sample sequencer
    logic         r_play;                       // Playing
    logic [23:0]  r_adr;                        // Next byte
    logic         r_low;                        // The low nibble is next
    logic [ 3:0]  r_lo_nib;                     // Low nibble of the current byte
    logic [ 3:0]  r_nib;                        // Nibble to decode
    logic signed [15:0] r_acc;                  // Accumulator
    logic signed [15:0] r_prev;                 // Its previous value
    logic [14:0]  r_step;                       // Step
    logic [15:0]  r_pos;                        // Position
    logic signed [15:0] r_l;                    // Outputs
    logic signed [15:0] r_r;
    logic         r_tick;
    logic         r_late;                       // OUT_CE passed before the read was done

    // Combinational signals
    logic [16:0]  c_pos;                        // Position plus Delta-N
    logic [23:0]  c_start;                      // Start byte
    logic [23:0]  c_after;                      // Byte after the end
    logic [18:0]  c_delta;                      // Magnitude of the step
    logic signed [19:0] c_sum;                  // Accumulator plus delta, unclamped
    logic signed [15:0] c_acc;                  // New accumulator
    logic [21:0]  c_step_x;                     // Step times M
    logic [14:0]  c_step;                       // New step
    logic signed [33:0] c_interp;               // Interpolation, before the shift
    logic signed [16:0] c_mix;                  // Interpolated value
    logic signed [25:0] c_lev;                  // Times the level
    logic signed [15:0] c_out;                  // Output
    logic         c_out_time;                   // The output time, OUT_CE into the sample

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_pos   = {1'b0, r_pos} + {1'b0, r_reg[10], r_reg[9]};
    assign c_start = {r_reg[3], r_reg[2], 8'h00};
    assign c_after = {16'({r_reg[5], r_reg[4]} + 16'd1), 8'h00};

    always_comb begin : DECODE
        c_delta  = 19'({r_nib[2:0], 1'b1} * r_step) >> 3;
        c_sum    = r_nib[3] ? 20'(r_acc) - $signed({1'b0, c_delta})
                            : 20'(r_acc) + $signed({1'b0, c_delta});
        c_acc    = (c_sum > 20'sd32767) ? 16'sd32767 :
                   (c_sum < -20'sd32768) ? -16'sd32768 : 16'(c_sum);
        c_step_x = 22'(r_step * M[r_nib[2:0]]) >> 6;
        c_step   = (c_step_x < 22'(STEP_MIN)) ? STEP_MIN :
                   (c_step_x > 22'(STEP_MAX)) ? STEP_MAX : 15'(c_step_x);
    end : DECODE

    always_comb begin : OUTPUT_VALUE
        c_interp = 34'(r_prev) * $signed({1'b0, 17'h10000 - {1'b0, r_pos}})
                 + 34'(r_acc)  * $signed({1'b0, 1'b0, r_pos});
        c_mix    = 17'(c_interp >>> 16);
        c_lev    = 26'(c_mix) * $signed({1'b0, r_reg[11]});
        c_out    = 16'(c_lev >>> 8);
    end : OUTPUT_VALUE

    assign o_flag    = r_flag;
    assign c_out_time = i_ce && (r_cnt == OUT_CE);
    assign o_rom_req = (r_state == S_ADR);
    assign o_late    = c_out_time && (r_state != S_IDLE) && (r_state != S_OUT);
    assign o_rom_adr = r_adr;
    assign o_tick    = r_tick;
    assign o_l       = r_l;
    assign o_r       = r_r;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            for (int i = 0; i < 12; i++) r_reg[i] <= 8'd0;
            r_mask <= 1'b0;
        end
        else if (i_wr) begin
            if ((i_adr >= 8'h10) && (i_adr <= 8'h1B)) r_reg[4'(i_adr - 8'h10)] <= i_dat;
            if (i_adr == 8'h1C) r_mask <= i_dat[7];
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : SEQUENCER
        if (!i_rst_n) begin
            r_flag  <= 1'b0;
            r_start <= 1'b0;
            r_stop  <= 1'b0;
            r_cnt   <= 8'd0;
            r_state <= S_IDLE;
            r_play  <= 1'b0;
            r_adr   <= 24'd0;
            r_low   <= 1'b0;
            r_lo_nib <= 4'd0;
            r_nib   <= 4'd0;
            r_acc   <= '0;
            r_prev  <= '0;
            r_step  <= STEP_MIN;
            r_pos   <= 16'd0;
            r_l     <= '0;
            r_r     <= '0;
            r_tick  <= 1'b0;
            r_late  <= 1'b0;
        end
        else begin
            r_tick <= 1'b0;
            if (o_late) r_late <= 1'b1;
            if (i_wr && (i_adr == 8'h10)) begin
                r_start <= i_dat[7];
                r_stop  <= i_dat[0];
            end
            if (i_wr && (i_adr == 8'h1C) && i_dat[7]) r_flag <= 1'b0;
            if (i_ce) r_cnt <= (r_cnt == 8'(SAMPLE_CE - 1)) ? 8'd0 : r_cnt + 8'd1;

            case (r_state)
                S_IDLE: if (i_ce && (r_cnt == 8'(SAMPLE_CE - 1))) r_state <= S_CTRL;
                S_CTRL: begin
                    r_start <= 1'b0;
                    r_stop  <= 1'b0;
                    if (r_stop)
                        r_play <= 1'b0;
                    else if (r_start) begin
                        r_play <= 1'b1;
                        r_adr  <= c_start;
                        r_low  <= 1'b0;
                        r_acc  <= '0;
                        r_prev <= '0;
                        r_step <= STEP_MIN;
                        r_pos  <= 16'd0;
                    end
                    else if (r_play)
                        r_pos <= c_pos[15:0];
                    r_state <= (!r_stop && !r_start && r_play && c_pos[16]) ? S_CHK : S_OUT;
                end
                S_CHK: begin
                    if (r_low) begin
                        r_nib   <= r_lo_nib;
                        r_low   <= 1'b0;
                        r_state <= S_DEC;
                    end
                    else if (r_adr == c_after) begin
                        if (!r_mask) r_flag <= 1'b1;
                        if (r_reg[0][4]) begin
                            r_adr   <= c_start;
                            r_acc   <= '0;
                            r_prev  <= '0;
                            r_step  <= STEP_MIN;
                            r_state <= S_ADR;
                        end
                        else begin
                            r_play  <= 1'b0;
                            r_state <= S_OUT;
                        end
                    end
                    else
                        r_state <= S_ADR;
                end
                S_ADR: r_state <= S_RD;
                S_RD: if (i_rom_ack) begin
                    r_lo_nib <= i_rom_dat[3:0];
                    r_nib   <= i_rom_dat[7:4];
                    r_adr   <= r_adr + 24'd1;
                    r_low   <= 1'b1;
                    r_state <= S_DEC;
                end
                S_DEC: begin
                    r_prev  <= r_acc;
                    r_acc   <= c_acc;
                    r_step  <= c_step;
                    r_state <= S_OUT;
                end
                default: begin                  // S_OUT
                    if (c_out_time || r_late) begin
                        r_l     <= (r_play && r_reg[1][7]) ? c_out : 16'sd0;
                        r_r     <= (r_play && r_reg[1][6]) ? c_out : 16'sd0;
                        r_tick  <= 1'b1;
                        r_late  <= 1'b0;
                        r_state <= S_IDLE;
                    end
                end
            endcase
        end
    end : SEQUENCER

endmodule : ng_adpcmb
`default_nettype wire
