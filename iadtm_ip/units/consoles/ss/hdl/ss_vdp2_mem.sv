//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2_mem.sv
//  Module:      ss_vdp2_mem (and ss_vdp2_bank, one VRAM bank)
//  Description:
//      VDP2's VRAM (512 KB in four banks: A0, A1, B0, B1) and colour RAM (4 KB), on
//      chip, with the B-bus port to them (Saturn Gate 5 step 2, doc/SS_GATE5.md). Each
//      memory has a second port, read only, for the picture.
//
//      VRAM from the B-bus goes a 16-bit word at a time, even word first, as the
//      manual counts it (3.3):
//        outside the picture's reads (i_open)  a word a clock
//        during them                           a word a dot, only in a dot that is a
//                                              CPU slot of that half (i_slot: bit 0
//                                              VRAM-A, bit 1 VRAM-B)
//        writes   up to two words wait in a buffer and the cycle ends at once; a third
//                 waits for room
//        reads    wait for the buffer to empty, then for their own slots
//      i_open and i_slot belong to the dot that i_ce_dot ends.
//
//      Colour RAM has no slots in the manual: the B-bus port is always free (decision D).
//      In colour RAM mode 0 a write to the first half goes to the second half too (3.4).
//
//      Bus handshake as ss_regfile's: o_ready is high for one clock, after which the
//      request drops for at least one.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp2_mem
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_dot,             // Dot clock enable
    // B-bus
    input  wire           i_req,                // Cycle request, held until o_ready
    input  wire           i_cram,               // 1 colour RAM, 0 VRAM
    input  wire  [18:0]   i_ofs,                // Byte offset (bits 1-0 ignored)
    input  wire           i_we,                 // Write
    input  wire  [3:0]    i_be,                 // Byte enables (bit 3 = offset 0)
    input  wire  [31:0]   i_wdat,               // Write data
    output logic          o_ready,              // Cycle done, one clock
    output logic [31:0]   o_rdat,               // Read data, valid with o_ready
    // When the B-bus may use VRAM
    input  wire           i_open,               // The picture is not reading VRAM
    input  wire  [1:0]    i_slot,               // This dot is a CPU slot: {B, A}
    input  wire           i_crmode0,            // Colour RAM mode 0
    // The picture's ports: address in, data two clocks later
    input  wire  [3:0][14:0] i_v_adr,           // Longword address in each bank
    output logic [3:0][31:0] o_v_dat,
    input  wire  [9:0]    i_c_adr,              // Longword address in colour RAM
    output logic [31:0]   o_c_dat
);
    //-----------------------------------------------------------------------------------
    // The write buffer: two words, oldest in entry 0
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic [17:0] adr;                       // Word address
        logic [1:0]  be;
        logic [15:0] dat;
    } word_t;

    word_t      r_q [2];
    logic [1:0] r_n;                            // Words waiting
    logic       r_ack;                          // o_ready
    logic       r_rd;                           // A read is under way
    logic       r_rd_hi, r_rd_lo;               // Its words still to be read
    logic [17:0] r_rd_adr;                      // Longword address, and 0 for bit 0
    logic       r_used;                         // This dot's slot has been used
    logic [3:0] r_lat;                          // A read's last word on its way
    logic [1:0] r_rd_bank;

    wire   w_new   = i_req && !r_ack && !r_rd && !i_cram;
    wire   w_hi    = |i_be[3:2];
    wire   w_lo    = |i_be[1:0];
    word_t w_in_hi, w_in_lo;
    assign w_in_hi = '{adr: {i_ofs[18:2], 1'b0}, be: i_be[3:2], dat: i_wdat[31:16]};
    assign w_in_lo = '{adr: {i_ofs[18:2], 1'b1}, be: i_be[1:0], dat: i_wdat[15:0]};
    wire [1:0] w_need = 2'(w_hi) + 2'(w_lo);
    wire   w_push  = w_new && i_we && (3'(r_n) + 3'(w_need) <= 3'd2);

    // the word to do now: the oldest write, or the read's next word
    wire   w_wr_op = (r_n != 2'd0);
    wire   w_rd_op = !w_wr_op && (r_rd_hi || r_rd_lo);
    wire   w_half  = w_wr_op ? r_q[0].adr[17] : r_rd_adr[17];
    wire   w_go    = (w_wr_op || w_rd_op) && (i_open || (i_slot[w_half] && !r_used));

    logic        r_op_we;
    logic [17:0] r_op_adr;                      // Word address
    logic [1:0]  r_op_be;
    logic [15:0] r_op_dat;
    logic [1:0]  w_left;                        // The buffer after this clock's word
    assign w_left = r_n - 2'(w_go && w_wr_op);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_n <= '0; r_rd <= 1'b0; r_rd_hi <= 1'b0; r_rd_lo <= 1'b0;
            r_used <= 1'b0; r_lat <= '0; r_op_we <= 1'b0;
        end else begin
            r_used  <= (r_used || w_go) && !i_ce_dot;
            r_op_we <= w_go && w_wr_op;
            r_lat   <= {r_lat[2:0], 1'b0};
            r_n     <= w_left + (w_push ? w_need : 2'd0);
            if (w_go && w_rd_op) begin
                if (r_rd_hi) r_rd_hi <= 1'b0; else r_rd_lo <= 1'b0;
                if (!(r_rd_hi && r_rd_lo)) r_lat[0] <= 1'b1;
            end
            if (w_new && !i_we) begin           // no byte enabled reads both words
                r_rd    <= 1'b1;
                r_rd_hi <= w_hi || !w_lo;
                r_rd_lo <= w_lo || !w_hi;
            end
            if (r_lat[3]) r_rd <= 1'b0;
        end
    end

    always_ff @(posedge i_clk) begin            // data: no reset
        if (w_go && w_wr_op) r_q[0] <= r_q[1];
        if (w_push) begin
            if (w_left == 2'd0) begin
                r_q[0] <= w_hi ? w_in_hi : w_in_lo;
                r_q[1] <= w_in_lo;
            end else
                r_q[1] <= w_hi ? w_in_hi : w_in_lo;
        end
        if (w_new && !i_we) r_rd_adr <= {i_ofs[18:2], 1'b0};
        r_op_adr  <= w_wr_op ? r_q[0].adr : r_rd_adr;
        r_op_be   <= r_q[0].be;
        r_op_dat  <= r_q[0].dat;
        if (w_go && w_rd_op) r_rd_bank <= r_rd_adr[17:16];
    end

    //-----------------------------------------------------------------------------------
    // The banks. From w_go: r_op, the bank's input registers, the memory, its output
    // register, then o_rdat with o_ready: r_lat[3] is the clock the bank's output holds
    // the word.
    //-----------------------------------------------------------------------------------
    logic [3:0][31:0] w_a_dat;
    for (genvar g = 0; g < 4; g++) begin : g_bank
        ss_vdp2_bank u_bank
        (   .i_clk    ( i_clk ),
            .i_a_we   ( (r_op_we && r_op_adr[17:16] == 2'(g)) ?
                        (r_op_adr[0] ? {2'b00, r_op_be} : {r_op_be, 2'b00}) : 4'b0000 ),
            .i_a_adr  ( r_op_adr[15:1]       ),
            .i_a_wdat ( {r_op_dat, r_op_dat} ),
            .o_a_dat  ( w_a_dat[g]           ),
            .i_b_adr  ( i_v_adr[g]           ),
            .o_b_dat  ( o_v_dat[g]           ));
    end

    //-----------------------------------------------------------------------------------
    // Colour RAM: the request is registered, then written (twice for mode 0's copy) or
    // read
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [31:0] r_cram [1024];
    logic        r_c1, r_c2, r_c3;              // The cycle's clocks
    logic [9:0]  r_c_adr;
    logic [3:0]  r_c_be;
    logic [31:0] r_c_wdat, r_c_rd, r_c_dat;
    logic        r_c_copy;

    initial for (int n = 0; n < 1024; n++) r_cram[n] = '0;

    wire w_c_new = i_req && i_cram && !r_ack && !(r_c1 || r_c2 || r_c3);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_c1 <= 1'b0; r_c2 <= 1'b0; r_c3 <= 1'b0;
        end else begin
            r_c1 <= w_c_new; r_c2 <= r_c1; r_c3 <= r_c2;
        end
        r_c_adr  <= {i_ofs[11] || (r_c1 && r_c_copy), i_ofs[10:2]};
        r_c_wdat <= i_wdat;
        r_c_copy <= w_c_new && i_we && i_crmode0 && !i_ofs[11];
        r_c_be   <= (i_we && (w_c_new || (r_c1 && r_c_copy))) ? i_be : 4'b0000;
    end

    always @(posedge i_clk) begin               // always: the initial block sets it too
        for (int k = 0; k < 4; k++)
            if (r_c_be[k]) r_cram[r_c_adr][8*k +: 8] <= r_c_wdat[8*k +: 8];
        r_c_rd <= r_cram[r_c_adr];
    end

    logic [31:0] r_c_out;
    always_ff @(posedge i_clk) begin            // the picture's port
        r_c_out <= r_cram[i_c_adr];
        o_c_dat <= r_c_out;
        r_c_dat <= r_c_rd;
    end

    //-----------------------------------------------------------------------------------
    // The answer
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) r_ack <= 1'b0;
        else          r_ack <= w_push || r_lat[3] || r_c3;
        o_rdat <= i_cram ? r_c_dat : w_a_dat[r_rd_bank];
    end
    assign o_ready = r_ack;
endmodule

//---------------------------------------------------------------------------------------
// One bank: 32K longwords, byte writes, two ports. The inputs of port A are registered
// here so that each bank has its own address registers.
//---------------------------------------------------------------------------------------
module ss_vdp2_bank
(   input  wire           i_clk,
    input  wire  [3:0]    i_a_we,               // Port A (B-bus): byte writes
    input  wire  [14:0]   i_a_adr,
    input  wire  [31:0]   i_a_wdat,
    output logic [31:0]   o_a_dat,              // Three clocks after the address
    input  wire  [14:0]   i_b_adr,              // Port B (the picture): read only
    output logic [31:0]   o_b_dat               // Two clocks after the address
);
    (* ram_style = "block" *) logic [31:0] r_mem [32768];
    (* keep = "true" *) logic [14:0] r_a_adr;
    (* keep = "true" *) logic [3:0]  r_a_we;
    logic [31:0] r_a_wdat, r_a_rd, r_b_rd;

    initial for (int n = 0; n < 32768; n++) r_mem[n] = '0;

    always_ff @(posedge i_clk) begin
        r_a_adr  <= i_a_adr;
        r_a_we   <= i_a_we;
        r_a_wdat <= i_a_wdat;
        o_a_dat  <= r_a_rd;
        o_b_dat  <= r_b_rd;
    end

    always @(posedge i_clk) begin               // always: the initial block sets it too
        for (int k = 0; k < 4; k++)
            if (r_a_we[k]) r_mem[r_a_adr][8*k +: 8] <= r_a_wdat[8*k +: 8];
        r_a_rd <= r_mem[r_a_adr];
    end
    always_ff @(posedge i_clk) r_b_rd <= r_mem[i_b_adr];
endmodule
`default_nettype wire
