//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_ssg.sv
//  Module:      ng_ssg
//  Description:
//      The YM2610's SSG (Gate 8, first step): three square-wave tone channels, a noise
//      generator and an envelope generator, the YM2149-style half of the chip, written
//      here from the documented behavior. Registers are port A $00-$0D, as ng_ym2610
//      passes them on:
//
//        $00-$05  tone periods A, B, C: fine (D7-D0), coarse (D3-D0); 12 bits each
//        $06      noise period, D4-D0
//        $07      mixer: D0-D2 tone off for A, B, C; D3-D5 noise off for A, B, C
//        $08-$0A  levels A, B, C: D3-D0 fixed level, D4 use the envelope instead
//        $0B-$0C  envelope period, fine and coarse: 16 bits
//        $0D      envelope shape: D3 continue, D2 attack, D1 alternate, D0 hold
//
//      The SSG clock is i_ce / 4 (2 MHz from the 8 MHz YM2610 clock); o_tick pulses with
//      it. At each SSG clock, in this order:
//        - a 4-bit prescaler counts; when its low 3 bits are 0, each tone counter and
//          the envelope counter count, and when all 4 bits are 0, the noise counter;
//        - a counter that reaches its period (a period of 0 counts as 1) clears and
//          acts: a tone channel toggles its square wave (half a period is 8 x period
//          SSG clocks), the noise shifts its 17-bit LFSR (new bit 16 = bit 0 XOR bit 3;
//          the output is bit 0; every 16 x period clocks), the envelope steps (every
//          8 x period clocks, 32 steps a cycle);
//        - the output is the sum of the three channels: a channel is on while (tone or
//          tone off) and (noise or noise off); an on channel gives VOL[level], where
//          level is the envelope's (0-31) or, for a fixed level L, 0 if L = 0 and
//          2 L + 1 otherwise. VOL is 1.5 dB a step, 8191 at 31, 0 at 0.
//
//      Envelope: a write of $0D restarts it at step 0, rising if D2 is set (level =
//      step) or falling (level = 31 - step), and clears its counter. After step 31:
//      without D3 it holds at level 0; with D3 and D0 it holds at level 31 if D2 XOR D1,
//      else 0; with D3 and D1 it reverses; with D3 alone it starts over.
//
//      A write takes effect from the next SSG clock; writing a tone or noise period does
//      not clear its counter (a counter already past the new period clears at its next
//      count). Reset clears every register and counter, the square waves are low, the
//      LFSR is 1, and the envelope is at step 0, falling.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_ssg
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // YM2610 clock enable, 8 MHz
    //------------------------------------------//---------------------------------------
    // Registers                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write pulse, port A $00-$0F
    input  wire  [ 3:0]   i_adr,                // Register
    input  wire  [ 7:0]   i_dat,                // Data
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tick,               // Pulse: an SSG clock (o_out follows)
    output logic [15:0]   o_out,                // Sum of the three channels, unsigned
    output logic [ 4:0]   o_env                 // Envelope level
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [12:0] VOL [32] = '{
        13'd0,    13'd46,   13'd55,   13'd65,   13'd77,   13'd92,   13'd109,  13'd130,
        13'd154,  13'd183,  13'd218,  13'd259,  13'd308,  13'd366,  13'd435,  13'd517,
        13'd614,  13'd730,  13'd868,  13'd1031, 13'd1226, 13'd1457, 13'd1731, 13'd2057,
        13'd2445, 13'd2906, 13'd3454, 13'd4105, 13'd4879, 13'd5799, 13'd6892, 13'd8191};

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 7:0]  r_reg [0:13];                 // $00-$0D
    logic [ 1:0]  r_div;                        // i_ce / 4
    logic [ 3:0]  r_pre;                        // SSG clock prescaler
    logic [11:0]  r_tcnt [0:2];                 // Tone counters
    logic [ 2:0]  r_tone;                       // Square waves
    logic [ 4:0]  r_ncnt;                       // Noise counter
    logic [16:0]  r_lfsr;                       // Noise LFSR
    logic [15:0]  r_ecnt;                       // Envelope counter
    logic [ 4:0]  r_step;                       // Envelope step
    logic         r_rise;                       // Envelope rising
    logic         r_hold;                       // Envelope holding
    logic [ 4:0]  r_hold_lvl;                   // Level while holding
    logic         r_env_wr;                     // $0D written since the last SSG clock
    logic         r_tick;                       // o_tick
    logic [15:0]  r_out;                        // o_out

    // Combinational signals
    logic         c_tick;                       // An SSG clock now
    logic [11:0]  c_tp [0:2];                   // Tone periods, 0 as 1
    logic [ 4:0]  c_np;                         // Noise period, 0 as 1
    logic [15:0]  c_ep;                         // Envelope period, 0 as 1
    logic [ 4:0]  c_env;                        // Envelope level

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_tick = i_ce && (r_div == 2'd3);

    always_comb begin : PERIODS
        for (int i = 0; i < 3; i++) begin
            c_tp[i] = {r_reg[2*i+1][3:0], r_reg[2*i]};
            if (c_tp[i] == 12'd0) c_tp[i] = 12'd1;
        end
        c_np = (r_reg[6][4:0] == 5'd0) ? 5'd1 : r_reg[6][4:0];
        c_ep = ({r_reg[12], r_reg[11]} == 16'd0) ? 16'd1 : {r_reg[12], r_reg[11]};
    end : PERIODS

    assign c_env  = r_hold ? r_hold_lvl : (r_rise ? r_step : 5'd31 - r_step);
    assign o_tick = r_tick;
    assign o_out  = r_out;
    assign o_env  = c_env;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            for (int i = 0; i < 14; i++) r_reg[i] <= 8'd0;
        end
        else if (i_wr && (i_adr <= 4'd13)) begin
            r_reg[i_adr] <= i_dat;
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : GENERATORS
        logic [16:0] lfsr;
        logic [ 2:0] gate;
        logic [ 4:0] lvl;
        logic [15:0] sum;
        logic [ 4:0] env;
        if (!i_rst_n) begin
            r_div      <= 2'd0;
            r_pre      <= 4'd0;
            r_tone     <= 3'b000;
            r_ncnt     <= 5'd0;
            r_lfsr     <= 17'd1;
            r_ecnt     <= 16'd0;
            r_step     <= 5'd0;
            r_rise     <= 1'b0;
            r_hold     <= 1'b0;
            r_hold_lvl <= 5'd0;
            r_env_wr   <= 1'b0;
            r_tick     <= 1'b0;
            r_out      <= 16'd0;
            for (int i = 0; i < 3; i++) r_tcnt[i] <= 12'd0;
        end
        else begin
            r_tick <= c_tick;
            if (i_ce) r_div <= r_div + 2'd1;
            if (i_wr && (i_adr == 4'd13)) r_env_wr <= 1'b1;

            if (c_tick) begin
                r_env_wr <= 1'b0;
                r_pre    <= r_pre + 4'd1;
                lfsr = r_lfsr;
                env  = c_env;
                // Envelope restart by a write of $0D.
                if (r_env_wr) begin
                    r_step   <= 5'd0;
                    r_rise   <= r_reg[13][2];
                    r_hold   <= 1'b0;
                    r_ecnt   <= 16'd0;
                    env      = r_reg[13][2] ? 5'd0 : 5'd31;
                end
                if (r_pre[2:0] == 3'd0) begin
                    for (int i = 0; i < 3; i++) begin
                        if (r_tcnt[i] + 12'd1 >= c_tp[i]) begin
                            r_tcnt[i] <= 12'd0;
                            r_tone[i] <= !r_tone[i];
                        end
                        else
                            r_tcnt[i] <= r_tcnt[i] + 12'd1;
                    end
                    if (!r_env_wr) begin
                        if (r_ecnt + 16'd1 >= c_ep) begin
                            r_ecnt <= 16'd0;
                            if (!r_hold) begin
                                if (r_step != 5'd31) begin
                                    r_step <= r_step + 5'd1;
                                    env = r_rise ? r_step + 5'd1 : 5'd30 - r_step;
                                end
                                else if (!r_reg[13][3]) begin
                                    r_hold <= 1'b1; r_hold_lvl <= 5'd0; env = 5'd0;
                                end
                                else if (r_reg[13][0]) begin
                                    r_hold     <= 1'b1;
                                    r_hold_lvl <= (r_reg[13][2] ^ r_reg[13][1]) ? 5'd31 : 5'd0;
                                    env = (r_reg[13][2] ^ r_reg[13][1]) ? 5'd31 : 5'd0;
                                end
                                else begin
                                    r_step <= 5'd0;
                                    if (r_reg[13][1]) begin
                                        r_rise <= !r_rise;
                                        env = !r_rise ? 5'd0 : 5'd31;
                                    end
                                    else
                                        env = r_rise ? 5'd0 : 5'd31;
                                end
                            end
                        end
                        else
                            r_ecnt <= r_ecnt + 16'd1;
                    end
                end
                if (r_pre == 4'd0) begin
                    if (r_ncnt + 5'd1 >= c_np) begin
                        r_ncnt <= 5'd0;
                        lfsr = {lfsr[0] ^ lfsr[3], lfsr[16:1]};
                        r_lfsr <= lfsr;
                    end
                    else
                        r_ncnt <= r_ncnt + 5'd1;
                end
                // The output, from this clock's new state.
                sum = 16'd0;
                for (int i = 0; i < 3; i++) begin
                    gate[i] = ((r_pre[2:0] == 3'd0 && r_tcnt[i] + 12'd1 >= c_tp[i]) ? !r_tone[i]
                                                                                   : r_tone[i])
                              || r_reg[7][i];
                    gate[i] = gate[i] && (lfsr[0] || r_reg[7][i+3]);
                    if (r_reg[8+i][4])
                        lvl = env;
                    else
                        lvl = (r_reg[8+i][3:0] == 4'd0) ? 5'd0 : {r_reg[8+i][3:0], 1'b1};
                    if (gate[i]) sum = sum + {3'd0, VOL[lvl]};
                end
                r_out <= sum;
            end
        end
    end : GENERATORS

endmodule : ng_ssg
`default_nettype wire
