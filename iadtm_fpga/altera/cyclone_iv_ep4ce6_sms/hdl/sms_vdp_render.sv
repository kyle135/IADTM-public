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
    output wire        o_line_int_n            // Line counter interrupt (active-low)
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int SMS_XOFF = 64;
    localparam int SMS_YOFF = 48;
    localparam int SMS_XW   = 512;
    localparam int SMS_YH   = 384;

    //-----------------------------------------------------------------------------------
    // VRAM and CRAM storage
    //-----------------------------------------------------------------------------------
    logic [7:0] r_vram [0:16383];
    logic [7:0] r_cram [0:31];

    //-----------------------------------------------------------------------------------
    // CPU write ports (registered)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CPU_WRITES
        if (i_vram_wr) r_vram[i_vram_addr] <= i_vram_wdata;
        if (i_cram_wr) r_cram[i_cram_addr] <= i_cram_wdata;
    end : CPU_WRITES

    assign o_vram_cpu_rdata = r_vram[i_vram_cpu_rd_addr];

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

    wire [7:0]  w_nt_lo     = r_vram[w_name_addr];
    wire [7:0]  w_nt_hi     = r_vram[w_name_addr + 14'd1];
    wire [8:0]  w_tile_num  = {w_nt_hi[0], w_nt_lo};
    wire        w_h_flip    = w_nt_hi[1];
    wire        w_v_flip    = w_nt_hi[2];
    wire        w_bg_pal    = w_nt_hi[3];

    wire [2:0]  w_px        = w_h_flip ? (3'd7 - w_bit_x) : w_bit_x;
    wire [2:0]  w_py        = w_v_flip ? (3'd7 - w_bit_y) : w_bit_y;

    wire [13:0] w_pat_base  = {w_tile_num, 5'b0};
    wire [13:0] w_pat_addr  = w_pat_base + {9'b0, w_py, 2'b0};
    wire [2:0]  w_bit_pos   = 3'd7 - w_px;

    wire [7:0]  w_plane0    = r_vram[w_pat_addr];
    wire [7:0]  w_plane1    = r_vram[w_pat_addr + 14'd1];
    wire [7:0]  w_plane2    = r_vram[w_pat_addr + 14'd2];
    wire [7:0]  w_plane3    = r_vram[w_pat_addr + 14'd3];

    wire [3:0]  w_bg_cidx   = {w_plane3[w_bit_pos], w_plane2[w_bit_pos],
                               w_plane1[w_bit_pos], w_plane0[w_bit_pos]};
    wire [4:0]  w_bg_cram   = {w_bg_pal, w_bg_cidx};

    //-----------------------------------------------------------------------------------
    // Sprite attribute table (SAT)
    //-----------------------------------------------------------------------------------
    wire [13:0] w_sat_base    = {i_reg5[6:0], 7'b0};   // Y-table:  sat_base + 0..63
    wire [13:0] w_sat_xn_base = w_sat_base + 14'd128;  // XN-table: sat_base + 128..255
    wire [13:0] w_spr_pg_base = {i_reg6[2], 13'b0};    // 0x0000 or 0x2000
    wire [4:0]  w_spr_h       = i_reg1[1] ? 5'd16 : 5'd8;

    // SAT combinational reads — slots 0-7
    wire [7:0] w_sy0 = r_vram[w_sat_base + 14'd0]; wire [7:0] w_sy1 = r_vram[w_sat_base + 14'd1];
    wire [7:0] w_sy2 = r_vram[w_sat_base + 14'd2]; wire [7:0] w_sy3 = r_vram[w_sat_base + 14'd3];
    wire [7:0] w_sy4 = r_vram[w_sat_base + 14'd4]; wire [7:0] w_sy5 = r_vram[w_sat_base + 14'd5];
    wire [7:0] w_sy6 = r_vram[w_sat_base + 14'd6]; wire [7:0] w_sy7 = r_vram[w_sat_base + 14'd7];

    wire [7:0] w_sx0 = r_vram[w_sat_xn_base + 14'd0];  wire [7:0] w_sn0 = r_vram[w_sat_xn_base + 14'd1];
    wire [7:0] w_sx1 = r_vram[w_sat_xn_base + 14'd2];  wire [7:0] w_sn1 = r_vram[w_sat_xn_base + 14'd3];
    wire [7:0] w_sx2 = r_vram[w_sat_xn_base + 14'd4];  wire [7:0] w_sn2 = r_vram[w_sat_xn_base + 14'd5];
    wire [7:0] w_sx3 = r_vram[w_sat_xn_base + 14'd6];  wire [7:0] w_sn3 = r_vram[w_sat_xn_base + 14'd7];
    wire [7:0] w_sx4 = r_vram[w_sat_xn_base + 14'd8];  wire [7:0] w_sn4 = r_vram[w_sat_xn_base + 14'd9];
    wire [7:0] w_sx5 = r_vram[w_sat_xn_base + 14'd10]; wire [7:0] w_sn5 = r_vram[w_sat_xn_base + 14'd11];
    wire [7:0] w_sx6 = r_vram[w_sat_xn_base + 14'd12]; wire [7:0] w_sn6 = r_vram[w_sat_xn_base + 14'd13];
    wire [7:0] w_sx7 = r_vram[w_sat_xn_base + 14'd14]; wire [7:0] w_sn7 = r_vram[w_sat_xn_base + 14'd15];

    //-----------------------------------------------------------------------------------
    // Sprite line cache — filled once per SMS scanline
    //-----------------------------------------------------------------------------------
    logic [7:0] r_spr_x    [0:7];
    logic [7:0] r_spr_tile [0:7];
    logic [7:0] r_spr_row  [0:7];   // pixel row within tile (y - sy - 1)
    logic       r_spr_valid[0:7];
    logic [7:0] r_prev_sms_y;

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
        integer si;
        if (!i_rstn) begin
            for (si = 0; si < 8; si++) r_spr_valid[si] <= 1'b0;
            r_prev_sms_y <= 8'hFF;
        end
        else begin
            r_prev_sms_y <= w_sms_y;
            if (w_new_sms_line) begin
                r_spr_x[0]<=w_sx0; r_spr_tile[0]<=w_sn0; r_spr_row[0]<=w_sms_y-w_sy0-8'd1; r_spr_valid[0]<=f_act(w_sy0,w_sms_y,w_spr_h);
                r_spr_x[1]<=w_sx1; r_spr_tile[1]<=w_sn1; r_spr_row[1]<=w_sms_y-w_sy1-8'd1; r_spr_valid[1]<=f_act(w_sy1,w_sms_y,w_spr_h);
                r_spr_x[2]<=w_sx2; r_spr_tile[2]<=w_sn2; r_spr_row[2]<=w_sms_y-w_sy2-8'd1; r_spr_valid[2]<=f_act(w_sy2,w_sms_y,w_spr_h);
                r_spr_x[3]<=w_sx3; r_spr_tile[3]<=w_sn3; r_spr_row[3]<=w_sms_y-w_sy3-8'd1; r_spr_valid[3]<=f_act(w_sy3,w_sms_y,w_spr_h);
                r_spr_x[4]<=w_sx4; r_spr_tile[4]<=w_sn4; r_spr_row[4]<=w_sms_y-w_sy4-8'd1; r_spr_valid[4]<=f_act(w_sy4,w_sms_y,w_spr_h);
                r_spr_x[5]<=w_sx5; r_spr_tile[5]<=w_sn5; r_spr_row[5]<=w_sms_y-w_sy5-8'd1; r_spr_valid[5]<=f_act(w_sy5,w_sms_y,w_spr_h);
                r_spr_x[6]<=w_sx6; r_spr_tile[6]<=w_sn6; r_spr_row[6]<=w_sms_y-w_sy6-8'd1; r_spr_valid[6]<=f_act(w_sy6,w_sms_y,w_spr_h);
                r_spr_x[7]<=w_sx7; r_spr_tile[7]<=w_sn7; r_spr_row[7]<=w_sms_y-w_sy7-8'd1; r_spr_valid[7]<=f_act(w_sy7,w_sms_y,w_spr_h);
            end
        end
    end : SPRITE_CACHE

    //-----------------------------------------------------------------------------------
    // Sprite pixel computation (combinational, first non-transparent slot wins)
    //-----------------------------------------------------------------------------------
    // Pattern address: pg_base + tile*32 + row*4; for 8x16, tile bit0 = row bit3
    function automatic [3:0] f_spr_color;
        input [7:0] tile, row, dx;
        input [13:0] pgb;
        input spr16;
        logic [7:0] tadj;
        logic [13:0] pa;
        logic [2:0] bp;
        logic [7:0] p0, p1, p2, p3;
        begin
            tadj = spr16 ? {tile[7:1], row[3]} : tile;
            pa   = pgb + {1'b0, tadj, 5'b0} + {8'b0, row[2:0], 2'b0};
            bp   = 3'd7 - dx[2:0];
            p0 = r_vram[pa]; p1 = r_vram[pa+14'd1]; p2 = r_vram[pa+14'd2]; p3 = r_vram[pa+14'd3];
            f_spr_color = {p3[bp], p2[bp], p1[bp], p0[bp]};
        end
    endfunction

    // Per-slot: in-X-range flag and 4-bit pixel color
    wire [7:0] w_in_x;   // one bit per slot
    wire [3:0] w_sc [0:7];

    assign w_in_x[0] = r_spr_valid[0] && (w_sms_x >= r_spr_x[0]) && (w_sms_x < r_spr_x[0] + 8'h08);
    assign w_in_x[1] = r_spr_valid[1] && (w_sms_x >= r_spr_x[1]) && (w_sms_x < r_spr_x[1] + 8'h08);
    assign w_in_x[2] = r_spr_valid[2] && (w_sms_x >= r_spr_x[2]) && (w_sms_x < r_spr_x[2] + 8'h08);
    assign w_in_x[3] = r_spr_valid[3] && (w_sms_x >= r_spr_x[3]) && (w_sms_x < r_spr_x[3] + 8'h08);
    assign w_in_x[4] = r_spr_valid[4] && (w_sms_x >= r_spr_x[4]) && (w_sms_x < r_spr_x[4] + 8'h08);
    assign w_in_x[5] = r_spr_valid[5] && (w_sms_x >= r_spr_x[5]) && (w_sms_x < r_spr_x[5] + 8'h08);
    assign w_in_x[6] = r_spr_valid[6] && (w_sms_x >= r_spr_x[6]) && (w_sms_x < r_spr_x[6] + 8'h08);
    assign w_in_x[7] = r_spr_valid[7] && (w_sms_x >= r_spr_x[7]) && (w_sms_x < r_spr_x[7] + 8'h08);

    assign w_sc[0] = f_spr_color(r_spr_tile[0], r_spr_row[0], w_sms_x - r_spr_x[0], w_spr_pg_base, i_reg1[1]);
    assign w_sc[1] = f_spr_color(r_spr_tile[1], r_spr_row[1], w_sms_x - r_spr_x[1], w_spr_pg_base, i_reg1[1]);
    assign w_sc[2] = f_spr_color(r_spr_tile[2], r_spr_row[2], w_sms_x - r_spr_x[2], w_spr_pg_base, i_reg1[1]);
    assign w_sc[3] = f_spr_color(r_spr_tile[3], r_spr_row[3], w_sms_x - r_spr_x[3], w_spr_pg_base, i_reg1[1]);
    assign w_sc[4] = f_spr_color(r_spr_tile[4], r_spr_row[4], w_sms_x - r_spr_x[4], w_spr_pg_base, i_reg1[1]);
    assign w_sc[5] = f_spr_color(r_spr_tile[5], r_spr_row[5], w_sms_x - r_spr_x[5], w_spr_pg_base, i_reg1[1]);
    assign w_sc[6] = f_spr_color(r_spr_tile[6], r_spr_row[6], w_sms_x - r_spr_x[6], w_spr_pg_base, i_reg1[1]);
    assign w_sc[7] = f_spr_color(r_spr_tile[7], r_spr_row[7], w_sms_x - r_spr_x[7], w_spr_pg_base, i_reg1[1]);

    // Priority mux: lowest index with non-transparent pixel wins
    wire        w_spr_hit;
    wire [3:0]  w_spr_cidx;

    assign w_spr_hit  = (w_in_x[0]&&w_sc[0]!=0)||(w_in_x[1]&&w_sc[1]!=0)||
                        (w_in_x[2]&&w_sc[2]!=0)||(w_in_x[3]&&w_sc[3]!=0)||
                        (w_in_x[4]&&w_sc[4]!=0)||(w_in_x[5]&&w_sc[5]!=0)||
                        (w_in_x[6]&&w_sc[6]!=0)||(w_in_x[7]&&w_sc[7]!=0);

    assign w_spr_cidx = (w_in_x[0]&&w_sc[0]!=0) ? w_sc[0] :
                        (w_in_x[1]&&w_sc[1]!=0) ? w_sc[1] :
                        (w_in_x[2]&&w_sc[2]!=0) ? w_sc[2] :
                        (w_in_x[3]&&w_sc[3]!=0) ? w_sc[3] :
                        (w_in_x[4]&&w_sc[4]!=0) ? w_sc[4] :
                        (w_in_x[5]&&w_sc[5]!=0) ? w_sc[5] :
                        (w_in_x[6]&&w_sc[6]!=0) ? w_sc[6] :
                        (w_in_x[7]&&w_sc[7]!=0) ? w_sc[7] : 4'h0;

    // Sprites use upper 16 CRAM entries (cram[16..31])
    wire [4:0]  w_spr_cram  = {1'b1, w_spr_cidx};

    //-----------------------------------------------------------------------------------
    // Final pixel: sprite over BG when sprite is non-transparent
    //-----------------------------------------------------------------------------------
    wire [4:0]  w_final_cram  = (w_spr_hit) ? w_spr_cram : w_bg_cram;
    wire [7:0]  w_final_color = r_cram[w_final_cram];

    // CRAM format: 0bxxBBGGRR → 1-bit per channel (OR of 2-bit field)
    wire w_r_px = w_final_color[5] | w_final_color[4];
    wire w_g_px = w_final_color[3] | w_final_color[2];
    wire w_b_px = w_final_color[1] | w_final_color[0];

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

endmodule : sms_vdp_render
`default_nettype wire
//
//      Owns the 16 KB VRAM and 32-byte CRAM. Exposes CPU write ports (driven by
//      sms_vdp_regs) and a combinational CPU read port for VRAM reads. During
//      active video the background tile renderer produces one pixel per clock:
//
//        - Name table base:  reg2[3:1] * 0x800 (default 0x3800)
//        - Pattern base:     0x0000 (Mode 4, tiles 0-255)
//        - Tile format:      32 bytes per 8x8 tile (4 bit-planes, 4 bytes/row)
//        - CRAM format:      0bxxBBGGRR per entry (2 bits per channel)
//        - VGA output:       1-bit per channel (OR of 2-bit component)
//
//      Display geometry: SMS 256x192 rendered at 2x scale (512x384), centered
//      at (64, 48) within the 640x480 VGA active area.  Area outside SMS window
//      outputs black (0, 0, 0).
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
    input  wire [7:0]  i_reg2,                 // Register 2 (name table base)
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
    output wire        o_b                     // VGA blue output
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    // SMS display mapped to VGA: 256x192 at 2x = 512x384, centered in 640x480
    localparam int SMS_XOFF = 64;   // (640 - 512) / 2
    localparam int SMS_YOFF = 48;   // (480 - 384) / 2
    localparam int SMS_XW   = 512;  // 256 * 2
    localparam int SMS_YH   = 384;  // 192 * 2

    //-----------------------------------------------------------------------------------
    // VRAM and CRAM storage
    //-----------------------------------------------------------------------------------
    logic [7:0] r_vram [0:16383];
    logic [7:0] r_cram [0:31];

    //-----------------------------------------------------------------------------------
    // CPU write ports (registered)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CPU_WRITES
        if (i_vram_wr) r_vram[i_vram_addr] <= i_vram_wdata;
        if (i_cram_wr) r_cram[i_cram_addr] <= i_cram_wdata;
    end : CPU_WRITES

    //-----------------------------------------------------------------------------------
    // CPU VRAM read (combinational)
    //-----------------------------------------------------------------------------------
    assign o_vram_cpu_rdata = r_vram[i_vram_cpu_rd_addr];

    //-----------------------------------------------------------------------------------
    // Combinational tile renderer
    //-----------------------------------------------------------------------------------

    // -- Window detection --
    wire w_in_sms_h = (i_h_count >= 11'(SMS_XOFF)) && (i_h_count < 11'(SMS_XOFF + SMS_XW));
    wire w_in_sms_v = (i_v_count >= 11'(SMS_YOFF)) && (i_v_count < 11'(SMS_YOFF + SMS_YH));
    wire w_in_sms   = w_in_sms_h && w_in_sms_v && i_active_video;

    // -- SMS pixel coordinates (2x scale) --
    wire [7:0] w_sms_x = 8'(i_h_count - 11'(SMS_XOFF)) >> 1;  // 0-255
    wire [7:0] w_sms_y = 8'(i_v_count - 11'(SMS_YOFF)) >> 1;  // 0-191

    // -- Tile and pixel-within-tile coordinates --
    wire [4:0] w_tile_col = w_sms_x[7:3];   // 0-31
    wire [4:0] w_tile_row = w_sms_y[7:3];   // 0-23
    wire [2:0] w_bit_x    = w_sms_x[2:0];   // pixel column within tile
    wire [2:0] w_bit_y    = w_sms_y[2:0];   // pixel row within tile

    // -- Name table base: reg2[3:1] * 0x800 --
    wire [13:0] w_name_base = {i_reg2[3:1], 11'b0};

    // -- Name table entry address (2 bytes per tile, 32 tiles per row = 64 bytes/row) --
    wire [13:0] w_name_addr = w_name_base
                            + {3'b0, w_tile_row, 6'b0}   // row * 64
                            + {8'b0, w_tile_col, 1'b0};  // col * 2

    // -- Name table entry --
    wire [7:0]  w_nt_lo    = r_vram[w_name_addr];
    wire [7:0]  w_nt_hi    = r_vram[w_name_addr + 14'd1];
    wire [8:0]  w_tile_num = {w_nt_hi[0], w_nt_lo};     // 9-bit tile number
    wire        w_h_flip   = w_nt_hi[1];                 // horizontal flip
    wire        w_v_flip   = w_nt_hi[2];                 // vertical flip
    wire        w_palette  = w_nt_hi[3];                 // palette select (0=BG, 1=sprite)

    // -- Apply flip --
    wire [2:0] w_px = w_h_flip ? (3'd7 - w_bit_x) : w_bit_x;
    wire [2:0] w_py = w_v_flip ? (3'd7 - w_bit_y) : w_bit_y;

    // -- Pattern data address: tile_num * 32 + row * 4 --
    wire [13:0] w_pat_base = {w_tile_num, 5'b0};                // tile_num << 5
    wire [13:0] w_pat_addr = w_pat_base + {9'b0, w_py, 2'b0};  // + row << 2

    // -- Bit position within plane byte (bit 7 = leftmost pixel) --
    wire [2:0] w_bit_pos = 3'd7 - w_px;

    // -- Read 4 bit-planes for this row --
    wire [7:0] w_plane0 = r_vram[w_pat_addr];
    wire [7:0] w_plane1 = r_vram[w_pat_addr + 14'd1];
    wire [7:0] w_plane2 = r_vram[w_pat_addr + 14'd2];
    wire [7:0] w_plane3 = r_vram[w_pat_addr + 14'd3];

    // -- 4-bit color index from interleaved bit planes --
    wire [3:0] w_color_idx = {w_plane3[w_bit_pos], w_plane2[w_bit_pos],
                              w_plane1[w_bit_pos], w_plane0[w_bit_pos]};

    // -- CRAM lookup: {palette_bit, color_index} = 5-bit CRAM address --
    wire [4:0] w_cram_idx = {w_palette, w_color_idx};
    wire [7:0] w_color    = r_cram[w_cram_idx];

    // -- SMS CRAM format: 0bxxBBGGRR (bits[5:4]=R, bits[3:2]=G, bits[1:0]=B) --
    wire w_r_px = w_color[5] | w_color[4];
    wire w_g_px = w_color[3] | w_color[2];
    wire w_b_px = w_color[1] | w_color[0];

    // -- Output: SMS pixel inside window, black elsewhere --
    assign o_r = w_in_sms ? w_r_px : 1'b0;
    assign o_g = w_in_sms ? w_g_px : 1'b0;
    assign o_b = w_in_sms ? w_b_px : 1'b0;

endmodule : sms_vdp_render
`default_nettype wire
