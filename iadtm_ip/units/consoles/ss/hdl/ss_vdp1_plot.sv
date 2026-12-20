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
//      Colour calculation (step 5; manual 6.3), with 16 bits a dot only:
//        0 replace, 2 half-luminance, 4 Gouraud, 6 both: from the dot's colour and shade alone
//        1 shadow: a dot already there with its MSB set is halved, others are left
//        3 half-transparency, 7 with Gouraud: the average with a dot already there whose MSB is set
//        5 as 4 (VERIFY D)
//      MSB on sets the MSB of the dot already there (bit 7 with 8 bits a dot, VERIFY K).
//
//      Dots in the same 64 bits are gathered, the later over the earlier, and written when a dot
//      elsewhere comes, or with i_flush. Where the dot already there counts, the 64 bits are read
//      first; their reads wait while i_rhold (another reader's data is on its way), and o_rbusy
//      tells that one of them is. o_empty: nothing is left to write and no read is on its way.
//      i_abort drops what there is.
//  Date:        2026-12-20 (step 5: colour calculation)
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
    input  wire  [14:0]         i_shade,        // Gouraud: RGB, 16 the middle
    // Colour calculation, steady while there are dots
    input  wire  [2:0]          i_calc,
    input  wire                 i_mon,
    // Memory port client (ss_vdp1_mem): single beats
    input  wire                 i_rhold,
    output logic                o_rbusy,
    output logic                o_req,
    output logic                o_we,
    output logic [19:3]         o_adr,
    output logic [63:0]         o_wdat,
    output logic [7:0]          o_wstrb,
    input  wire                 i_gnt,
    input  wire                 i_rvalid,
    input  wire  [63:0]         i_rdat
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

    // The colour from the dot alone: Gouraud, then half-luminance
    wire        w_back = i_mon || (!w_b8 && (i_calc == 3'd1 || i_calc == 3'd3 || i_calc == 3'd7));
    logic [15:0] w_c;
    logic [6:0] v_g;
    always_comb begin
        w_c = i_color;
        v_g = '0;
        if (!w_b8 && !i_mon) begin
            for (int k = 0; k < 3; k++) begin
                v_g = {2'b00, i_color[5*k +: 5]};
                if (i_calc[2]) begin
                    v_g = v_g + {2'b00, i_shade[5*k +: 5]} - 7'd16;
                    if (v_g[6])           v_g = 7'd0;
                    else if (v_g > 7'd31) v_g = 7'd31;
                end
                if (i_calc == 3'd2 || i_calc == 3'd6) v_g = v_g >> 1;
                w_c[5*k +: 5] = v_g[4:0];
            end
        end
    end

    // the dot, placed
    logic        r_v;
    logic [17:3] r_a;
    logic [2:0]  r_p;                           // its byte in the 64 bits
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

    logic        r_rd;                          // a read of r_a is on its way

    // The dot against the one already there
    wire  [15:0] w_old  = r_gd[63 - 16 * 32'(r_p[2:1]) -: 16];
    wire  [7:0]  w_old8 = r_gd[63 - 8 * 32'(r_p) -: 8];
    logic [15:0] w_new;
    logic        w_put;
    always_comb begin
        w_new = r_c;
        w_put = 1'b1;
        if (i_mon) begin
            w_new = w_b8 ? {2{w_old8 | 8'h80}} : w_old | 16'h8000;
        end else if (w_back) begin
            if (i_calc == 3'd1) begin
                w_new = {1'b1, w_old[15:1] & 15'h3DEF};
                w_put = w_old[15];
            end else if (w_old[15]) begin
                for (int k = 0; k < 3; k++)
                    w_new[5*k +: 5] = 5'(({1'b0, r_c[5*k +: 5]} + {1'b0, w_old[5*k +: 5]}) >> 1);
            end
        end
    end

    wire w_away = r_v && r_a != r_ga;           // the placed dot is elsewhere
    wire w_out  = r_gv && (w_away || (i_flush && !r_v));
    wire w_drop = w_out && r_gs == '0;          // nothing in it was written
    wire w_wreq = w_out && r_gs != '0;
    wire w_rreq = w_back && r_v && !r_gv && !r_rd && !i_rhold;
    wire w_take = w_back ? (r_v && r_gv && !w_away) : (r_v && (!r_gv || !w_away || i_gnt));
    assign o_ready = !r_v || w_take;
    assign o_req   = (w_wreq || w_rreq) && !i_abort;
    assign o_we    = w_wreq;
    assign o_adr   = {1'b1, i_buf, w_wreq ? r_ga : r_a};
    assign o_wdat  = r_gd;
    assign o_wstrb = r_gs;
    assign o_empty = !r_v && !r_gv && !r_rd;
    assign o_rbusy = r_rd;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_v <= 1'b0; r_a <= '0; r_p <= '0; r_s <= '0; r_c <= '0; r_rd <= 1'b0;
            r_gv <= 1'b0; r_ga <= '0; r_gs <= '0; r_gd <= '0;
        end else begin
            if (o_ready) begin
                r_v <= i_valid && w_keep;
                r_a <= w_a[17:3];
                r_p <= w_a[2:0];
                r_s <= w_s;
                r_c <= w_b8 ? {2{w_c[7:0]}} : w_c;
            end
            if ((o_req && o_we && i_gnt) || w_drop) begin
                r_gv <= 1'b0;
                r_gs <= '0;
            end
            if (o_req && !o_we && i_gnt) r_rd <= 1'b1;
            if (r_rd && i_rvalid) begin         // the 64 bits already there
                r_rd <= 1'b0;
                r_gv <= !i_abort;
                r_ga <= r_a;
                r_gs <= '0;
                r_gd <= i_rdat;
            end
            if (w_take && w_put) begin
                r_gv <= 1'b1;
                r_ga <= r_a;
                r_gs <= (r_gv && !w_away) ? (r_gs | r_s) : r_s;
                for (int k = 0; k < 8; k++)
                    if (r_s[k]) r_gd[8*k +: 8] <= w_new[8*(k & 1) +: 8];
            end
            if (i_abort) begin
                r_v  <= 1'b0;
                r_gv <= 1'b0;
            end
        end
    end
endmodule
`default_nettype wire
