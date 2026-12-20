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
//        read     dot i_x of half i_half, 16 bits or 8 (in o_dat[7:0]), two clocks after
//                 the address; o_b8 says which, as it was when that half was fetched
//
//      A row is 1,024 bytes, or 512 with TVM = 3. The rotated framebuffers (TVM = 2 and 3)
//      are read unrotated: their rotation is Gate 8's.
//  Date:        2026-12-20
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
    // VDP2's reads
    input  wire           i_half,
    input  wire  [8:0]    i_x,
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
    logic        r_pbuf, r_buf, r_pb8;
    logic        r_p512, r_512;                 // 512 bytes a row
    logic [2:0]  r_blk;                         // the next burst: 128 bytes each
    logic [6:0]  r_got;                         // beats come back
    logic [1:0]  r_b8;                          // each half: 8 bits a dot

    wire  [17:0] w_row  = r_512 ? {r_line, 9'd0} : {r_line[7:0], 10'd0};
    wire         w_ask  = r_run && r_blk != 3'd6;

    assign o_req  = w_ask;
    assign o_adr  = {1'b1, r_buf, w_row[17:7] + {8'd0, r_blk}, 4'd0};
    assign o_len  = (r_blk == 3'd5) ? 4'd7 : 4'd15;
    assign o_busy = r_pend || r_run;

    // the line buffer: {half, beat}
    (* ram_style = "block" *) logic [63:0] r_mem [256];
    always_ff @(posedge i_clk)
        if (i_rvalid && r_run) r_mem[{r_line[0], r_got}] <= i_rdat;

    logic [63:0] r_rd;
    logic [2:0]  r_rx;
    logic        r_rb8;
    wire         w_b8 = r_b8[i_half];
    always_ff @(posedge i_clk) begin
        r_rd  <= r_mem[{i_half, w_b8 ? {1'b0, i_x[8:3]} : i_x[8:2]}];
        r_rx  <= i_x[2:0];
        r_rb8 <= w_b8;
        o_dat <= r_rb8 ? {8'd0, r_rd[63 - 8 * 32'(r_rx) -: 8]}
                       : r_rd[63 - 16 * 32'(r_rx[1:0]) -: 16];
    end
    assign o_b8 = w_b8;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_pend <= 1'b0; r_run <= 1'b0; r_pline <= '0; r_line <= '0; r_pbuf <= 1'b0;
            r_buf <= 1'b0; r_pb8 <= 1'b0; r_p512 <= 1'b0; r_512 <= 1'b0; r_blk <= '0;
            r_got <= '0; r_b8 <= '0;
        end else begin
            if (i_load) begin
                r_pend  <= 1'b1;
                r_pline <= i_line;
                r_pbuf  <= i_buf;
                r_pb8   <= i_tvm[0];
                r_p512  <= (i_tvm == 3'd3);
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
                r_b8[r_pline[0]] <= r_pb8;
            end
        end
    end

    wire unused = &{1'b0, w_row[6:0]};
endmodule
`default_nettype wire
