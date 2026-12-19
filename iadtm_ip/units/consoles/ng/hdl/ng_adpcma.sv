//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_adpcma.sv
//  Module:      ng_adpcma
//  Description:
//      The YM2610's ADPCM-A (Gate 8): six channels of 4-bit ADPCM samples from the V ROM,
//      one sample a channel every 432 YM2610 clocks (18.5 kHz at 8 MHz).
//
//        Port B     Bits
//        $00        D7 = 0: key on the channels in D5-D0; D7 = 1: key them off
//        $01        D5-D0 total level TL
//        $08-$0D    channel 0-5: D7 left on, D6 right on, D4-D0 level IL
//        $10-$15    start address, bits 15-8 of the 256-byte unit (low) ...
//        $18-$1D    ... and bits 15-8 of it (high): start byte = {high, low} x 256
//        $20-$25    end address low, $28-$2D high: the last byte is {high, low} x 256
//                   + 255 (inclusive)
//        Port A $1C D5-D0: a 1 clears the channel's end flag and masks it, a 0 unmasks it
//        Status 1   D5-D0 end flags (port $06 read, through ng_ym2610)
//
//      Key on and key off take effect at the next sample: key on starts the channel at
//      its start byte, high nibble first, with the accumulator and step index at 0; key
//      off stops it. At each sample, channels 0-5 in turn:
//        - a stopped channel outputs 0;
//        - before reading a new byte, a channel whose address equals the byte after its
//          end, compared in the low 20 bits only, stops, sets its end flag (unless
//          masked) and outputs 0;
//        - otherwise it decodes the next nibble n: delta = (2 (n & 7) + 1) x STEP[i] / 8,
//          negated if n & 8; the 12-bit accumulator adds delta, wrapping; the index i
//          (0-48) moves by INC[n & 7] and is clamped. STEP is the 49-step table from 16
//          to 1552; INC is -1, -1, -1, -1, 2, 5, 7, 9.
//        - its output is the accumulator, sign-extended and shifted left 4, times
//          (15 - (a & 7)) / 16, shifted right a >> 3 (arithmetically), with its low 3
//          bits cleared, where the attenuation a = (63 - TL) + (31 - IL) counts steps of
//          about 0.75 dB; from a = 63 up the channel adds nothing. The left and right
//          sums take the channels whose pan bits are set.
//      The volume curve is ymfm's, at twice its scale (ng_snd_mix halves the sums); it
//      has not been measured on a chip.
//
//      V ROM port (Gate 7): at most one read a channel a sample, one at a time. A read
//      pulses o_vrom_req with the byte address on o_vrom_adr, held until the system
//      answers with one i_vrom_ack pulse, 1 or more clocks later, the byte on i_vrom_dat
//      in that clock. The sums of a sample come out OUT_CE (400) YM2610 clocks after
//      the sample starts, with o_tick, so the outputs are evenly spaced; that leaves
//      each read 198 master clocks from request to ack when all six channels read. A
//      sample whose reads are not done by then is late, a broken contract: o_late
//      pulses and the sums come out when the reads finish.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_adpcma
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // YM2610 clock enable, 8 MHz
    //------------------------------------------//---------------------------------------
    // Registers                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr_b,               // Write pulse, port B register i_adr_b
    input  wire  [ 7:0]   i_adr_b,              // Port B register
    input  wire           i_wr_flag,            // Write pulse, port A $1C
    input  wire  [ 7:0]   i_dat,                // Data
    output logic [ 5:0]   o_flags,              // End flags
    //------------------------------------------//---------------------------------------
    // V ROM                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vrom_req,           // Pulse: read the byte at o_vrom_adr
    output logic [23:0]   o_vrom_adr,           // Byte address, held until the ack
    input  wire           i_vrom_ack,           // Pulse: i_vrom_dat holds the byte
    input  wire  [ 7:0]   i_vrom_dat,           // Byte, valid with i_vrom_ack
    output logic          o_late,               // Pulse: a sample's reads missed OUT_CE
    //------------------------------------------//---------------------------------------
    // Output                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tick,               // Pulse: a new sample below
    output logic signed [18:0] o_l,             // Left sum
    output logic signed [18:0] o_r              // Right sum
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int          SAMPLE_CE = 432;          // YM2610 clocks a sample
    localparam logic [8:0]  OUT_CE    = 9'd400;       // Output this far into the sample:
                                                      // S_OUT by clock 2 + 6 (2 + L) for
                                                      // the output at 3 (OUT_CE + 1), so
                                                      // L <= 198 clocks a read
    localparam logic [10:0] STEP [49] = '{
        11'd16,   11'd17,   11'd19,   11'd21,   11'd23,   11'd25,   11'd28,   11'd31,
        11'd34,   11'd37,   11'd41,   11'd45,   11'd50,   11'd55,   11'd60,   11'd66,
        11'd73,   11'd80,   11'd88,   11'd97,   11'd107,  11'd118,  11'd130,  11'd143,
        11'd157,  11'd173,  11'd190,  11'd209,  11'd230,  11'd253,  11'd279,  11'd307,
        11'd337,  11'd371,  11'd408,  11'd449,  11'd494,  11'd544,  11'd598,  11'd658,
        11'd724,  11'd796,  11'd876,  11'd963,  11'd1060, 11'd1166, 11'd1282, 11'd1411,
        11'd1552};
    localparam logic signed [4:0] INC [8] = '{-5'sd1, -5'sd1, -5'sd1, -5'sd1,
                                               5'sd2,  5'sd5,  5'sd7,  5'sd9};

    typedef enum logic [2:0] {
        S_IDLE = 3'd0,                          // Waiting for the sample time
        S_KEY  = 3'd1,                          // Apply key on and off
        S_CH   = 3'd2,                          // Look at channel r_ch
        S_RD   = 3'd3,                          // Wait for the ack and its byte
        S_DEC  = 3'd4,                          // Decode r_nib_dat, add the output
        S_OUT  = 3'd5                           // Register the sums at OUT_CE (or now, if late)
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 7:0]  r_reg [0:47];                 // Port B $00-$2F
    logic [ 5:0]  r_mask;                       // End flag masks
    logic [ 5:0]  r_flag;                       // End flags
    logic [ 5:0]  r_kon;                        // Key on, pending
    logic [ 5:0]  r_koff;                       // Key off, pending
    logic [ 8:0]  r_cnt;                        // YM2610 clocks into the sample
    state_t       r_state;                      // Sample sequencer
    logic [ 2:0]  r_ch;                         // Channel
    logic [ 5:0]  r_play;                       // Channels playing
    logic [23:0]  r_adr [0:5];                  // Next byte
    logic [ 5:0]  r_low;                        // The low nibble of r_byte is next
    logic [ 7:0]  r_byte [0:5];                 // Current byte
    logic [11:0]  r_acc [0:5];                  // Accumulators
    logic [ 5:0]  r_idx [0:5];                  // Step indexes
    logic [ 3:0]  r_nib_dat;                    // Nibble to decode
    logic signed [18:0] r_sum_l;                // Sums of this sample
    logic signed [18:0] r_sum_r;
    logic signed [18:0] r_l;                    // Outputs
    logic signed [18:0] r_r;
    logic         r_tick;
    logic         r_late;                       // OUT_CE passed before the reads were done

    // Combinational signals
    logic [15:0]  c_end;                        // End unit of r_ch
    logic [19:0]  c_after;                      // The byte after the end, low 20 bits
    logic         c_at_end;                     // r_ch is at the byte after its end
    logic [11:0]  c_delta;                      // Magnitude of the step
    logic [11:0]  c_acc;                        // New accumulator
    logic signed [6:0] c_idx;                   // New index, before clamping
    logic [ 5:0]  c_idx_cl;                     // New index
    logic [ 6:0]  c_att;                        // Attenuation, 0.75 dB steps
    logic signed [15:0] c_s16;                  // Accumulator, sign-extended, x 16
    logic signed [20:0] c_prod;                 // Times 15 - (c_att & 7)
    logic signed [18:0] c_chv;                  // Channel output
    logic         c_out_time;                   // The output time, OUT_CE into the sample
    logic         c_busy;                       // The sample's channels are not done

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_end    = {r_reg[6'h28 + {3'd0, r_ch}], r_reg[6'h20 + {3'd0, r_ch}]};
    assign c_after  = {12'(c_end + 16'd1), 8'h00};
    assign c_at_end = (r_adr[r_ch][19:0] == c_after);

    always_comb begin : DECODE
        logic [14:0] prod;
        prod     = {11'd0, r_nib_dat[2:0], 1'b1} * {4'd0, STEP[r_idx[r_ch]]};
        c_delta  = 12'(prod >> 3);
        c_acc    = r_nib_dat[3] ? r_acc[r_ch] - c_delta : r_acc[r_ch] + c_delta;
        c_idx    = $signed({1'b0, r_idx[r_ch]}) + 7'(INC[r_nib_dat[2:0]]);
        c_idx_cl = (c_idx < 0) ? 6'd0 : ((c_idx > 7'sd48) ? 6'd48 : c_idx[5:0]);
        c_att    = (7'd63 - {1'b0, r_reg[1][5:0]}) + (7'd31 - {2'b0, r_reg[8 + r_ch][4:0]});
        c_s16    = $signed({c_acc, 4'd0});
        c_prod   = c_s16 * $signed({1'b0, 4'd15 - {1'b0, c_att[2:0]}});
        c_chv    = 19'(c_prod >>> 4) >>> c_att[6:3];
        c_chv[2:0] = 3'd0;
        if (c_att >= 7'd63) c_chv = '0;
    end : DECODE

    assign c_out_time = i_ce && (r_cnt == OUT_CE);
    assign c_busy     = (r_state != S_IDLE) && (r_state != S_OUT);
    assign o_flags    = r_flag;
    assign o_vrom_req = (r_state == S_CH) && r_play[r_ch] && !r_low[r_ch] && !c_at_end;
    assign o_late     = c_out_time && c_busy;
    assign o_vrom_adr = r_adr[r_ch];
    assign o_tick     = r_tick;
    assign o_l        = r_l;
    assign o_r        = r_r;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            for (int i = 0; i < 48; i++) r_reg[i] <= 8'd0;
            r_mask <= 6'd0;
        end
        else begin
            if (i_wr_b && (i_adr_b < 8'd48)) r_reg[i_adr_b[5:0]] <= i_dat;
            if (i_wr_flag) r_mask <= i_dat[5:0];
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : SEQUENCER
        if (!i_rst_n) begin
            r_flag    <= 6'd0;
            r_kon     <= 6'd0;
            r_koff    <= 6'd0;
            r_cnt     <= 9'd0;
            r_state   <= S_IDLE;
            r_ch      <= 3'd0;
            r_play    <= 6'd0;
            r_low     <= 6'd0;
            r_nib_dat <= 4'd0;
            r_sum_l   <= '0;
            r_sum_r   <= '0;
            r_l       <= '0;
            r_r       <= '0;
            r_tick    <= 1'b0;
            r_late    <= 1'b0;
            for (int i = 0; i < 6; i++) begin
                r_adr[i] <= 24'd0; r_byte[i] <= 8'd0; r_acc[i] <= 12'd0; r_idx[i] <= 6'd0;
            end
        end
        else begin
            r_tick <= 1'b0;
            if (o_late) r_late <= 1'b1;
            // Key on and off wait for the next sample; flags clear by port A $1C.
            if (i_wr_b && (i_adr_b == 8'h00)) begin
                if (i_dat[7]) r_koff <= r_koff | i_dat[5:0];
                else          r_kon  <= r_kon  | i_dat[5:0];
            end
            if (i_wr_flag) r_flag <= r_flag & ~i_dat[5:0];
            if (i_ce) r_cnt <= (r_cnt == 9'(SAMPLE_CE - 1)) ? 9'd0 : r_cnt + 9'd1;

            case (r_state)
                S_IDLE: if (i_ce && (r_cnt == 9'(SAMPLE_CE - 1))) r_state <= S_KEY;
                S_KEY: begin
                    for (int i = 0; i < 6; i++) begin
                        if (r_koff[i]) begin
                            r_play[i] <= 1'b0; r_acc[i] <= 12'd0;
                        end
                        if (r_kon[i]) begin
                            r_play[i] <= 1'b1;
                            r_adr[i]  <= {r_reg[6'h18 + 6'(i)], r_reg[6'h10 + 6'(i)], 8'h00};
                            r_low[i]  <= 1'b0;
                            r_acc[i]  <= 12'd0;
                            r_idx[i]  <= 6'd0;
                        end
                    end
                    r_kon   <= (i_wr_b && (i_adr_b == 8'h00) && !i_dat[7]) ? i_dat[5:0] : 6'd0;
                    r_koff  <= (i_wr_b && (i_adr_b == 8'h00) &&  i_dat[7]) ? i_dat[5:0] : 6'd0;
                    r_ch    <= 3'd0;
                    r_sum_l <= '0;
                    r_sum_r <= '0;
                    r_state <= S_CH;
                end
                S_CH: begin
                    if (!r_play[r_ch]) begin
                        r_acc[r_ch] <= 12'd0;
                        r_state <= (r_ch == 3'd5) ? S_OUT : S_CH;
                        r_ch    <= r_ch + 3'd1;
                    end
                    else if (r_low[r_ch]) begin
                        r_nib_dat     <= r_byte[r_ch][3:0];
                        r_low[r_ch]   <= 1'b0;
                        r_state       <= S_DEC;
                    end
                    else if (c_at_end) begin
                        r_play[r_ch] <= 1'b0;
                        r_acc[r_ch]  <= 12'd0;
                        if (!r_mask[r_ch]) r_flag[r_ch] <= 1'b1;
                        r_state <= (r_ch == 3'd5) ? S_OUT : S_CH;
                        r_ch    <= r_ch + 3'd1;
                    end
                    else
                        r_state <= S_RD;
                end
                S_RD: if (i_vrom_ack) begin
                    r_byte[r_ch] <= i_vrom_dat;
                    r_nib_dat    <= i_vrom_dat[7:4];
                    r_adr[r_ch]  <= r_adr[r_ch] + 24'd1;
                    r_low[r_ch]  <= 1'b1;
                    r_state      <= S_DEC;
                end
                S_DEC: begin
                    r_acc[r_ch] <= c_acc;
                    r_idx[r_ch] <= c_idx_cl;
                    if (r_reg[8 + r_ch][7]) r_sum_l <= r_sum_l + c_chv;
                    if (r_reg[8 + r_ch][6]) r_sum_r <= r_sum_r + c_chv;
                    r_state <= (r_ch == 3'd5) ? S_OUT : S_CH;
                    r_ch    <= r_ch + 3'd1;
                end
                default: begin                  // S_OUT: at a fixed time in the sample
                    if (c_out_time || r_late) begin
                        r_l     <= r_sum_l;
                        r_r     <= r_sum_r;
                        r_tick  <= 1'b1;
                        r_late  <= 1'b0;
                        r_state <= S_IDLE;
                    end
                end
            endcase
        end
    end : SEQUENCER

endmodule : ng_adpcma
`default_nettype wire
