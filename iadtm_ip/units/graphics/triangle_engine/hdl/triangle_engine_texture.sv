//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_texture.sv
//  Module:      triangle_engine_texture
//  Description:
//      Between the walk and the line: gives a dot its texel's colour (specification, section 6, steps 2 and
//      3). Dots without a texture pass through too, so all stay in order.
//
//      FIRST LOOK: a dot that is hidden already ends here and fetches nothing. The walk has looked too, but that may be
//      long ago if the dots had to wait. The line compares again.
//
//      DIVIDE: U x W and V x W over W, two dividers in a row of 12 steps. The specification's quotient has 16
//      bits and drops the lowest 4; here the dividend drops them, which gives the same 12. r_far keeps to its
//      65,535 where the quotient is larger; inside a triangle the steps come to that by themselves.
//
//      PLACE: the texture's address and size, then the row of 64 texels and the texel in it. The dots
//      then wait in a first queue. The divider can't stop, so the walk sends only as many as there is room for.
//
//      LOOK UP: 128 rows are kept, two for each lowest 6 bits of their number. A miss takes over the one used
//      longer ago and asks for its row at once; the dots go on into a second queue, so up to 8 reads are on
//      their way while others are drawn. A row goes straight into its place. So a miss waits here while a dot in
//      the second queue still needs what is there: r_used has the last one to use each place. Whether one does
//      is found out in a clock of its own (r_free), so each miss takes two; for timing.
//
//      LEAVE: a dot whose row was a miss waits for it; those behind that need the same row then find it. Two dots
//      of one column leave at least four clocks apart, so that the second finds in the line what the first
//      has written.
//
//      A line that is over (i_stop) drops its dots. Reads that are out still go to their places, since the tags
//      say so, and no dot leaves until they are in. i_frame_go forgets all rows, so textures may
//      change after it.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_texture
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_stop,              // The line is over, finished or not
    input  wire            i_frame_go,          // With i_stop: textures may change now
    output logic           o_busy,              // There are dots still to come
    //------------------------------------------//---------------------------------------
    // Tables                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_table_wr,          // Write a texture
    input  wire  [5:0]     i_table_num,         // Which
    input  wire  [31:0]    i_table_dat,         // {address 31:6, log2 of the width less 3, of the height less 3}
    input  wire            i_color_wr,          // Write a colour
    input  wire  [7:0]     i_color_adr,         // Which
    input  wire  [23:0]    i_color_dat,         // {R, G, B}
    //------------------------------------------//---------------------------------------
    // Dots from the walk                       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_ready,             // The walk may go on
    input  wire            i_valid,             // A dot, from a clock in which it might
    input  wire  [9:0]     i_x,                 // Its column
    input  wire  [19:0]    i_w,                 // Its depth, larger is nearer
    input  wire  [31:0]    i_uw,                // U x W without its 4 lowest bits, not below 0
    input  wire  [31:0]    i_vw,                // V x W, the same
    input  wire  [23:0]    i_rgb,               // {R, G, B}
    input  wire            i_add,               // ADD
    input  wire  [2:0]     i_clear,             // CLEAR
    input  wire  [2:0]     i_pri,               // PRI
    input  wire            i_texture,           // TEXTURE
    input  wire            i_holes,             // HOLES
    input  wire            i_through,           // THROUGH
    input  wire  [5:0]     i_tex,               // TEX
    input  wire  [19:0]    i_there,             // A clock later: the depth in its column
    //------------------------------------------//---------------------------------------
    // Dots to the line                         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [19:0]    o_early_w,           // Five clocks before o_valid: the dot's depth,
    output logic           o_early_through,     // and THROUGH, for the fog
    output logic           o_valid,             // A dot
    output logic [9:0]     o_x,                 // As they came,
    output logic [19:0]    o_w,
    output logic [23:0]    o_rgb,               // but this times the texel's colour
    output logic           o_add,
    output logic [2:0]     o_clear,
    output logic [2:0]     o_pri,
    //------------------------------------------//---------------------------------------
    // What happened                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_fetch,             // Pulse: a row is asked for
    output logic           o_error,             // Pulse: a read was answered with an error
    //------------------------------------------//---------------------------------------
    // AXI read master                          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]    o_araddr,            // Aligned to 64 bytes: 8 beats of 8, INCR, one ID
    output logic           o_arvalid,
    input  wire            i_arready,
    input  wire  [63:0]    i_rdata,             // Always taken
    input  wire  [1:0]     i_rresp,
    input  wire            i_rvalid
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int DEEP  = 12;                  // Bits of a quotient
    localparam int FIRST = 32;                  // Dots from the walk to the first queue's end
    localparam int READS = 8;                   // On their way

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic [9:0]  x;
        logic [23:0] rgb;
        logic        add;
        logic [2:0]  clear;
        logic [2:0]  pri;
        logic        texture;
        logic        holes;
        logic        through;
    } dot_t;
    typedef struct packed {                     // In the first queue
        dot_t        dot;
        logic [19:0] w;
        logic [25:0] row;                       // The texel's address over 64
        logic [5:0]  low;                       // and the rest
    } place_t;
    typedef struct packed {                     // In the second queue
        dot_t        dot;
        logic [19:0] w;
        logic        miss;                      // It comes with the oldest read
        logic [6:0]  slot;                      // Where its row is kept
        logic [5:0]  low;
    } wait_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Memories that are read in the same clock
    (* ram_style = "distributed" *) logic [31:0]                r_table [0:63];
    (* ram_style = "distributed" *) logic [$bits(place_t)-1:0]  r_first [0:FIRST-1];
    (* ram_style = "distributed" *) logic [$bits(wait_t)-1:0]   r_second [0:63];
    (* ram_style = "distributed" *) logic [19:0]                r_tag0 [0:63];      // The upper part of a row's number
    (* ram_style = "distributed" *) logic [19:0]                r_tag1 [0:63];
    (* ram_style = "distributed" *) logic [6:0]                 r_used0 [0:63];     // r_put of the last dot to use it
    (* ram_style = "distributed" *) logic [6:0]                 r_used1 [0:63];
    (* ram_style = "distributed" *) logic [32:0]                r_reads [0:READS-1];// {row, slot}

    // Registered signals (flip-flop outputs)
    logic [5:0]         r_room;                 // So many more dots may come
    logic               r1_valid;               // First look
    dot_t               r1_dot;
    logic [19:0]        r1_w;
    logic [31:0]        r1_n [0:1];
    logic [5:0]         r1_tex;
    logic [DEEP:0]      r_on;                   // Division: a dot is at this step
    dot_t               r_dots [0:DEEP];
    logic [5:0]         r_tex [0:DEEP];
    logic [19:0]        r_den [0:DEEP];         // W
    logic [19:0]        r_rem [0:1][0:DEEP];    // The remainders
    logic [11:0]        r_bits [0:1][0:DEEP];   // The bits that come, then the quotient's
    logic [DEEP:0]      r_far [0:1];            // The quotient is too large
    logic [2:0]         r_place_on;             // Place: a dot is at the texture's data, the texel, the row
    dot_t               r_place_dot [0:2];
    logic [19:0]        r_place_w [0:2];
    logic [31:0]        rt_table;
    logic [9:0]         rt_uv [0:1];
    logic [25:0]        rp_row;
    logic [19:0]        rp_texel;
    logic [25:0]        rr_row;
    logic [5:0]         rr_low;
    logic [5:0]         r_first_put;            // The first queue's ends, a bit more than an address
    logic [5:0]         r_first_get;
    logic               rk_valid;               // Look up
    place_t             rk;
    logic [1:0]         r_free;                 // It was there a clock ago too, and then nobody needed what is kept there
    logic               r_took;                 // c_next, a clock later
    logic [63:0]        r_has [0:1];            // A row is kept there
    logic [63:0]        r_older;                // Which of the two was used longer ago
    logic [6:0]         r_put;                  // The second queue's ends
    logic [6:0]         r_get;
    logic [6:0]         r_left;                 // Dots that have left: r_get, less the one below
    logic               rh_valid;               // The oldest dot
    wait_t              rh;
    logic [2:0]         r_near_on;              // Those that have just left
    logic [9:0]         r_near [0:2];
    logic [3:0]         r_new;                  // Reads: the next one's place,
    logic [3:0]         r_ask;                  // the next to be asked for,
    logic [3:0]         r_come;                 // the next to come in,
    logic [3:0]         r_keep;                 // and the next that a dot waits for
    logic [3:0]         r_orphans;              // The oldest so many have no dot any more
    logic [2:0]         r_beat;                 // Beat to come
    logic [4:0]         r_out_on;               // Colour: a dot is at the row, texel, colour, factors, product
    dot_t               r_out_dot [0:4];
    logic [19:0]        r_out_w [0:4];
    logic [2:0]         r_out_low;
    logic [7:0]         r_texel;
    logic [23:0]        r_factor;
    logic [15:0]        r_product [0:2];

    // Combinational signals
    logic               c_pass;                 // It isn't hidden yet
    logic               c_drop;
    logic [20:0]        c_try [0:1][0:DEEP-1];
    logic [9:0]         c_uv [0:1];             // The texel, repeated at the texture's size
    logic [9:0]         c_mask [0:1];
    logic               c_next;                 // Look up takes a dot from the first queue
    logic [5:0]         c_set;
    logic [1:0]         c_hit;
    logic [1:0]         c_held;                 // A dot in the second queue still needs it
    logic               c_way;
    logic               c_miss;
    logic               c_go;                   // The dot goes into the second queue
    logic               c_here;                 // The oldest read has come in
    logic               c_leave;                // The oldest dot leaves
    logic               c_ask;
    logic               c_fetch;                // A row will be asked for

    // Wire / connectivity signals
    wire  [64:0]        w_row;                  // {error, 8 texels}
    wire  [23:0]        w_color;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_pass      = r1_valid && (r1_w > i_there);
    assign c_drop      = r1_valid && !c_pass;

    always_comb begin : DIVISION
        for (int k = 0; k < 2; k++)
            for (int i = 0; i < DEEP; i++) c_try[k][i] = {r_rem[k][i], r_bits[k][i][11]} - {1'b0, r_den[i]};
    end : DIVISION

    always_comb begin : REPEAT
        for (int i = 0; i < 10; i++) begin
            c_mask[0][i] = (4'(i) < 4'd3 + {1'b0, rt_table[5:3]});
            c_mask[1][i] = (4'(i) < 4'd3 + {1'b0, rt_table[2:0]});
        end
        c_uv[0] = rt_uv[0] & c_mask[0];
        c_uv[1] = rt_uv[1] & c_mask[1];
    end : REPEAT

    // Look up. A place that holds nothing isn't needed by anybody
    assign c_next      = (r_first_put != r_first_get) && (!rk_valid || c_go);
    assign c_set       = rk.row[5:0];
    assign c_hit[0]    = r_has[0][c_set] && (r_tag0[c_set] == rk.row[25:6]);
    assign c_hit[1]    = r_has[1][c_set] && (r_tag1[c_set] == rk.row[25:6]);
    assign c_held[0]   = r_has[0][c_set] && (7'(r_used0[c_set] - r_left) < 7'(r_put - r_left));
    assign c_held[1]   = r_has[1][c_set] && (7'(r_used1[c_set] - r_left) < 7'(r_put - r_left));
    assign c_way       = c_hit[1] || (!c_hit[0] && r_older[c_set]);
    assign c_miss      = rk.dot.texture && (c_hit == 2'b00);
    assign c_go        = rk_valid && !i_stop && (7'(r_put - r_left) != 7'd64) &&
                         (!c_miss || (r_free[r_older[c_set]] && (4'(r_new - r_keep) != 4'(READS))));

    // Leave
    assign c_here      = (r_come != r_keep);
    assign c_leave     = rh_valid && !i_stop && (r_orphans == 4'd0) && (!rh.miss || c_here) &&
                         !((r_near_on[0] && (r_near[0] == rh.dot.x)) || (r_near_on[1] && (r_near[1] == rh.dot.x)) || (r_near_on[2] && (r_near[2] == rh.dot.x)));
    assign o_busy      = (r_room != 6'(FIRST)) || rk_valid || (r_put != r_left) || (r_out_on != '0) || o_valid;

    assign o_early_w       = r_out_w[0];
    assign o_early_through = r_out_dot[0].through;

    // Reads
    // Only when none waits, so that i_arready, which comes from far away, reaches no more than o_arvalid
    assign c_ask       = (r_ask != r_new) && !o_arvalid;
    assign c_fetch     = c_go && c_miss;
    assign o_error     = i_rvalid && (i_rresp != 2'b00);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Three dots may be on their way here that r_room doesn't know of. Room is given back a clock late, for timing
    always_ff @(posedge i_clk) begin : ROOM
        if (!i_rst_n || i_stop) begin
            r_room  <= 6'(FIRST);
            r_took  <= 1'b0;
            o_ready <= 1'b1;
        end
        else begin
            r_room  <= r_room - 6'(i_valid) + 6'(c_drop) + 6'(r_took);
            r_took  <= c_next;
            o_ready <= (r_room > 6'd2);
        end
    end : ROOM

    always_ff @(posedge i_clk) begin : WAY_IN
        r1_valid   <= i_valid;
        r1_dot     <= '{x: i_x, rgb: i_rgb, add: i_add, clear: i_clear, pri: i_pri, texture: i_texture, holes: i_holes, through: i_through};
        r1_w       <= i_w;
        r1_n[0]    <= i_uw;
        r1_n[1]    <= i_vw;
        r1_tex     <= i_tex;
        r_on       <= {r_on[DEEP-1:0], c_pass};
        r_dots[0]  <= r1_dot;
        r_tex[0]   <= r1_tex;
        r_den[0]   <= r1_w;
        for (int k = 0; k < 2; k++) begin
            r_rem[k][0]  <= r1_n[k][31:12];
            r_bits[k][0] <= r1_n[k][11:0];
            r_far[k][0]  <= (r1_n[k][31:12] >= r1_w);
        end
        for (int i = 0; i < DEEP; i++) begin
            r_dots[i+1] <= r_dots[i];
            r_tex[i+1]  <= r_tex[i];
            r_den[i+1]  <= r_den[i];
            for (int k = 0; k < 2; k++) begin
                r_rem[k][i+1]  <= c_try[k][i][20] ? {r_rem[k][i][18:0], r_bits[k][i][11]} : c_try[k][i][19:0];
                r_bits[k][i+1] <= {r_bits[k][i][10:0], !c_try[k][i][20]};
                r_far[k][i+1]  <= r_far[k][i];
            end
        end
        // The texture's data; the texel in it; its address. Of the quotient 10 bits are enough, the largest width
        r_place_on     <= {r_place_on[1:0], r_on[DEEP]};
        r_place_dot[0] <= r_dots[DEEP];
        r_place_w[0]   <= r_den[DEEP];
        for (int i = 0; i < 2; i++) begin
            r_place_dot[i+1] <= r_place_dot[i];
            r_place_w[i+1]   <= r_place_w[i];
        end
        rt_table   <= r_table[r_tex[DEEP]];
        for (int k = 0; k < 2; k++) rt_uv[k] <= r_far[k][DEEP] ? 10'h3FF : r_bits[k][DEEP][9:0];
        rp_row     <= rt_table[31:6];
        rp_texel   <= (20'(c_uv[1]) << (4'd3 + {1'b0, rt_table[5:3]})) | 20'(c_uv[0]);
        rr_row     <= rp_row + 26'(rp_texel[19:6]);
        rr_low     <= rp_texel[5:0];
        if (i_table_wr) r_table[i_table_num] <= i_table_dat;
        if (!i_rst_n || i_stop) begin
            r1_valid   <= 1'b0;
            r_on       <= '0;
            r_place_on <= '0;
        end
    end : WAY_IN

    always_ff @(posedge i_clk) begin : LOOK_UP
        if (r_place_on[2]) r_first[r_first_put[4:0]] <= {r_place_dot[2], r_place_w[2], rr_row, rr_low};
        if (c_next) rk <= r_first[r_first_get[4:0]];
        // While a dot stays, only r_left moves, so what isn't needed any more won't be again
        r_free <= {2{rk_valid && !c_go && !i_stop && i_rst_n}} & ~c_held;
        if (c_go) begin
            r_second[r_put[5:0]] <= {rk.dot, rk.w, c_miss, c_way, c_set, rk.low};
            if (rk.dot.texture) begin
                r_older[c_set] <= !c_way;
                if (c_way) r_used1[c_set] <= r_put;
                else       r_used0[c_set] <= r_put;
            end
            if (c_miss) begin
                r_has[c_way][c_set] <= 1'b1;
                if (c_way) r_tag1[c_set] <= rk.row[25:6];
                else       r_tag0[c_set] <= rk.row[25:6];
                r_reads[r_new[2:0]] <= {rk.row, c_way, c_set};
            end
        end
        if (!i_rst_n || i_frame_go) begin
            r_has[0] <= '0;
            r_has[1] <= '0;
        end
        if (!i_rst_n) r_older <= '0;
        if (!i_rst_n || i_stop) begin
            r_first_put <= '0;
            r_first_get <= '0;
            rk_valid    <= 1'b0;
            r_put       <= '0;
        end
        else begin
            if (r_place_on[2]) r_first_put <= r_first_put + 6'd1;
            if (c_next)        r_first_get <= r_first_get + 6'd1;
            if (c_next)        rk_valid    <= 1'b1;
            else if (c_go)     rk_valid    <= 1'b0;
            if (c_go)          r_put       <= r_put + 7'd1;
        end
    end : LOOK_UP

    always_ff @(posedge i_clk) begin : LEAVE
        if (!rh_valid || c_leave) rh <= r_second[r_get[5:0]];
        r_near_on <= {r_near_on[1:0], c_leave};
        r_near[0] <= rh.dot.x;
        r_near[1] <= r_near[0];
        r_near[2] <= r_near[1];
        if (!i_rst_n || i_stop) begin
            r_get     <= '0;
            r_left    <= '0;
            rh_valid  <= 1'b0;
            r_near_on <= '0;
        end
        else begin
            if (!rh_valid || c_leave) begin
                rh_valid <= (r_get != r_put);
                if (r_get != r_put) r_get <= r_get + 7'd1;
            end
            if (c_leave) r_left <= r_left + 7'd1;
        end
    end : LEAVE

    always_ff @(posedge i_clk) begin : READING
        o_fetch <= c_fetch && i_rst_n;
        if (c_ask) o_araddr <= {r_reads[r_ask[2:0]][32:7], 6'd0};
        if (!i_rst_n) begin
            r_new     <= '0;
            r_ask     <= '0;
            r_come    <= '0;
            r_keep    <= '0;
            r_orphans <= '0;
            r_beat    <= '0;
            o_arvalid <= 1'b0;
        end
        else begin
            if (c_fetch) r_new <= r_new + 4'd1;
            if (c_ask) begin
                r_ask     <= r_ask + 4'd1;
                o_arvalid <= 1'b1;
            end
            else if (i_arready) o_arvalid <= 1'b0;
            if (i_rvalid) begin
                r_beat <= r_beat + 3'd1;
                if (r_beat == 3'd7) r_come <= r_come + 4'd1;
            end
            // With i_stop all that are asked for lose their dots
            if (i_stop) r_orphans <= r_new - r_keep;
            else if (c_here && (r_orphans != 4'd0)) begin
                r_orphans <= r_orphans - 4'd1;
                r_keep    <= r_keep + 4'd1;
            end
            else if (c_leave && rh.miss) r_keep <= r_keep + 4'd1;
        end
    end : READING

    // 128 is a texel's 1, for a dot that has none
    always_ff @(posedge i_clk) begin : COLOR
        r_out_on[0]  <= c_leave;
        r_out_dot[0] <= rh.dot;
        r_out_w[0]   <= rh.w;
        r_out_low    <= rh.low[2:0];
        r_texel      <= w_row[64] ? 8'd0 : w_row[8*r_out_low +: 8];
        r_factor     <= r_out_dot[2].texture ? w_color : {3{8'd128}};
        for (int i = 0; i < 4; i++) begin
            r_out_on[i+1]  <= r_out_on[i];
            r_out_dot[i+1] <= r_out_dot[i];
            r_out_w[i+1]   <= r_out_w[i];
        end
        if (r_out_dot[1].texture && r_out_dot[1].holes && (r_texel == 8'd0)) r_out_on[2] <= 1'b0;
        for (int i = 0; i < 3; i++) begin
            r_product[i]    <= r_out_dot[3].rgb[8*i +: 8] * r_factor[8*i +: 8];
            o_rgb[8*i +: 8] <= r_product[i][15] ? 8'hFF : r_product[i][14:7];
        end
        o_valid <= r_out_on[4];
        o_x     <= r_out_dot[4].x;
        o_w     <= r_out_w[4];
        o_add   <= r_out_dot[4].add;
        o_clear <= r_out_dot[4].clear;
        o_pri   <= r_out_dot[4].pri;
        if (!i_rst_n || i_stop) begin
            r_out_on <= '0;
            o_valid  <= 1'b0;
        end
    end : COLOR

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory #(.D(65), .B(65), .N(1024), .A(10))
    u_rows (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr({r_reads[r_come[2:0]][6:0], r_beat}), .i_wena(i_rvalid), .i_wstrb('1), .i_wdat({i_rresp != 2'b00, i_rdata}),
        .i_radr({rh.slot, rh.low[5:3]}), .i_rena(1'b1), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_row));

    simple_dual_port_memory #(.D(24), .N(256), .A(8))
    u_colors (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_color_adr), .i_wena(i_color_wr), .i_wstrb('1), .i_wdat(i_color_dat),
        .i_radr(r_texel), .i_rena(1'b1), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_color));

endmodule : triangle_engine_texture
`default_nettype wire
