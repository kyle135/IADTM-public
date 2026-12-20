//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_plot.sv
//  Module:      ss_vdp1_plot
//  Description:
//      VDP1's last stage (Saturn Gate 6 step 3, doc/SS_GATE6.md): takes dots, drops those that
//      are not to be drawn, and writes the others into the framebuffer.
//
//        clipping  inside the system area, and with i_clip inside the user area, or outside it
//                  with i_cmod (VDP1 manual 6.3, 7.1, 7.2; its border counts as inside)
//        mesh      only dots with x + y even
//        DIE       only lines of the parity DIL, each at half its height (double density)
//        TVM       512 x 256 of 16 bits; 1: 1024 x 256, 3: 512 x 512, of 8 bits
//
//      Dots in the same 64 bits are gathered, the later over the earlier, and written when a dot
//      elsewhere comes, or with i_flush. o_empty: nothing is left to write. i_abort drops what
//      there is.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_plot
(   input  wire                 i_clk,          // Fabric clock
    input  wire                 i_rst_n,        // Active-low synchronous reset
    input  wire                 i_abort,        // Drop everything
    input  wire                 i_flush,        // Write what is gathered
    output logic                o_empty,
    // Settings, steady while there are dots
    input  wire                 i_buf,          // Framebuffer
    input  wire  [2:0]          i_tvm,
    input  wire                 i_die,
    input  wire                 i_dil,
    input  wire                 i_clip,
    input  wire                 i_cmod,
    input  wire                 i_mesh,
    input  wire  [9:0]          i_sys_x,
    input  wire  [8:0]          i_sys_y,
    input  wire  [9:0]          i_usr_x1,
    input  wire  [8:0]          i_usr_y1,
    input  wire  [9:0]          i_usr_x3,
    input  wire  [8:0]          i_usr_y3,
    // Dots
    input  wire                 i_valid,
    output logic                o_ready,
    input  wire  signed [12:0]  i_x,
    input  wire  signed [12:0]  i_y,
    input  wire                 i_keep,         // 0: a transparent dot
    input  wire  [15:0]         i_color,
    // Memory port client (ss_vdp1_mem): single writes
    output logic                o_req,
    output logic [19:3]         o_adr,
    output logic [63:0]         o_wdat,
    output logic [7:0]          o_wstrb,
    input  wire                 i_gnt
);
    wire        w_b8   = (i_tvm == 3'd1) || (i_tvm == 3'd3);
    wire [9:0]  w_x    = i_x[9:0];
    wire [8:0]  w_y    = i_y[8:0];
    wire [8:0]  w_row  = i_die ? {1'b0, w_y[8:1]} : w_y;
    wire        w_sys  = !i_x[12] && i_x[11:0] <= {2'b00, i_sys_x} &&
                         !i_y[12] && i_y[11:0] <= {3'b000, i_sys_y};
    // i_x and i_y are in range where these count
    wire        w_usr  = w_x >= i_usr_x1 && w_x <= i_usr_x3 && w_y >= i_usr_y1 && w_y <= i_usr_y3;
    wire        w_fb   = (i_tvm == 3'd1 || !w_x[9]) && (i_tvm == 3'd3 || !w_row[8]);
    wire        w_keep = i_keep && w_sys && w_fb && (!i_clip || w_usr != i_cmod) &&
                         !(i_mesh && (w_x[0] ^ w_y[0])) && !(i_die && w_y[0] != i_dil);

    // the dot, placed
    logic        r_v;
    logic [17:3] r_a;
    logic [7:0]  r_s;
    logic [15:0] r_c;
    logic [17:0] w_a;
    always_comb begin
        case (i_tvm)
            3'd1:    w_a = {w_row[7:0], w_x};
            3'd3:    w_a = {w_row, w_x[8:0]};
            default: w_a = {w_row[7:0], w_x[8:0], 1'b0};
        endcase
    end
    wire [7:0] w_s = (w_b8 ? 8'h80 : 8'hC0) >> w_a[2:0];

    // the 64 bits being gathered
    logic        r_gv;
    logic [17:3] r_ga;
    logic [7:0]  r_gs;
    logic [63:0] r_gd;

    wire w_away = r_v && r_a != r_ga;           // the placed dot is elsewhere
    wire w_take = r_v && (!r_gv || !w_away || i_gnt);
    assign o_ready = !r_v || w_take;
    assign o_req   = r_gv && (w_away || (i_flush && !r_v)) && !i_abort;
    assign o_adr   = {1'b1, i_buf, r_ga};
    assign o_wdat  = r_gd;
    assign o_wstrb = r_gs;
    assign o_empty = !r_v && !r_gv;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_v <= 1'b0; r_a <= '0; r_s <= '0; r_c <= '0;
            r_gv <= 1'b0; r_ga <= '0; r_gs <= '0; r_gd <= '0;
        end else begin
            if (o_ready) begin
                r_v <= i_valid && w_keep;
                r_a <= w_a[17:3];
                r_s <= w_s;
                r_c <= w_b8 ? {2{i_color[7:0]}} : i_color;
            end
            if (o_req && i_gnt) begin
                r_gv <= 1'b0;
                r_gs <= '0;
            end
            if (w_take) begin
                r_gv <= 1'b1;
                r_ga <= r_a;
                r_gs <= (r_gv && !w_away) ? (r_gs | r_s) : r_s;
                for (int k = 0; k < 8; k++)
                    if (r_s[k]) r_gd[8*k +: 8] <= r_c[8*(k & 1) +: 8];
            end
            if (i_abort) begin
                r_v  <= 1'b0;
                r_gv <= 1'b0;
            end
        end
    end
endmodule
`default_nettype wire
