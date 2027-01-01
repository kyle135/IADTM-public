//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_setup.sv
//  Module:      triangle_engine_setup
//  Description:
//      Works a triangle out once (specification, section 4): leaves it out, or hands on its corners, its
//      first and last line, and for depth, each colour, and with TEXTURE for U x W and V x W, the plane
//      {at, dx, dy} over the screen. The corners' memory is here too.
//
//      All products go through one pair of multipliers, A x B and C x D, and their sum or difference is
//      there four clocks later. All quotients come from one divider that works out a bit a clock: 55 for
//      depth, 41 for a colour, 57 for the others; a plane that is level takes one clock.
//
//      The quotient's upper bits are lost on purpose, as the specification says: r_q keeps 41, which are
//      the four bits more that "at" needs.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_setup
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Corners, written                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_corner_wr,         // Write
    input  wire  [12:0]    i_corner_adr,        // {corner, word}
    input  wire  [31:0]    i_corner_dat,        // Data
    input  wire  [3:0]     i_corner_strb,       // Byte strobes
    //------------------------------------------//---------------------------------------
    // Triangles                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_swap,              // The set is shown from now on: begin the other
    input  wire            i_tri_valid,         // A triangle waits
    output logic           o_tri_ready,         // It is taken
    input  wire  [31:0]    i_tri_a,             // TRI_A
    input  wire  [31:0]    i_tri_b,             // TRI_B
    output logic           o_busy,              // One is being worked out
    output logic           o_over,              // Pulse: it was one too many
    output logic [10:0]    o_kept,              // So many are kept
    //------------------------------------------//---------------------------------------
    // What is kept of it                       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [9:0]     o_num,               // Its place in the set
    output logic           o_edge_wr,           // Pulse: the next five are there
    output logic [95:0]    o_edge,              // Corners {ry, rx, qy, qx, py, px}
    output logic [15:0]    o_flags,             // {THROUGH, CLEAR, TEX, PRI, HOLES, ADD, TEXTURE}
    output logic [8:0]     o_y0,                // First line
    output logic [8:0]     o_y1,                // Last line
    output logic           o_plane_wr,          // Pulse: the next four are there
    output logic [2:0]     o_plane,             // 0 depth, 1 red, 2 green, 3 blue, 4 U x W, 5 V x W
    output logic [36:0]    o_at,                // At the middle of dot (0, 0)
    output logic [36:0]    o_dx,                // More to the right
    output logic [36:0]    o_dy                 // More below
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {IDLE, READ, DIFF, AREA, JUDGE, KEEP, PARTS, DELTA, NUM_X, DIV_X, NUM_Y, DIV_Y, SUM, STORE} state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    state_t             r_state;                // What is going on
    logic [2:0]         r_step;                 // Clocks in it
    logic [31:0]        r_a;                    // TRI_A
    logic [31:0]        r_b;                    // TRI_B
    logic [10:0]        r_kept;                 // Triangles in the set
    logic signed [15:0] r_x [0:2];              // Its corners
    logic signed [15:0] r_y [0:2];
    logic [15:0]        r_w [0:2];
    logic [15:0]        r_u [0:2];
    logic [15:0]        r_v [0:2];
    logic [23:0]        r_rgb [0:2];
    logic signed [16:0] r_dqx;                  // Corner 1 less corner 0
    logic signed [16:0] r_dqy;
    logic signed [16:0] r_drx;                  // Corner 2 less corner 0
    logic signed [16:0] r_dry;
    logic signed [16:0] r_px;                   // 8 less corner 0
    logic signed [16:0] r_py;
    logic signed [11:0] r_top;                  // The least y over 16
    logic signed [11:0] r_end;                  // The greatest
    logic [32:0]        r_area;                 // Twice its area
    logic [2:0]         r_plane;                // The quantity in work
    logic [31:0]        r_part [0:2];           // It, at the corners
    logic signed [32:0] r_d1;                   // At corner 1 less at corner 0
    logic signed [32:0] r_d2;                   // At corner 2 less at corner 0
    logic signed [40:0] r_ma;                   // The multipliers' inputs
    logic signed [16:0] r_mb;
    logic signed [40:0] r_mc;
    logic signed [16:0] r_md;
    logic               r_sub;                  // The difference, not the sum
    logic [1:0]         r_sub_on;               // On its way
    logic signed [57:0] r_p1 [0:1];             // Products
    logic signed [57:0] r_p2 [0:1];
    logic signed [58:0] r_sum;                  // And together
    logic               r_neg;                  // The quotient is negative
    logic               r_load;                 // The dividend is to be taken
    logic [48:0]        r_size;                 // Its size
    logic [56:0]        r_num;                  // What is left of it, the next bit at the top
    logic [32:0]        r_rem;                  // The remainder
    logic [40:0]        r_q;                    // The quotient so far
    logic [5:0]         r_bits;                 // Bits still to come
    logic [40:0]        r_dx;                   // The steps, with four bits more
    logic [40:0]        r_dy;

    // Combinational signals
    logic [10:0]        c_corner;               // The corner to read
    logic               c_read;
    logic               c_ready;                // r_sum is what was asked for
    logic [33:0]        c_try;                  // The remainder with the next bit, less the area
    logic [40:0]        c_q;                    // The quotient with its sign
    logic               c_textures;             // It has the two planes for a texture
    logic [31:0]        c_part [0:2];           // Depth or a colour at the corners
    logic [36:0]        c_base;                 // The value at corner 0, in its place
    logic signed [15:0] c_top;
    logic signed [15:0] c_end;
    logic [58:0]        c_abs;                  // The size of r_sum

    // Wire / connectivity signals
    wire  [31:0]        w_xy;                   // The corners' memory
    wire  [15:0]        w_w;
    wire  [31:0]        w_uv;
    wire  [23:0]        w_rgb;
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused     = &{1'b0, r_a[24:22], r_b[31:23], r_b[15:11], c_abs[58:49], c_try[33], r_sum[58:41]};
    assign o_tri_ready  = (r_state == IDLE);
    assign o_busy       = (r_state != IDLE);
    assign o_kept       = r_kept;
    assign o_num        = r_kept[9:0];
    assign o_edge       = {r_y[2], r_x[2], r_y[1], r_x[1], r_y[0], r_x[0]};
    assign o_flags      = {r_b[22], r_a[24:22], r_b[21:16], r_a[27:25], r_a[28], r_a[30], r_a[31]};
    assign o_y0         = r_top[11] ? 9'd0 : r_top[8:0];
    assign o_y1         = (r_end > 12'sd479) ? 9'd479 : r_end[8:0];
    assign o_plane      = r_plane;
    assign o_dx         = r_dx[36:0];
    assign o_dy         = r_dy[36:0];
    assign o_edge_wr    = (r_state == KEEP) && !r_end[11] && (r_top <= 12'sd479) && !r_kept[10];
    assign o_over       = (r_state == KEEP) && !r_end[11] && (r_top <= 12'sd479) && r_kept[10];
    assign o_plane_wr   = (r_state == STORE);
    assign c_textures   = r_a[31];

    assign c_read       = (r_state == READ);
    assign c_corner     = (r_step == 3'd0) ? r_a[10:0] : (r_step == 3'd1) ? r_a[21:11] : r_b[10:0];
    assign c_ready      = (r_step == 3'd3);

    // The least and the greatest y
    always_comb begin : EXTENT
        c_top = r_y[0];
        c_end = r_y[0];
        for (int i = 1; i < 3; i++) begin
            if (r_y[i] < c_top) c_top = r_y[i];
            if (r_y[i] > c_end) c_end = r_y[i];
        end
    end : EXTENT

    always_comb begin : AT_THE_CORNERS
        for (int i = 0; i < 3; i++)
            unique case (r_plane)
                3'd0:    c_part[i] = 32'(r_w[i]);
                3'd1:    c_part[i] = 32'(r_rgb[i][23:16]);
                3'd2:    c_part[i] = 32'(r_rgb[i][15:8]);
                default: c_part[i] = 32'(r_rgb[i][7:0]);
            endcase
    end : AT_THE_CORNERS

    // The divider
    assign c_abs        = r_sum[58] ? -r_sum : r_sum;
    assign c_try        = {r_rem, r_num[56]} - {1'b0, r_area};
    assign c_q          = r_neg ? -r_q : r_q;

    // The value at corner 0 with so many bits after the point: 18, 12 or 4
    assign c_base       = (r_plane == 3'd0) ? {3'd0, r_part[0][15:0], 18'd0} :
                          (r_plane <= 3'd3) ? {17'd0, r_part[0][7:0], 12'd0} : {1'b0, r_part[0], 4'd0};
    assign o_at         = c_base + r_sum[40:4];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : MULTIPLY
        r_p1[0]  <= r_ma * r_mb;
        r_p1[1]  <= r_mc * r_md;
        r_p2     <= r_p1;
        r_sub_on <= {r_sub_on[0], r_sub};
        r_sum    <= r_sub_on[1] ? 59'(r_p2[0]) - 59'(r_p2[1]) : 59'(r_p2[0]) + 59'(r_p2[1]);
    end : MULTIPLY

    // DIV_X and DIV_Y: the first clock takes the dividend's size, the second puts it in its place
    always_ff @(posedge i_clk) begin : DIVIDE
        if (((r_state == NUM_X) || (r_state == NUM_Y)) && c_ready) begin
            r_neg  <= r_sum[58];
            r_size <= c_abs[48:0];
            r_load <= 1'b1;
        end
        else if (r_load) begin
            r_load <= 1'b0;
            r_rem  <= '0;
            r_q    <= '0;
            r_num  <= (r_plane == 3'd0) ? {r_size[32:0], 24'd0} : (r_plane <= 3'd3) ? {r_size[24:0], 32'd0} : {r_size, 8'd0};
            r_bits <= (r_size == '0) ? 6'd0 : (r_plane == 3'd0) ? 6'd55 : (r_plane <= 3'd3) ? 6'd41 : 6'd57;
        end
        else if (r_bits != 6'd0) begin
            r_rem  <= c_try[33] ? {r_rem[31:0], r_num[56]} : c_try[32:0];
            r_q    <= {r_q[39:0], !c_try[33]};
            r_num  <= {r_num[55:0], 1'b0};
            r_bits <= r_bits - 6'd1;
        end
        if (!i_rst_n) begin
            r_load <= 1'b0;
            r_bits <= '0;
        end
    end : DIVIDE

    always_ff @(posedge i_clk) begin : STEPS
        r_step <= r_step + 3'd1;
        unique case (r_state)
            IDLE: begin
                r_step <= '0;
                r_a    <= i_tri_a;
                r_b    <= i_tri_b;
                if (i_tri_valid) r_state <= READ;
            end
            // The memory answers a clock after it is asked
            READ: begin
                if (r_step != 3'd0) begin
                    {r_x[2], r_y[2]} <= w_xy;
                    r_w[2]           <= w_w;
                    {r_u[2], r_v[2]} <= w_uv;
                    r_rgb[2]         <= w_rgb;
                    for (int i = 0; i < 2; i++) begin
                        r_x[i]   <= r_x[i+1];
                        r_y[i]   <= r_y[i+1];
                        r_w[i]   <= r_w[i+1];
                        r_u[i]   <= r_u[i+1];
                        r_v[i]   <= r_v[i+1];
                        r_rgb[i] <= r_rgb[i+1];
                    end
                end
                if (r_step == 3'd3) begin
                    r_step  <= '0;
                    r_state <= DIFF;
                end
            end
            DIFF: begin
                r_dqx <= 17'(r_x[1]) - 17'(r_x[0]);
                r_dqy <= 17'(r_y[1]) - 17'(r_y[0]);
                r_drx <= 17'(r_x[2]) - 17'(r_x[0]);
                r_dry <= 17'(r_y[2]) - 17'(r_y[0]);
                r_px  <= 17'sd8 - 17'(r_x[0]);
                r_py  <= 17'sd8 - 17'(r_y[0]);
                r_top <= c_top[15:4];
                r_end <= c_end[15:4];
                if (r_step == 3'd1) begin
                    r_ma    <= 41'(r_dqx);
                    r_mb    <= r_dry;
                    r_mc    <= 41'(r_drx);
                    r_md    <= r_dqy;
                    r_sub   <= 1'b1;
                    r_step  <= '0;
                    r_state <= AREA;
                end
            end
            AREA: if (c_ready) r_state <= JUDGE;
            JUDGE: begin
                r_area  <= c_abs[32:0];
                r_plane <= '0;
                r_state <= KEEP;
                if (r_sum == '0) r_state <= IDLE;
                else if (r_sum[58]) begin
                    if (!r_a[29]) r_state <= IDLE;
                    // Seen from behind: corners 1 and 2 change places
                    r_x[1]   <= r_x[2];
                    r_x[2]   <= r_x[1];
                    r_y[1]   <= r_y[2];
                    r_y[2]   <= r_y[1];
                    r_w[1]   <= r_w[2];
                    r_w[2]   <= r_w[1];
                    r_u[1]   <= r_u[2];
                    r_u[2]   <= r_u[1];
                    r_v[1]   <= r_v[2];
                    r_v[2]   <= r_v[1];
                    r_rgb[1] <= r_rgb[2];
                    r_rgb[2] <= r_rgb[1];
                    r_dqx    <= r_drx;
                    r_drx    <= r_dqx;
                    r_dqy    <= r_dry;
                    r_dry    <= r_dqy;
                end
            end
            KEEP: begin
                r_step  <= '0;
                r_state <= o_edge_wr ? PARTS : IDLE;
            end
            // Depth and colours are there; U x W and V x W have to be worked out, one after the other
            PARTS: begin
                r_sub <= 1'b0;
                r_mc  <= '0;
                if (r_step <= 3'd2) begin
                    r_ma <= (r_plane == 3'd4) ? 41'({1'b0, r_u[r_step[1:0]]}) : 41'({1'b0, r_v[r_step[1:0]]});
                    r_mb <= {1'b0, r_w[r_step[1:0]]};
                end
                if (r_plane <= 3'd3) r_part <= c_part;
                else begin
                    r_part[2] <= r_sum[31:0];
                    r_part[1] <= r_part[2];
                    r_part[0] <= r_part[1];
                end
                if ((r_plane <= 3'd3) || (r_step == 3'd6)) begin
                    r_step  <= '0;
                    r_state <= DELTA;
                end
            end
            DELTA: begin
                r_d1 <= $signed({1'b0, r_part[1]}) - $signed({1'b0, r_part[0]});
                r_d2 <= $signed({1'b0, r_part[2]}) - $signed({1'b0, r_part[0]});
                if (r_step == 3'd1) begin
                    r_ma    <= 41'(r_d1);
                    r_mb    <= r_dry;
                    r_mc    <= 41'(r_d2);
                    r_md    <= r_dqy;
                    r_sub   <= 1'b1;
                    r_step  <= '0;
                    r_state <= NUM_X;
                end
            end
            NUM_X: if (c_ready) r_state <= DIV_X;
            DIV_X: if (!r_load && (r_bits == 6'd0)) begin
                r_dx    <= c_q;
                r_ma    <= 41'(r_d2);
                r_mb    <= r_dqx;
                r_mc    <= 41'(r_d1);
                r_md    <= r_drx;
                r_step  <= '0;
                r_state <= NUM_Y;
            end
            NUM_Y: if (c_ready) r_state <= DIV_Y;
            DIV_Y: if (!r_load && (r_bits == 6'd0)) begin
                r_dy    <= c_q;
                r_ma    <= r_dx;
                r_mb    <= r_px;
                r_mc    <= c_q;
                r_md    <= r_py;
                r_sub   <= 1'b0;
                r_step  <= '0;
                r_state <= SUM;
            end
            SUM: if (c_ready) r_state <= STORE;
            STORE: begin
                r_step  <= '0;
                r_plane <= r_plane + 3'd1;
                r_state <= PARTS;
                if (r_plane == (c_textures ? 3'd5 : 3'd3)) begin
                    r_kept  <= r_kept + 11'd1;
                    r_state <= IDLE;
                end
            end
            default: r_state <= IDLE;
        endcase
        if (i_swap) r_kept <= '0;
        if (!i_rst_n) begin
            r_state <= IDLE;
            r_step  <= '0;
            r_kept  <= '0;
        end
    end : STEPS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Corners: X and Y
    simple_dual_port_memory #(.D(32), .N(2048), .A(11))
    u_place (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_corner_adr[12:2]), .i_wena(i_corner_wr && (i_corner_adr[1:0] == 2'd0)),
        .i_wstrb(i_corner_strb), .i_wdat(i_corner_dat), .i_radr(c_corner), .i_rena(c_read), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_xy));
    // W
    simple_dual_port_memory #(.D(16), .N(2048), .A(11))
    u_depth (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_corner_adr[12:2]), .i_wena(i_corner_wr && (i_corner_adr[1:0] == 2'd1)),
        .i_wstrb(i_corner_strb[3:2]), .i_wdat(i_corner_dat[31:16]), .i_radr(c_corner), .i_rena(c_read), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_w));
    // U and V
    simple_dual_port_memory #(.D(32), .N(2048), .A(11))
    u_texture (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_corner_adr[12:2]), .i_wena(i_corner_wr && (i_corner_adr[1:0] == 2'd2)),
        .i_wstrb(i_corner_strb), .i_wdat(i_corner_dat), .i_radr(c_corner), .i_rena(c_read), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_uv));
    // RGB
    simple_dual_port_memory #(.D(24), .N(2048), .A(11))
    u_color (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_corner_adr[12:2]), .i_wena(i_corner_wr && (i_corner_adr[1:0] == 2'd3)),
        .i_wstrb(i_corner_strb[2:0]), .i_wdat(i_corner_dat[23:0]), .i_radr(c_corner), .i_rena(c_read), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_rgb));

endmodule : triangle_engine_setup
`default_nettype wire
