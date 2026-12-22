//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_dreq.sv
//  Module:      s32x_dreq
//  Description:
//      The way from the 68000 to the SH-2s' DMA channel 0: the DREQ registers and the
//      FIFO. Sega's 32X Hardware Manual, 3.2 and 3.3, and its Supplement 1, "About FIFO".
//      Word offsets in the register block, for both sides:
//
//        06  68S (bit 2) and, for the Mega Drive, FULL (bit 7); RV is s32x_sys's
//        08-0E  source and destination: kept, the circuit does not use them
//        10  length in words, a multiple of 4; 0 means 65,536. Reads give the words left
//        12  FIFO: the Mega Drive writes it, an SH-2 reads it
//
//      The FIFO is two blocks of four words. The Mega Drive fills one block and then the
//      other; the SH-2 gets a block when its fourth word is in. FULL = 1 while neither
//      block is free. Each word written while 68S = 1 counts the length down, and at 0
//      68S goes to 0, while the SH-2 still reads what is left. Writing 68S = 0 empties
//      the FIFO. Ignored: writes with 68S = 0, or with FULL = 1 (undefined in the manual).
//
//      o_dreq0 is high while a word waits, and low for one SH-2 clock after each is read:
//      the manual has the DMAC take one word per rising edge (CHCR0 = H'44Ex).
//      A read with nothing there repeats the last word.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_dreq
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_ce,                 // SH-2 clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Mega Drive                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_m_wr,               // Write pulse
    input  wire  [ 4:1]   i_m_adr,              // Word address: 03-09 are here
    input  wire  [ 1:0]   i_m_be,               // Byte enables {even, odd}
    input  wire  [15:0]   i_m_dat,              // Write data
    //------------------------------------------//---------------------------------------
    // SH-2s                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_s_pop,              // Pulse: the FIFO was read
    output logic          o_dreq0,              // Request to DMA channel 0, rising edge
    //------------------------------------------//---------------------------------------
    // Register contents                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_68s,                // A transfer is on
    output logic          o_full,               // No room
    output logic [23:1]   o_src,
    output logic [23:0]   o_dst,
    output logic [15:0]   o_len,
    output logic [15:0]   o_fifo,               // The word the SH-2 reads
    //------------------------------------------//---------------------------------------
    // Debug, counted since reset               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [63:0]   o_dbg_cnt,            // {pushes, refused, pops, empty reads}
    output logic [63:0]   o_dbg_dat             // {OR pushed, OR read, last pushed, last read}
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Flip-flops, not distributed RAM: in the whole ZedBoard design, Vivado 2024.2's
    // synthesis reports this array as RAM32M x 3 and then drops it without a message, so
    // every word read is 0 (Chaotix's command lists arrive empty). Alone, the module keeps it.
    (* ram_style = "registers" *)
    logic [15:0]  r_mem [8];                    // Blocks 0-3 and 4-7
    logic [ 2:0]  r_wptr, r_rptr;
    logic [ 1:0]  r_blocks;                     // Full blocks, the one being read included
    logic         r_low;                        // A word was read: o_dreq0 is low
    logic [15:0]  r_last;
    logic         c_push, c_pop;
    logic         c_filled, c_emptied;          // The fourth word of a block

    assign o_full    = r_blocks[1];
    assign c_push    = i_m_wr && (i_m_adr == 4'h9) && o_68s && !o_full;
    assign c_pop     = i_s_pop && (r_blocks != 2'd0);
    assign c_filled  = c_push && (r_wptr[1:0] == 2'd3);
    assign c_emptied = c_pop  && (r_rptr[1:0] == 2'd3);
    assign o_fifo    = (r_blocks != 2'd0) ? r_mem[r_rptr] : r_last;
    assign o_dreq0   = (r_blocks != 2'd0) && !r_low;

    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            o_68s <= 1'b0;
            o_src <= '0;
            o_dst <= '0;
            o_len <= '0;
        end
        else begin
            if (c_push) begin
                o_len <= o_len - 16'd1;
                if (o_len == 16'd1) o_68s <= 1'b0;
            end
            if (i_m_wr) begin
                case (i_m_adr)
                    4'h3: if (i_m_be[0]) o_68s <= i_m_dat[2];
                    4'h4: if (i_m_be[0]) o_src[23:16] <= i_m_dat[7:0];
                    4'h5: begin
                        if (i_m_be[1]) o_src[15:8] <= i_m_dat[15:8];
                        if (i_m_be[0]) o_src[ 7:1] <= i_m_dat[7:1];
                    end
                    4'h6: if (i_m_be[0]) o_dst[23:16] <= i_m_dat[7:0];
                    4'h7: begin
                        if (i_m_be[1]) o_dst[15:8] <= i_m_dat[15:8];
                        if (i_m_be[0]) o_dst[ 7:0] <= i_m_dat[7:0];
                    end
                    4'h8: begin
                        if (i_m_be[1]) o_len[15:8] <= i_m_dat[15:8];
                        if (i_m_be[0]) o_len[ 7:0] <= {i_m_dat[7:2], 2'b00};
                    end
                    default: ;
                endcase
            end
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : FIFO
        if (!i_rst_n || (i_m_wr && (i_m_adr == 4'h3) && i_m_be[0] && !i_m_dat[2])) begin
            r_wptr   <= 3'd0;
            r_rptr   <= 3'd0;
            r_blocks <= 2'd0;
            r_low    <= 1'b0;
        end
        else begin
            if (c_push) r_wptr <= r_wptr + 3'd1;
            if (c_pop)  r_rptr <= r_rptr + 3'd1;
            r_blocks <= r_blocks + {1'b0, c_filled} - {1'b0, c_emptied};
            r_low    <= c_pop || (r_low && !i_ce);
        end
    end : FIFO

    always_ff @(posedge i_clk) begin : WORDS
        if (c_push) r_mem[r_wptr] <= i_m_dat;
        if (!i_rst_n)   r_last <= 16'd0;
        else if (c_pop) r_last <= o_fifo;
    end : WORDS

    //-----------------------------------------------------------------------------------
    // Debug counters (16 bits, wrapping) and data seen
    //-----------------------------------------------------------------------------------
    logic [15:0]  r_n_push, r_n_refused, r_n_pop, r_n_empty;
    logic [15:0]  r_or_push, r_or_pop, r_last_push, r_last_pop;
    wire          w_fifo_wr = i_m_wr && (i_m_adr == 4'h9);

    always_ff @(posedge i_clk) begin : DEBUG
        if (!i_rst_n) begin
            r_n_push  <= '0; r_n_refused <= '0; r_n_pop  <= '0; r_n_empty   <= '0;
            r_or_push <= '0; r_or_pop    <= '0; r_last_push <= '0; r_last_pop <= '0;
        end
        else begin
            if (c_push) begin
                r_n_push    <= r_n_push + 16'd1;
                r_or_push   <= r_or_push | i_m_dat;
                r_last_push <= i_m_dat;
            end
            if (w_fifo_wr && !c_push) r_n_refused <= r_n_refused + 16'd1;
            if (i_s_pop) begin
                r_or_pop   <= r_or_pop | o_fifo;
                r_last_pop <= o_fifo;
                if (c_pop) r_n_pop   <= r_n_pop + 16'd1;
                else       r_n_empty <= r_n_empty + 16'd1;
            end
        end
    end : DEBUG

    assign o_dbg_cnt = {r_n_push, r_n_refused, r_n_pop, r_n_empty};
    assign o_dbg_dat = {r_or_push, r_or_pop, r_last_push, r_last_pop};

endmodule : s32x_dreq
`default_nettype wire
