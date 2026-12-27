//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_disp.sv
//  Module:      ss_vdp1_disp
//  Description:
//      VDP1's framebuffer on display, for VDP2's sprite layer (Saturn Gate 6 step 6,
//      doc/SS_GATE6.md; VDP1 manual 2.1, VDP2 manual 9): a line buffer of two halves, one
//      line each, by the line's lowest bit.
//
//        i_load   fetch line i_line of framebuffer i_buf into its half: the first 704 bytes
//                 of the row (352 dots of 16 bits, or more of 8), 88 beats of 8 bytes in
//                 bursts of at most 16, as the memory port takes them. A load that comes
//                 while one is under way waits for it.
//        read     the dot at i_x, in half dots of the normal modes, of half i_half: 16 bits
//                 or 8 (in o_dat[7:0]), two clocks after the address; o_b8 says which, as
//                 it was when that half was fetched. Only TVM = 1 with i_fine (VDP2 is in
//                 high resolution) has a dot for each half; else i_x's lowest bit does nothing
//
//      A row is 1,024 bytes, or 512 with TVM = 3.
//
//      The rotated framebuffers (TVM = 2 and 3; Gate 8 step 6, VDP2 manual 6.3) are read
//      from their copy in block RAM (ss_vdp1_fbram), since i_load comes a line before the
//      line's rotation parameters do. i_load only names the line. i_turn, shortly before
//      the line's first dot, brings the first dot's coordinates and the step to the next;
//      the dots then fill the half one a clock, eight times as fast as they are read. A dot
//      outside the framebuffer is 0, transparent (VDP1 manual 4.1).
//  Date:        2026-12-20, 2026-12-27 (Gate 8 step 6: high resolution, rotation)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_disp
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_load,               // Fetch a line (one clock)
    input  wire  [8:0]    i_line,
    input  wire           i_buf,                // The framebuffer on display
    input  wire  [2:0]    i_tvm,                // TVMR's TVM
    output logic          o_busy,               // A line is being fetched or waits
    // The rotated line that the last i_load named: [0] X, [1] Y
    input  wire           i_turn,               // Start (one clock)
    input  wire  [1:0][19:0] i_beg,             // The first dot: a sign, 10 bits, 9 fraction
    input  wire  [1:0][11:0] i_stp,             // A dot's step: a sign, 2 bits, 9 fraction
    output logic [18:3]   o_f_adr,              // ss_vdp1_fbram: {framebuffer, byte address}
    input  wire  [63:0]   i_f_dat,              // three clocks later
    // VDP2's reads
    input  wire           i_half,
    input  wire  [9:0]    i_x,
    input  wire           i_fine,
    output logic [15:0]   o_dat,
    output logic          o_b8,
    // Memory port client (ss_vdp1_mem): reads only
    output logic          o_req,
    output logic [19:3]   o_adr,
    output logic [3:0]    o_len,
    input  wire           i_gnt,
    input  wire           i_rvalid,
    input  wire  [63:0]   i_rdat
);
    localparam int BEATS = 88;

    logic        r_pend, r_run;                 // a load waits; one is under way
    logic [8:0]  r_pline, r_line;
    logic        r_pbuf, r_buf, r_pb8, r_pone;
    logic        r_p512, r_512;                 // 512 bytes a row
    logic        r_prot;                        // the last load's line is rotated
    logic [2:0]  r_blk;                         // the next burst: 128 bytes each
    logic [6:0]  r_got;                         // beats come back
    logic [1:0]  r_b8;                          // each half: 8 bits a dot; TVM = 1
    logic [1:0]  r_one;

    wire  [17:0] w_row  = r_512 ? {r_line, 9'd0} : {r_line[7:0], 10'd0};
    wire         w_ask  = r_run && r_blk != 3'd6;

    assign o_req  = w_ask;
    assign o_adr  = {1'b1, r_buf, w_row[17:7] + {8'd0, r_blk}, 4'd0};
    assign o_len  = (r_blk == 3'd5) ? 4'd7 : 4'd15;
    assign o_busy = r_pend || r_run;

    // the line buffer: {half, beat}
    (* ram_style = "block" *) logic [63:0] r_mem [256];
    wire         w_from_ddr = i_rvalid && r_run;
    always_ff @(posedge i_clk)
        if (w_from_ddr || w_t_we)
            r_mem[w_from_ddr ? {r_line[0], r_got} : w_t_at] <= w_from_ddr ? i_rdat : w_t_word;

    logic [63:0] r_rd;
    logic [2:0]  r_rx;
    logic        r_rb8;
    wire         w_b8 = r_b8[i_half];
    wire  [9:0]  w_x  = (i_fine && r_one[i_half]) ? i_x : {1'b0, i_x[9:1]};     // the dot
    always_ff @(posedge i_clk) begin
        r_rd  <= r_mem[{i_half, w_b8 ? w_x[9:3] : w_x[8:2]}];
        r_rx  <= w_x[2:0];
        r_rb8 <= w_b8;
        o_dat <= r_rb8 ? {8'd0, r_rd[63 - 8 * 32'(r_rx) -: 8]}
                       : r_rd[63 - 16 * 32'(r_rx[1:0]) -: 16];
    end
    assign o_b8 = w_b8;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_pend <= 1'b0; r_run <= 1'b0; r_pline <= '0; r_line <= '0; r_pbuf <= 1'b0;
            r_buf <= 1'b0; r_pb8 <= 1'b0; r_pone <= 1'b0; r_p512 <= 1'b0; r_prot <= 1'b0; r_512 <= 1'b0; r_blk <= '0;
            r_got <= '0; r_b8 <= '0; r_one <= '0;
        end else begin
            if (i_load) begin
                r_pend  <= (i_tvm[2:1] != 2'd1);
                r_prot  <= (i_tvm[2:1] == 2'd1);
                r_pline <= i_line;
                r_pbuf  <= i_buf;
                r_pb8   <= i_tvm[0];
                r_pone  <= (i_tvm == 3'd1);
                r_p512  <= (i_tvm == 3'd3);
            end
            if (w_turn) begin
                r_b8[r_pline[0]]  <= r_pb8;
                r_one[r_pline[0]] <= 1'b0;
            end
            if (w_ask && i_gnt) r_blk <= r_blk + 3'd1;
            if (r_run && i_rvalid) begin
                r_got <= r_got + 7'd1;
                if (r_got == 7'(BEATS - 1)) r_run <= 1'b0;
            end
            if (r_pend && !r_run && !i_load) begin
                r_pend <= 1'b0;
                r_run  <= 1'b1;
                r_line <= r_pline;
                r_buf  <= r_pbuf;
                r_512  <= r_p512;
                r_blk  <= '0;
                r_got  <= '0;
                r_b8[r_pline[0]]  <= r_pb8;
                r_one[r_pline[0]] <= r_pone;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // The rotated line: clock 1 the address, 4 its word, 5 the dot joins its word of the
    // line buffer, 6 that word is whole
    //-----------------------------------------------------------------------------------
    localparam int DOTS = 352;
    wire         w_turn = i_turn && r_prot;
    logic        r_t_on, r_t_half, r_t_buf, r_t_b8;
    logic [8:0]  r_t_n;                         // the dot
    logic signed [1:0][21:0] r_t_c;             // its X and Y
    logic [1:0][11:0] r_t_d;                    // and their step
    wire  [8:0]  w_t_x  = r_t_c[0][17:9];
    wire  [8:0]  w_t_y  = r_t_c[1][17:9];
    wire         w_t_in = (r_t_c[0][21:18] == '0) && (r_t_c[1][21:18] == '0) &&
                          (r_t_b8 || !w_t_y[8]);
    logic [3:0]      r_t_v;                     // [0] beside o_f_adr
    logic [3:0]      r_t_ok;
    logic [3:0][2:0] r_t_x;
    logic [3:0][8:0] r_t_i;
    logic [63:0]     r_t_word, w_t_word;
    wire  [8:0]      w_t_k  = r_t_i[3];
    wire  [15:0]     w_t_d  = !r_t_ok[3] ? 16'd0 :
                              r_t_b8 ? {8'd0, i_f_dat[63 - 8 * 32'(r_t_x[3]) -: 8]}
                                     : i_f_dat[63 - 16 * 32'(r_t_x[3][1:0]) -: 16];
    assign w_t_word = r_t_b8 ? {r_t_word[55:0], w_t_d[7:0]} : {r_t_word[47:0], w_t_d};
    wire             w_t_we = r_t_v[3] && (r_t_b8 ? &w_t_k[2:0] : &w_t_k[1:0]);
    wire  [7:0]      w_t_at = {r_t_half, r_t_b8 ? {1'b0, w_t_k[8:3]} : w_t_k[8:2]};
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_t_on <= 1'b0; r_t_v <= '0;
        end else begin
            if (w_turn)                       r_t_on <= 1'b1;
            else if (r_t_n == 9'(DOTS - 1))   r_t_on <= 1'b0;
            r_t_v <= {r_t_v[2:0], r_t_on && !w_turn};
        end
        if (w_turn) begin
            r_t_half <= r_pline[0];
            r_t_buf  <= r_pbuf;
            r_t_b8   <= r_pb8;
            r_t_n    <= '0;
            r_t_d    <= i_stp;
            for (int k = 0; k < 2; k++) r_t_c[k] <= 22'($signed(i_beg[k]));
        end else if (r_t_on) begin
            r_t_n <= r_t_n + 9'd1;
            for (int k = 0; k < 2; k++) r_t_c[k] <= r_t_c[k] + 22'($signed(r_t_d[k]));
        end
        o_f_adr <= {r_t_buf, r_t_b8 ? {w_t_y, w_t_x[8:3]} : {w_t_y[7:0], w_t_x[8:2]}};
        r_t_ok  <= {r_t_ok[2:0], w_t_in};
        r_t_x   <= {r_t_x[2:0], w_t_x[2:0]};
        r_t_i   <= {r_t_i[2:0], r_t_n};
        if (r_t_v[3]) r_t_word <= w_t_word;
    end

    wire unused = &{1'b0, w_row[6:0]};
endmodule
`default_nettype wire
