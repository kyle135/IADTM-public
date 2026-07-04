//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_vdp_render.sv
//  Module:      sms_vdp_render
//  Description:
//      SMS VDP tile + sprite renderer (P4).
//
//      BG renderer (P2):
//        - Mode 4 BG tiles: name table → 4 bit-planes → CRAM palette → 1-bit RGB
//        - H/V tile flip support
//        - BG horizontal scroll (reg8) and vertical scroll (reg9, wraps at 224)
//
//      Sprite renderer (P4):
//        - Sprite attribute table (SAT) base from reg5[6:0]
//        - Sprite pattern page from reg6[2] (0x0000 or 0x2000)
//        - 8×8 or 8×16 sprite mode (reg1[1])
//        - Per-line sprite cache of slots 0-7 (filled at SMS line transition)
//        - First non-transparent sprite pixel wins; sprites always use upper CRAM
//
//      Line counter interrupt (P4):
//        - Counter loaded from reg10 at VBlank
//        - Decrements each active SMS scanline; fires o_line_int_n on underflow
//
//      Display geometry: SMS 256x192 at 2× scale (512x384), centered at (64,48)
//      within the 640x480 VGA active area.
//
//  Date:        2026-07-02
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_vdp_render
(//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                  // Pixel clock (board 50 MHz)
    input  wire        i_rstn,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // CPU VRAM write port                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_vram_wr,              // VRAM write enable
    input  wire [13:0] i_vram_addr,            // VRAM write address
    input  wire [7:0]  i_vram_wdata,           // VRAM write data
    //------------------------------------------//---------------------------------------
    // CPU CRAM write port                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_cram_wr,              // CRAM write enable
    input  wire [4:0]  i_cram_addr,            // CRAM write address
    input  wire [7:0]  i_cram_wdata,           // CRAM write data
    //------------------------------------------//---------------------------------------
    // CPU VRAM read port (combinational)       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [13:0] i_vram_cpu_rd_addr,     // VRAM CPU read address
    output wire [7:0]  o_vram_cpu_rdata,       // VRAM CPU read data
    //------------------------------------------//---------------------------------------
    // VDP register inputs                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [7:0]  i_reg1,                 // Reg 1  (mode ctrl 2: bit1=8×16 spr)
    input  wire [7:0]  i_reg2,                 // Reg 2  (name table base)
    input  wire [7:0]  i_reg5,                 // Reg 5  (sprite attr table base)
    input  wire [7:0]  i_reg6,                 // Reg 6  (sprite pattern page sel)
    input  wire [7:0]  i_reg8,                 // Reg 8  (horizontal fine scroll)
    input  wire [7:0]  i_reg9,                 // Reg 9  (vertical scroll)
    input  wire [7:0]  i_reg10,                // Reg 10 (line counter initial value)
    input  wire        i_status_clr,           // Clear sticky sprite status bits on VDP status read
    //------------------------------------------//---------------------------------------
    // VGA timing inputs                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [10:0] i_h_count,              // Horizontal pixel counter
    input  wire [10:0] i_v_count,              // Vertical line counter
    input  wire        i_active_video,          // High during active display area
    //------------------------------------------//---------------------------------------
    // Pixel output (1-bit per channel)         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_r,                    // VGA red output
    output wire        o_g,                    // VGA green output
    output wire        o_b,                    // VGA blue output
    //------------------------------------------//---------------------------------------
    // Line counter interrupt                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_line_int_n,           // Line counter interrupt (active-low)
    output wire        o_sprite_ovr,           // Sticky sprite overflow status
    output wire        o_sprite_col            // Sticky sprite collision status
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int SMS_XOFF = 64;
    localparam int SMS_YOFF = 48;
    localparam int SMS_XW   = 512;
    localparam int SMS_YH   = 384;

    // SAT bases are used by the phased VRAM scheduler before the sprite block.
    wire [13:0] w_sat_base    = {i_reg5[6:0], 7'b0};
    wire [13:0] w_sat_xn_base = w_sat_base + 14'd128;

    //-----------------------------------------------------------------------------------
    // VRAM and CRAM storage (explicit dual-port wrappers)
    //-----------------------------------------------------------------------------------
    logic [7:0] w_vram_cpu_rdata_i;
    logic [7:0] w_vram_render_rdata;
    logic [7:0] w_cram_pix_rdata;
    logic [13:0] w_vram_cpu_addr;
    logic [13:0] w_vram_render_addr;
    logic [5:0] r_vram_fetch_sel;
    logic [4:0] r_cram_rd_addr;
    logic [7:0] r_nt_lo;
    logic [8:0] r_bg_tile_num;
    logic [2:0] r_bg_px;
    logic [2:0] r_bg_py;
    logic       r_bg_pal;
    logic [7:0] r_bg_pat0;
    logic [7:0] r_bg_pat1;
    logic [7:0] r_bg_pat2;
    logic [7:0] r_bg_pat3;
    logic [7:0] r_spr_pat0 [0:7];
    logic [7:0] r_spr_pat1 [0:7];
    logic [7:0] r_spr_pat2 [0:7];
    logic [7:0] r_spr_pat3 [0:7];
    logic [7:0] r_sat_y_shadow [0:63];
    logic [7:0] r_sat_x_shadow [0:63];
    logic [7:0] r_sat_n_shadow [0:63];
    logic       r_sprite_ovr;
    logic       r_sprite_col;

    //-----------------------------------------------------------------------------------
    // Memory wrappers
    //-----------------------------------------------------------------------------------
    wire w_preload_sprite_line = w_in_sms_v && i_active_video && (i_h_count >= 11'd32) && (i_h_count < 11'd64);
    wire [10:0] w_sprite_preload_off = i_h_count - 11'd32;
    wire [5:0] w_vram_fetch_sel_req = w_preload_sprite_line ? {1'b1, w_sprite_preload_off[4:0]} : {2'b00, i_h_count[3:0]};
    wire [13:0] w_pat0_addr = {r_bg_tile_num, 5'b0} + {9'b0, r_bg_py, 2'b0};
    wire [13:0] w_pat1_addr = w_pat0_addr + 14'd1;
    wire [13:0] w_pat2_addr = w_pat0_addr + 14'd2;
    wire [13:0] w_pat3_addr = w_pat0_addr + 14'd3;
    function automatic [13:0] f_spr_pat0_addr;
        input [7:0] i_tile;
        input [7:0] i_row;
        input       i_sprite_8x16;
        input       i_pat_page;
        logic [7:0] base_tile;
        begin
            base_tile = i_sprite_8x16 ? ({i_tile[7:1], 1'b0} + {7'b0, i_row[3]}) : i_tile;
            f_spr_pat0_addr = {i_pat_page, base_tile, i_row[2:0], 2'b0};
        end
    endfunction

    wire [13:0] w_spr_pat_addr0 = f_spr_pat0_addr(r_spr_tile[0], r_spr_row[0], i_reg1[1], i_reg6[2]);
    wire [13:0] w_spr_pat_addr1 = f_spr_pat0_addr(r_spr_tile[1], r_spr_row[1], i_reg1[1], i_reg6[2]);
    wire [13:0] w_spr_pat_addr2 = f_spr_pat0_addr(r_spr_tile[2], r_spr_row[2], i_reg1[1], i_reg6[2]);
    wire [13:0] w_spr_pat_addr3 = f_spr_pat0_addr(r_spr_tile[3], r_spr_row[3], i_reg1[1], i_reg6[2]);
    wire [13:0] w_spr_pat_addr4 = f_spr_pat0_addr(r_spr_tile[4], r_spr_row[4], i_reg1[1], i_reg6[2]);
    wire [13:0] w_spr_pat_addr5 = f_spr_pat0_addr(r_spr_tile[5], r_spr_row[5], i_reg1[1], i_reg6[2]);
    wire [13:0] w_spr_pat_addr6 = f_spr_pat0_addr(r_spr_tile[6], r_spr_row[6], i_reg1[1], i_reg6[2]);
    wire [13:0] w_spr_pat_addr7 = f_spr_pat0_addr(r_spr_tile[7], r_spr_row[7], i_reg1[1], i_reg6[2]);

    function automatic [13:0] f_spr_fetch_addr;
        input [2:0] i_slot;
        input [1:0] i_plane;
        begin
            case (i_slot)
                3'd0: f_spr_fetch_addr = w_spr_pat_addr0 + {12'd0, i_plane};
                3'd1: f_spr_fetch_addr = w_spr_pat_addr1 + {12'd0, i_plane};
                3'd2: f_spr_fetch_addr = w_spr_pat_addr2 + {12'd0, i_plane};
                3'd3: f_spr_fetch_addr = w_spr_pat_addr3 + {12'd0, i_plane};
                3'd4: f_spr_fetch_addr = w_spr_pat_addr4 + {12'd0, i_plane};
                3'd5: f_spr_fetch_addr = w_spr_pat_addr5 + {12'd0, i_plane};
                3'd6: f_spr_fetch_addr = w_spr_pat_addr6 + {12'd0, i_plane};
                default: f_spr_fetch_addr = w_spr_pat_addr7 + {12'd0, i_plane};
            endcase
        end
    endfunction

    assign w_vram_cpu_addr = i_vram_wr ? i_vram_addr : i_vram_cpu_rd_addr;
    assign w_vram_render_addr = w_preload_sprite_line ?
                                f_spr_fetch_addr(w_vram_fetch_sel_req[4:2], w_vram_fetch_sel_req[1:0]) :
                                (w_vram_fetch_sel_req[3:0] == 4'h0) ? w_name_addr :
                                (w_vram_fetch_sel_req[3:0] == 4'h1) ? (w_name_addr + 14'd1) :
                                (w_vram_fetch_sel_req[3:0] == 4'h2) ? w_pat0_addr :
                                (w_vram_fetch_sel_req[3:0] == 4'h3) ? w_pat1_addr :
                                (w_vram_fetch_sel_req[3:0] == 4'h4) ? w_pat2_addr :
                                (w_vram_fetch_sel_req[3:0] == 4'h5) ? w_pat3_addr :
                                w_pat3_addr;

    sms_ram_dp
    #(
        .DATA_W(8),
        .ADDR_W(14),
        .DEPTH(16384)
    )
    u_vram
    (
        .i_clk     (i_clk),
        .i_we_a    (i_vram_wr),
        .i_addr_a  (w_vram_cpu_addr),
        .i_wdata_a (i_vram_wdata),
        .o_rdata_a (w_vram_cpu_rdata_i),
        .i_we_b    (1'b0),
        .i_addr_b  (w_vram_render_addr),
        .i_wdata_b (8'h00),
        .o_rdata_b (w_vram_render_rdata)
    );

    sms_ram_dp
    #(
        .DATA_W(8),
        .ADDR_W(5),
        .DEPTH(32)
    )
    u_cram
    (
        .i_clk     (i_clk),
        .i_we_a    (i_cram_wr),
        .i_addr_a  (i_cram_addr),
        .i_wdata_a (i_cram_wdata),
        .o_rdata_a (),
        .i_we_b    (1'b0),
        .i_addr_b  (r_cram_rd_addr),
        .i_wdata_b (8'h00),
        .o_rdata_b (w_cram_pix_rdata)
    );

    assign o_vram_cpu_rdata = w_vram_cpu_rdata_i;

    always_ff @(posedge i_clk or negedge i_rstn) begin : NT_FETCH
        if (!i_rstn) begin
            r_vram_fetch_sel <= 6'h00;
            r_nt_lo <= 8'h00;
            r_bg_tile_num <= 9'h000;
            r_bg_px <= 3'b000;
            r_bg_py <= 3'b000;
            r_bg_pal <= 1'b0;
            r_bg_pat0 <= 8'h00;
            r_bg_pat1 <= 8'h00;
            r_bg_pat2 <= 8'h00;
            r_bg_pat3 <= 8'h00;
            r_spr_pat0[0] <= 8'h00;
            r_spr_pat0[1] <= 8'h00;
            r_spr_pat0[2] <= 8'h00;
            r_spr_pat0[3] <= 8'h00;
            r_spr_pat0[4] <= 8'h00;
            r_spr_pat0[5] <= 8'h00;
            r_spr_pat0[6] <= 8'h00;
            r_spr_pat0[7] <= 8'h00;
            r_spr_pat1[0] <= 8'h00;
            r_spr_pat1[1] <= 8'h00;
            r_spr_pat1[2] <= 8'h00;
            r_spr_pat1[3] <= 8'h00;
            r_spr_pat1[4] <= 8'h00;
            r_spr_pat1[5] <= 8'h00;
            r_spr_pat1[6] <= 8'h00;
            r_spr_pat1[7] <= 8'h00;
            r_spr_pat2[0] <= 8'h00;
            r_spr_pat2[1] <= 8'h00;
            r_spr_pat2[2] <= 8'h00;
            r_spr_pat2[3] <= 8'h00;
            r_spr_pat2[4] <= 8'h00;
            r_spr_pat2[5] <= 8'h00;
            r_spr_pat2[6] <= 8'h00;
            r_spr_pat2[7] <= 8'h00;
            r_spr_pat3[0] <= 8'h00;
            r_spr_pat3[1] <= 8'h00;
            r_spr_pat3[2] <= 8'h00;
            r_spr_pat3[3] <= 8'h00;
            r_spr_pat3[4] <= 8'h00;
            r_spr_pat3[5] <= 8'h00;
            r_spr_pat3[6] <= 8'h00;
            r_spr_pat3[7] <= 8'h00;
        end else if (w_in_sms || w_preload_sprite_line) begin
            case (r_vram_fetch_sel)
                4'h0: r_nt_lo <= w_vram_render_rdata;
                4'h1: begin
                    r_bg_tile_num <= {w_vram_render_rdata[0], r_nt_lo};
                    r_bg_px <= w_vram_render_rdata[1] ? (3'd7 - w_bit_x) : w_bit_x;
                    r_bg_py <= w_vram_render_rdata[2] ? (3'd7 - w_bit_y) : w_bit_y;
                    r_bg_pal <= w_vram_render_rdata[3];
                end
                4'h2: r_bg_pat0 <= w_vram_render_rdata;
                4'h3: r_bg_pat1 <= w_vram_render_rdata;
                4'h4: r_bg_pat2 <= w_vram_render_rdata;
                4'h5: r_bg_pat3 <= w_vram_render_rdata;
                6'd32: r_spr_pat0[0] <= w_vram_render_rdata;
                6'd33: r_spr_pat1[0] <= w_vram_render_rdata;
                6'd34: r_spr_pat2[0] <= w_vram_render_rdata;
                6'd35: r_spr_pat3[0] <= w_vram_render_rdata;
                6'd36: r_spr_pat0[1] <= w_vram_render_rdata;
                6'd37: r_spr_pat1[1] <= w_vram_render_rdata;
                6'd38: r_spr_pat2[1] <= w_vram_render_rdata;
                6'd39: r_spr_pat3[1] <= w_vram_render_rdata;
                6'd40: r_spr_pat0[2] <= w_vram_render_rdata;
                6'd41: r_spr_pat1[2] <= w_vram_render_rdata;
                6'd42: r_spr_pat2[2] <= w_vram_render_rdata;
                6'd43: r_spr_pat3[2] <= w_vram_render_rdata;
                6'd44: r_spr_pat0[3] <= w_vram_render_rdata;
                6'd45: r_spr_pat1[3] <= w_vram_render_rdata;
                6'd46: r_spr_pat2[3] <= w_vram_render_rdata;
                6'd47: r_spr_pat3[3] <= w_vram_render_rdata;
                6'd48: r_spr_pat0[4] <= w_vram_render_rdata;
                6'd49: r_spr_pat1[4] <= w_vram_render_rdata;
                6'd50: r_spr_pat2[4] <= w_vram_render_rdata;
                6'd51: r_spr_pat3[4] <= w_vram_render_rdata;
                6'd52: r_spr_pat0[5] <= w_vram_render_rdata;
                6'd53: r_spr_pat1[5] <= w_vram_render_rdata;
                6'd54: r_spr_pat2[5] <= w_vram_render_rdata;
                6'd55: r_spr_pat3[5] <= w_vram_render_rdata;
                6'd56: r_spr_pat0[6] <= w_vram_render_rdata;
                6'd57: r_spr_pat1[6] <= w_vram_render_rdata;
                6'd58: r_spr_pat2[6] <= w_vram_render_rdata;
                6'd59: r_spr_pat3[6] <= w_vram_render_rdata;
                6'd60: r_spr_pat0[7] <= w_vram_render_rdata;
                6'd61: r_spr_pat1[7] <= w_vram_render_rdata;
                6'd62: r_spr_pat2[7] <= w_vram_render_rdata;
                6'd63: r_spr_pat3[7] <= w_vram_render_rdata;
                default: begin
                end
            endcase

            r_vram_fetch_sel <= w_vram_fetch_sel_req;
        end
    end : NT_FETCH

    //-----------------------------------------------------------------------------------
    // Window detection and SMS pixel coordinates
    //-----------------------------------------------------------------------------------
    wire w_in_sms_h = (i_h_count >= 11'(SMS_XOFF)) && (i_h_count < 11'(SMS_XOFF + SMS_XW));
    wire w_in_sms_v = (i_v_count >= 11'(SMS_YOFF)) && (i_v_count < 11'(SMS_YOFF + SMS_YH));
    wire w_in_sms   = w_in_sms_h && w_in_sms_v && i_active_video;

    wire [7:0] w_sms_x = 8'(i_h_count - 11'(SMS_XOFF)) >> 1;
    wire [7:0] w_sms_y = 8'(i_v_count - 11'(SMS_YOFF)) >> 1;

    //-----------------------------------------------------------------------------------
    // BG scroll
    //-----------------------------------------------------------------------------------
    // Horizontal: (sms_x + reg8) mod 256
    wire [7:0] w_scr_x = w_sms_x + i_reg8;

    // Vertical: (sms_y + reg9) mod 224 (192-line mode wraps at 224 pixels)
    wire [8:0] w_raw_y = {1'b0, w_sms_y} + {1'b0, i_reg9};
    wire [7:0] w_scr_y = (w_raw_y >= 9'd224) ? w_raw_y[7:0] - 8'd224 : w_raw_y[7:0];

    //-----------------------------------------------------------------------------------
    // BG tile renderer (scrolled coordinates)
    //-----------------------------------------------------------------------------------
    wire [4:0]  w_tile_col  = w_scr_x[7:3];
    wire [4:0]  w_tile_row  = w_scr_y[7:3];
    wire [2:0]  w_bit_x     = w_scr_x[2:0];
    wire [2:0]  w_bit_y     = w_scr_y[2:0];

    wire [13:0] w_name_base = {i_reg2[3:1], 11'b0};
    wire [13:0] w_name_addr = w_name_base
                            + {3'b0, w_tile_row, 6'b0}
                            + {8'b0, w_tile_col, 1'b0};

    // Four-stage BG pattern fetch: use planes 0/1/2/3 for full 4-bit BG index.
    wire        w_bg_patbit = r_bg_pat0[3'd7 - r_bg_px];
    wire        w_bg_patbit1 = r_bg_pat1[3'd7 - r_bg_px];
    wire        w_bg_patbit2 = r_bg_pat2[3'd7 - r_bg_px];
    wire        w_bg_patbit3 = r_bg_pat3[3'd7 - r_bg_px];
    wire [3:0]  w_bg_cidx   = {w_bg_patbit3, w_bg_patbit2, w_bg_patbit1, w_bg_patbit};
    wire [4:0]  w_bg_cram   = {r_bg_pal, w_bg_cidx};

    //-----------------------------------------------------------------------------------
    // Sprite attribute table (SAT)
    //-----------------------------------------------------------------------------------
    wire [4:0]  w_spr_h       = i_reg1[1] ? 5'd16 : 5'd8;

    //-----------------------------------------------------------------------------------
    // Sprite line cache — filled once per SMS scanline
    //-----------------------------------------------------------------------------------
    logic [7:0] r_spr_x    [0:7];
    logic [7:0] r_spr_tile [0:7];
    logic [7:0] r_spr_row  [0:7];   // pixel row within tile (y - sy - 1)
    logic       r_spr_valid[0:7];
    logic [7:0] r_prev_sms_y;
    integer     si;
    // active = sy != 0xD0  AND  sms_y in [sy+1, sy+spr_h]
    function automatic logic f_act;
        input [7:0] sy, line;
        input [4:0] h;
        logic [8:0] t, b;
        begin
            t = {1'b0, sy} + 9'd1;
            b = t + {4'b0, h};
            f_act = (sy != 8'hD0) && ({1'b0, line} >= t) && ({1'b0, line} < b);
        end
    endfunction

    wire w_new_sms_line = (w_sms_y != r_prev_sms_y) && w_in_sms_v;

    always_ff @(posedge i_clk, negedge i_rstn) begin : SPRITE_CACHE
        integer active_cnt;
        integer cache_idx;
        if (!i_rstn) begin
            for (si = 0; si < 64; si++) begin
                r_sat_y_shadow[si] <= 8'hD0;
                r_sat_x_shadow[si] <= 8'h00;
                r_sat_n_shadow[si] <= 8'h00;
            end
            for (si = 0; si < 8; si++) begin
                r_spr_x[si] <= 8'h00;
                r_spr_tile[si] <= 8'h00;
                r_spr_row[si] <= 8'h00;
                r_spr_valid[si] <= 1'b0;
            end
            r_prev_sms_y <= 8'hFF;
            r_sprite_ovr <= 1'b0;
        end
        else begin
            if (i_status_clr) begin
                r_sprite_ovr <= 1'b0;
            end

            if (i_vram_wr) begin
                if ((i_vram_addr >= w_sat_base) && (i_vram_addr < (w_sat_base + 14'd64))) begin
                    r_sat_y_shadow[i_vram_addr - w_sat_base] <= i_vram_wdata;
                end
                if ((i_vram_addr >= w_sat_xn_base) && (i_vram_addr < (w_sat_xn_base + 14'd128))) begin
                    if (((i_vram_addr - w_sat_xn_base) & 14'd1) == 14'd0)
                        r_sat_x_shadow[(i_vram_addr - w_sat_xn_base) >> 1] <= i_vram_wdata;
                    else
                        r_sat_n_shadow[(i_vram_addr - w_sat_xn_base) >> 1] <= i_vram_wdata;
                end
            end

            r_prev_sms_y <= w_sms_y;
            if (w_new_sms_line) begin
                active_cnt = 0;
                cache_idx = 0;
                for (si = 0; si < 8; si = si + 1) begin
                    r_spr_x[si] <= 8'h00;
                    r_spr_tile[si] <= 8'h00;
                    r_spr_row[si] <= 8'h00;
                    r_spr_valid[si] <= 1'b0;
                end
                for (si = 0; si < 64; si = si + 1) begin
                    if (f_act(r_sat_y_shadow[si], w_sms_y, w_spr_h)) begin
                        active_cnt = active_cnt + 1;
                        if (cache_idx < 8) begin
                            r_spr_x[cache_idx] <= r_sat_x_shadow[si];
                            r_spr_tile[cache_idx] <= r_sat_n_shadow[si];
                            r_spr_row[cache_idx] <= w_sms_y - r_sat_y_shadow[si] - 8'd1;
                            r_spr_valid[cache_idx] <= 1'b1;
                            cache_idx = cache_idx + 1;
                        end
                    end
                end
                if (active_cnt > 8)
                    r_sprite_ovr <= 1'b1;
            end
        end
    end : SPRITE_CACHE

    //-----------------------------------------------------------------------------------
    // Sprite pixel computation (combinational, first non-transparent slot wins)
    //-----------------------------------------------------------------------------------

    // Per-slot in-range mask. Pattern fetch is done only for the selected slot
    // to reduce VRAM read-port pressure.
    wire [7:0] w_in_x;   // one bit per slot

    assign w_in_x[0] = r_spr_valid[0] && (w_sms_x >= r_spr_x[0]) && (w_sms_x < r_spr_x[0] + 8'h08);
    assign w_in_x[1] = r_spr_valid[1] && (w_sms_x >= r_spr_x[1]) && (w_sms_x < r_spr_x[1] + 8'h08);
    assign w_in_x[2] = r_spr_valid[2] && (w_sms_x >= r_spr_x[2]) && (w_sms_x < r_spr_x[2] + 8'h08);
    assign w_in_x[3] = r_spr_valid[3] && (w_sms_x >= r_spr_x[3]) && (w_sms_x < r_spr_x[3] + 8'h08);
    assign w_in_x[4] = r_spr_valid[4] && (w_sms_x >= r_spr_x[4]) && (w_sms_x < r_spr_x[4] + 8'h08);
    assign w_in_x[5] = r_spr_valid[5] && (w_sms_x >= r_spr_x[5]) && (w_sms_x < r_spr_x[5] + 8'h08);
    assign w_in_x[6] = r_spr_valid[6] && (w_sms_x >= r_spr_x[6]) && (w_sms_x < r_spr_x[6] + 8'h08);
    assign w_in_x[7] = r_spr_valid[7] && (w_sms_x >= r_spr_x[7]) && (w_sms_x < r_spr_x[7] + 8'h08);

    // Priority mux: select lowest-index candidate first, then fetch that slot's
    // pattern color only.
    wire        w_spr_cand;
    wire [2:0]  w_spr_sel;
    wire [7:0]  w_spr_sel_x = (w_spr_sel == 3'd0) ? r_spr_x[0] :
                              (w_spr_sel == 3'd1) ? r_spr_x[1] :
                              (w_spr_sel == 3'd2) ? r_spr_x[2] :
                              (w_spr_sel == 3'd3) ? r_spr_x[3] :
                              (w_spr_sel == 3'd4) ? r_spr_x[4] :
                              (w_spr_sel == 3'd5) ? r_spr_x[5] :
                              (w_spr_sel == 3'd6) ? r_spr_x[6] : r_spr_x[7];
    wire [7:0]  w_spr_sel_dx = w_sms_x - w_spr_sel_x;
    wire [7:0]  w_spr_dx0 = w_sms_x - r_spr_x[0];
    wire [7:0]  w_spr_dx1 = w_sms_x - r_spr_x[1];
    wire [7:0]  w_spr_dx2 = w_sms_x - r_spr_x[2];
    wire [7:0]  w_spr_dx3 = w_sms_x - r_spr_x[3];
    wire [7:0]  w_spr_dx4 = w_sms_x - r_spr_x[4];
    wire [7:0]  w_spr_dx5 = w_sms_x - r_spr_x[5];
    wire [7:0]  w_spr_dx6 = w_sms_x - r_spr_x[6];
    wire [7:0]  w_spr_dx7 = w_sms_x - r_spr_x[7];
    wire [7:0]  w_spr_pix;
    wire [3:0]  w_spr_cidx;
    wire        w_spr_hit = w_spr_cand && (w_spr_cidx != 4'h0);

    wire [3:0] w_spr_cidx0 = {r_spr_pat3[0][3'd7 - w_spr_dx0[2:0]], r_spr_pat2[0][3'd7 - w_spr_dx0[2:0]], r_spr_pat1[0][3'd7 - w_spr_dx0[2:0]], r_spr_pat0[0][3'd7 - w_spr_dx0[2:0]]};
    wire [3:0] w_spr_cidx1 = {r_spr_pat3[1][3'd7 - w_spr_dx1[2:0]], r_spr_pat2[1][3'd7 - w_spr_dx1[2:0]], r_spr_pat1[1][3'd7 - w_spr_dx1[2:0]], r_spr_pat0[1][3'd7 - w_spr_dx1[2:0]]};
    wire [3:0] w_spr_cidx2 = {r_spr_pat3[2][3'd7 - w_spr_dx2[2:0]], r_spr_pat2[2][3'd7 - w_spr_dx2[2:0]], r_spr_pat1[2][3'd7 - w_spr_dx2[2:0]], r_spr_pat0[2][3'd7 - w_spr_dx2[2:0]]};
    wire [3:0] w_spr_cidx3 = {r_spr_pat3[3][3'd7 - w_spr_dx3[2:0]], r_spr_pat2[3][3'd7 - w_spr_dx3[2:0]], r_spr_pat1[3][3'd7 - w_spr_dx3[2:0]], r_spr_pat0[3][3'd7 - w_spr_dx3[2:0]]};
    wire [3:0] w_spr_cidx4 = {r_spr_pat3[4][3'd7 - w_spr_dx4[2:0]], r_spr_pat2[4][3'd7 - w_spr_dx4[2:0]], r_spr_pat1[4][3'd7 - w_spr_dx4[2:0]], r_spr_pat0[4][3'd7 - w_spr_dx4[2:0]]};
    wire [3:0] w_spr_cidx5 = {r_spr_pat3[5][3'd7 - w_spr_dx5[2:0]], r_spr_pat2[5][3'd7 - w_spr_dx5[2:0]], r_spr_pat1[5][3'd7 - w_spr_dx5[2:0]], r_spr_pat0[5][3'd7 - w_spr_dx5[2:0]]};
    wire [3:0] w_spr_cidx6 = {r_spr_pat3[6][3'd7 - w_spr_dx6[2:0]], r_spr_pat2[6][3'd7 - w_spr_dx6[2:0]], r_spr_pat1[6][3'd7 - w_spr_dx6[2:0]], r_spr_pat0[6][3'd7 - w_spr_dx6[2:0]]};
    wire [3:0] w_spr_cidx7 = {r_spr_pat3[7][3'd7 - w_spr_dx7[2:0]], r_spr_pat2[7][3'd7 - w_spr_dx7[2:0]], r_spr_pat1[7][3'd7 - w_spr_dx7[2:0]], r_spr_pat0[7][3'd7 - w_spr_dx7[2:0]]};

    assign w_spr_pix[0] = w_in_x[0] && (w_spr_cidx0 != 4'h0);
    assign w_spr_pix[1] = w_in_x[1] && (w_spr_cidx1 != 4'h0);
    assign w_spr_pix[2] = w_in_x[2] && (w_spr_cidx2 != 4'h0);
    assign w_spr_pix[3] = w_in_x[3] && (w_spr_cidx3 != 4'h0);
    assign w_spr_pix[4] = w_in_x[4] && (w_spr_cidx4 != 4'h0);
    assign w_spr_pix[5] = w_in_x[5] && (w_spr_cidx5 != 4'h0);
    assign w_spr_pix[6] = w_in_x[6] && (w_spr_cidx6 != 4'h0);
    assign w_spr_pix[7] = w_in_x[7] && (w_spr_cidx7 != 4'h0);

    assign w_spr_cand = |w_spr_pix;
    assign w_spr_sel  = w_spr_pix[0] ? 3'd0 :
                        w_spr_pix[1] ? 3'd1 :
                        w_spr_pix[2] ? 3'd2 :
                        w_spr_pix[3] ? 3'd3 :
                        w_spr_pix[4] ? 3'd4 :
                        w_spr_pix[5] ? 3'd5 :
                        w_spr_pix[6] ? 3'd6 : 3'd7;

    wire [3:0] w_spr_cover_count = w_spr_pix[0] + w_spr_pix[1] + w_spr_pix[2] + w_spr_pix[3] +
                                   w_spr_pix[4] + w_spr_pix[5] + w_spr_pix[6] + w_spr_pix[7];

    assign w_spr_cidx = (w_spr_sel == 3'd0) ? w_spr_cidx0 :
                        (w_spr_sel == 3'd1) ? w_spr_cidx1 :
                        (w_spr_sel == 3'd2) ? w_spr_cidx2 :
                        (w_spr_sel == 3'd3) ? w_spr_cidx3 :
                        (w_spr_sel == 3'd4) ? w_spr_cidx4 :
                        (w_spr_sel == 3'd5) ? w_spr_cidx5 :
                        (w_spr_sel == 3'd6) ? w_spr_cidx6 : w_spr_cidx7;

    always_ff @(posedge i_clk or negedge i_rstn) begin : SPRITE_STATUS
        if (!i_rstn) begin
            r_sprite_col <= 1'b0;
        end else begin
            if (i_status_clr)
                r_sprite_col <= 1'b0;
            else if (w_in_sms && (w_spr_cover_count > 4'd1))
                r_sprite_col <= 1'b1;
        end
    end : SPRITE_STATUS

    // Sprites use upper 16 CRAM entries (cram[16..31])
    wire [4:0]  w_spr_cram  = {1'b1, w_spr_cidx};

    //-----------------------------------------------------------------------------------
    // Final pixel: sprite over BG when sprite is non-transparent
    //-----------------------------------------------------------------------------------
    wire [4:0]  w_final_cram  = (w_spr_hit) ? w_spr_cram : w_bg_cram;
    always_ff @(posedge i_clk or negedge i_rstn) begin : CRAM_RD_ADDR
        if (!i_rstn)
            r_cram_rd_addr <= 5'd0;
        else
            r_cram_rd_addr <= w_final_cram;
    end : CRAM_RD_ADDR

    // CRAM format: 0bxxBBGGRR → 1-bit per channel (OR of 2-bit field)
    wire w_r_px = w_cram_pix_rdata[5] | w_cram_pix_rdata[4];
    wire w_g_px = w_cram_pix_rdata[3] | w_cram_pix_rdata[2];
    wire w_b_px = w_cram_pix_rdata[1] | w_cram_pix_rdata[0];

    assign o_r = w_in_sms ? w_r_px : 1'b0;
    assign o_g = w_in_sms ? w_g_px : 1'b0;
    assign o_b = w_in_sms ? w_b_px : 1'b0;

    //-----------------------------------------------------------------------------------
    // Line counter interrupt
    //-----------------------------------------------------------------------------------
    // Counts each active SMS scanline (one per two VGA lines).
    // Fires o_line_int_n for one pixel clock when counter underflows from 0.

    logic [7:0] r_line_cnt;
    logic       r_line_int;

    // Trigger at first pixel of each even-numbered VGA line inside active SMS area
    wire w_line_tick = (i_h_count == 11'd1) && w_in_sms_v && (i_v_count[0] == 1'b0);
    // VBlank reload: just after SMS active area ends
    wire w_vblank    = (i_v_count >= 11'(SMS_YOFF + SMS_YH)) && (i_h_count == 11'd0);

    always_ff @(posedge i_clk, negedge i_rstn) begin : LINE_COUNTER
        if (!i_rstn) begin
            r_line_cnt <= 8'hFF;
            r_line_int <= 1'b0;
        end
        else begin
            r_line_int <= 1'b0;
            if (w_vblank) begin
                r_line_cnt <= i_reg10;
            end
            else if (w_line_tick) begin
                if (r_line_cnt == 8'd0) begin
                    r_line_cnt <= i_reg10;
                    r_line_int <= 1'b1;
                end
                else begin
                    r_line_cnt <= r_line_cnt - 8'd1;
                end
            end
        end
    end : LINE_COUNTER

    assign o_line_int_n = ~r_line_int;
    assign o_sprite_ovr = r_sprite_ovr;
    assign o_sprite_col = r_sprite_col;

endmodule : sms_vdp_render
`default_nettype wire
