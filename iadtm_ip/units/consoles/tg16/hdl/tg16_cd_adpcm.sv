//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_cd_adpcm.sv
//  Module:      tg16_cd_adpcm
//  Description:
//      The CD-ROM² interface's ADPCM unit (FEAT-049 phase 3), after Mednafen's pcecd.cpp:
//      64 KB of ADPCM RAM, its address, data, DMA and command ports, and an MSM5205
//      decoder playing 4-bit ADPCM from it. tg16_cd decodes the registers:
//        $1808/$1809 W: the address register, low and high byte
//        $180A       R: the read buffer (and starts the next read, 57 clocks later)
//                    W: a byte to write at the write pointer (30 clocks later)
//        $180C       R: status: 7 read pending, 3 playing, 2 write pending, 0 end
//        $180D       R/W: command: 7 reset; 6 (kept); 5 play; 4 length = address
//                    (and the length counter held); 3 rising: read pointer = address
//                    (bit 2 clear: address - 1); 1 rising: write pointer = address
//                    (bit 0 clear: address - 1)
//        $180E       W: rate: 32 kHz / (16 - bits 3:0)
//      DMA ($180B bits 1:0, in tg16_cd) hands bytes from the drive in through i_dma_we;
//      each takes the write path. Half (the length counter below 32768) and end are
//      status bits 2 and 3 of $1803. The decoder takes the high nibble of each byte
//      first; its 12-bit output is o_sample, signed.
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_cd_adpcm
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Registers (one clock each)               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr_adr_lo,          // $1808 write
    input  wire           i_wr_adr_hi,          // $1809 write
    input  wire           i_wr_data,            // $180A write
    input  wire           i_wr_cmd,             // $180D write
    input  wire           i_wr_rate,            // $180E write
    input  wire           i_rd_data,            // $180A read
    input  wire  [7:0]    i_wdata,
    output wire  [7:0]    o_read_buf,           // $180A
    output wire  [7:0]    o_status,             // $180C
    output wire  [7:0]    o_cmd,                // $180D
    output wire           o_half,               // $1803 bit 2
    output wire           o_end,                // $1803 bit 3
    //------------------------------------------//---------------------------------------
    // DMA from the drive                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_dma_we,             // One clock: i_dma_data to the write path
    input  wire  [7:0]    i_dma_data,
    output wire           o_write_busy,         // A write is pending (DMA waits)
    //------------------------------------------//---------------------------------------
    // Sound                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire signed [11:0] o_sample          // The MSM5205's output, centered
);

    localparam int WRITE_CLKS = 30;             // Mednafen: 10 * 3
    localparam int DMA_CLKS   = 30;
    localparam int READ_CLKS  = 57;             // 19 * 3
    localparam int TICK_INC   = 1600;           // 32,000 Hz / 20
    localparam int TICK_UNIT  = 1073864;        // 21,477,272 Hz / 20

    //-----------------------------------------------------------------------------------
    //  State
    //-----------------------------------------------------------------------------------
    logic [15:0] r_adr, r_rd_ptr, r_wr_ptr, r_len;
    logic [7:0]  r_cmd, r_read_buf, r_wval;
    logic [3:0]  r_rate;
    logic        r_half, r_end, r_playing;
    logic [5:0]  r_wcnt;                        // Write pending: clocks left
    logic [5:0]  r_rcnt;                        // Read pending
    logic        r_wgo, r_rgo, r_pgo;           // RAM operations waiting for the port
    logic [1:0]  r_op;                          // The RAM read of last clock: 1 CPU, 2 play
    logic [24:0] r_acc;                         // Sample clock
    logic        r_nib;                         // 0: next is a byte's high nibble
    logic [7:0]  r_pbuf;
    logic        r_dec;                         // Decode r_pbuf's nibble now
    logic [11:0] r_sample;                      // 0-4095
    logic [5:0]  r_ssi;                         // Step index 0-48

    logic [7:0]  r_ram [0:65535];
    logic [7:0]  r_ram_q;
    logic        w_ram_we;
    logic [15:0] w_ram_a;

    assign o_read_buf   = r_read_buf;
    assign o_status     = {(r_rcnt != 0), 3'b000, r_playing, (r_wcnt != 0), 1'b0, r_end};
    assign o_cmd        = r_cmd;
    assign o_half       = r_half;
    assign o_end        = r_end;
    assign o_write_busy = (r_wcnt != 0) || r_wgo;
    assign o_sample     = signed'(r_sample - 12'd2048);

    //-----------------------------------------------------------------------------------
    //  The RAM: one port, a write, a CPU read or a playback read each clock
    //-----------------------------------------------------------------------------------
    assign w_ram_we = r_wgo;
    assign w_ram_a  = r_wgo ? r_wr_ptr : r_rgo ? r_rd_ptr : r_rd_ptr;

    always_ff @(posedge i_clk) begin : RAM
        if (w_ram_we) r_ram[w_ram_a] <= r_wval;
        r_ram_q <= r_ram[w_ram_a];
    end : RAM

    //-----------------------------------------------------------------------------------
    //  MSM5205
    //-----------------------------------------------------------------------------------
    function automatic logic [10:0] f_step(input logic [5:0] i);
        case (i)
            6'd0: return 11'd16;    6'd1: return 11'd17;    6'd2: return 11'd19;
            6'd3: return 11'd21;    6'd4: return 11'd23;    6'd5: return 11'd25;
            6'd6: return 11'd28;    6'd7: return 11'd31;    6'd8: return 11'd34;
            6'd9: return 11'd37;    6'd10: return 11'd41;   6'd11: return 11'd45;
            6'd12: return 11'd50;   6'd13: return 11'd55;   6'd14: return 11'd60;
            6'd15: return 11'd66;   6'd16: return 11'd73;   6'd17: return 11'd80;
            6'd18: return 11'd88;   6'd19: return 11'd97;   6'd20: return 11'd107;
            6'd21: return 11'd118;  6'd22: return 11'd130;  6'd23: return 11'd143;
            6'd24: return 11'd157;  6'd25: return 11'd173;  6'd26: return 11'd190;
            6'd27: return 11'd209;  6'd28: return 11'd230;  6'd29: return 11'd253;
            6'd30: return 11'd279;  6'd31: return 11'd307;  6'd32: return 11'd337;
            6'd33: return 11'd371;  6'd34: return 11'd408;  6'd35: return 11'd449;
            6'd36: return 11'd494;  6'd37: return 11'd544;  6'd38: return 11'd598;
            6'd39: return 11'd658;  6'd40: return 11'd724;  6'd41: return 11'd796;
            6'd42: return 11'd876;  6'd43: return 11'd963;  6'd44: return 11'd1060;
            6'd45: return 11'd1166; 6'd46: return 11'd1282; 6'd47: return 11'd1411;
            default: return 11'd1552;
        endcase
    endfunction

    wire  [3:0]  w_nibble = r_nib ? r_pbuf[3:0] : r_pbuf[7:4];
    wire  [10:0] w_step   = f_step(r_ssi);
    wire  [11:0] w_delta  = {4'd0, w_step[10:3]} + (w_nibble[0] ? {3'd0, w_step[10:2]} : 12'd0) +
                            (w_nibble[1] ? {2'd0, w_step[10:1]} : 12'd0) +
                            (w_nibble[2] ? {1'b0, w_step} : 12'd0);
    wire  signed [13:0] w_next = w_nibble[3] ? 14'(r_sample) - 14'(w_delta)
                                             : 14'(r_sample) + 14'(w_delta);
    wire  signed [6:0]  w_ssi_next = 7'(r_ssi) + (w_nibble[2] ? 7'(2 * {1'b0, w_nibble[1:0]} + 2)
                                                              : -7'sd1);

    //-----------------------------------------------------------------------------------
    //  Ports, pointers, playback
    //-----------------------------------------------------------------------------------
    wire w_tick = (r_acc + 25'(TICK_INC)) >= 25'((16 - r_rate) * TICK_UNIT);

    always_ff @(posedge i_clk) begin : ADPCM
        if (!i_rst_n) begin
            r_adr <= '0; r_rd_ptr <= '0; r_wr_ptr <= '0; r_len <= '0;
            r_cmd <= '0; r_read_buf <= '0; r_wval <= '0; r_rate <= '0;
            r_half <= 1'b0; r_end <= 1'b0; r_playing <= 1'b0;
            r_wcnt <= '0; r_rcnt <= '0; r_wgo <= 1'b0; r_rgo <= 1'b0; r_pgo <= 1'b0;
            r_op <= '0; r_acc <= '0; r_nib <= 1'b0; r_pbuf <= '0; r_dec <= 1'b0;
            r_sample <= 12'd2048; r_ssi <= '0;
        end else begin
            r_dec <= 1'b0;

            // The RAM port: whatever waits, a write first
            r_op <= 2'd0;
            if (r_wgo) begin
                r_wgo    <= 1'b0;
                r_wr_ptr <= r_wr_ptr + 16'd1;
            end else if (r_rgo && r_op == 2'd0) begin          // (r_rd_ptr steps after a read)
                r_rgo <= 1'b0; r_op <= 2'd1;
            end else if (r_pgo && r_op == 2'd0) begin
                r_pgo <= 1'b0; r_op <= 2'd2;
            end
            if (r_op == 2'd1) begin
                r_read_buf <= r_ram_q;
                r_rd_ptr   <= r_rd_ptr + 16'd1;
            end
            if (r_op == 2'd2) begin
                r_pbuf   <= r_ram_q;
                r_rd_ptr <= r_rd_ptr + 16'd1;
                r_dec    <= 1'b1;
            end

            // Writes: from the CPU or the DMA, each after its delay
            if (r_wcnt != 0) begin
                r_wcnt <= r_wcnt - 6'd1;
                if (r_wcnt == 6'd1) begin
                    r_half <= (r_len < 16'd32768);
                    if (!r_cmd[4] && r_len != 16'hFFFF) r_len <= r_len + 16'd1;
                    r_wgo <= 1'b1;
                end
            end
            if (i_wr_data) begin r_wval <= i_wdata;    r_wcnt <= 6'(WRITE_CLKS); end
            if (i_dma_we)  begin r_wval <= i_dma_data; r_wcnt <= 6'(DMA_CLKS);   end

            // CPU reads: the buffer is read out now, refilled 57 clocks later
            if (r_rcnt != 0) begin
                r_rcnt <= r_rcnt - 6'd1;
                if (r_rcnt == 6'd1) begin
                    r_rgo  <= 1'b1;
                    r_half <= (r_len < 16'd32768);
                    if (!r_cmd[4]) begin
                        if (r_len != 0) r_len <= r_len - 16'd1;
                        else begin r_end <= 1'b1; r_half <= 1'b0; end
                    end
                end
            end
            if (i_rd_data && r_rcnt == 0 && !r_rgo) r_rcnt <= 6'(READ_CLKS);

            // Playback: a byte every two samples, high nibble first
            r_acc <= w_tick ? 25'(r_acc + 25'(TICK_INC) - 25'((16 - r_rate) * TICK_UNIT))
                            : 25'(r_acc + 25'(TICK_INC));
            if (w_tick && r_playing) begin
                if (!r_nib) begin
                    r_half <= (r_len < 16'd32768);
                    if (r_len == 0 && !r_cmd[4]) begin
                        if (r_end) r_playing <= 1'b0;
                        r_end <= 1'b1; r_half <= 1'b0;
                    end else
                        r_len <= r_len - 16'd1;
                    r_pgo <= 1'b1;                      // Fetch, then decode
                end else
                    r_dec <= 1'b1;
            end
            if (r_dec && r_playing) begin
                r_sample <= (w_next < 0) ? 12'd0 : (w_next > 14'sd4095) ? 12'd4095 : 12'(w_next);
                r_ssi    <= (w_ssi_next < 0) ? 6'd0 : (w_ssi_next > 7'sd48) ? 6'd48 : 6'(w_ssi_next);
                r_nib    <= !r_nib;
            end

            // Register writes
            if (i_wr_adr_lo) r_adr[7:0]  <= i_wdata;
            if (i_wr_adr_hi) r_adr[15:8] <= i_wdata;
            if (i_wr_rate)   r_rate      <= i_wdata[3:0];
            if (i_wr_cmd) begin
                if (i_wdata[7]) begin
                    r_adr <= '0; r_rd_ptr <= '0; r_wr_ptr <= '0; r_len <= '0; r_cmd <= '0;
                    r_playing <= 1'b0; r_half <= 1'b0; r_end <= 1'b0; r_nib <= 1'b0;
                    r_sample <= 12'd2048; r_ssi <= '0; r_pgo <= 1'b0; r_dec <= 1'b0;
                end else begin
                    if (r_playing && !i_wdata[5]) r_playing <= 1'b0;
                    if (!r_playing && i_wdata[5]) begin
                        r_playing <= 1'b1; r_half <= 1'b0; r_nib <= 1'b0;
                        r_sample <= 12'd2048; r_ssi <= '0; r_acc <= '0;
                    end
                    if (i_wdata[4]) begin r_len <= r_adr; r_end <= 1'b0; end
                    if (!r_cmd[3] && i_wdata[3])
                        r_rd_ptr <= i_wdata[2] ? r_adr : r_adr - 16'd1;
                    if (!r_cmd[1] && i_wdata[1])
                        r_wr_ptr <= i_wdata[0] ? r_adr : r_adr - 16'd1;
                    r_cmd <= i_wdata;
                end
            end
        end
    end : ADPCM

endmodule
`default_nettype wire
