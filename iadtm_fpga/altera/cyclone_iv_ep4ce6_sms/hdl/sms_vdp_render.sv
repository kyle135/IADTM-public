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
//        - Mode 4 BG tiles: name table -> 4 bit-planes -> CRAM palette -> 8-bit RGB
//        - H/V tile flip support
//        - BG horizontal scroll (reg8) and vertical scroll (reg9, wraps at 224)
//
//      Sprite renderer (P4):
//        - Sprite attribute table (SAT) base from reg5[6:0]
//        - Sprite pattern page from reg6[2] (0x0000 or 0x2000)
//        - 8x8 or 8x16 sprite mode (reg1[1])
//        - Per-line sprite cache of slots 0-7 (filled at SMS line transition)
//        - First non-transparent sprite pixel wins; sprites always use upper CRAM
//
//      Line counter interrupt (P4):
//        - Counter loaded from reg10 at VBlank
//        - Decrements each active SMS scanline; fires o_line_int_n on underflow
//
//      Display geometry: SMS 256x192 at 2x scale (512x384), centered at (64,48)
//      within the 640x480 VGA active area.
//
// .--------------.---------------.---------------.
// | Parameter    | NTSC          |	PAL           |
// :--------------+---------------+---------------:
// | Master clock | 10.738635 MHz | 10.644606 MHz |
// | Pixel clock  | 5.369 MHz     | 5.322 MHz     |
// | Lines/frame  | 262           | 313           |
// | Refresh      | 59.92 Hz      | 49.70 Hz      |
// '--------------'---------------'---------------'
//
//                                        ┌─┬─┬─┬─┬─┬─┬─┐
//                                        │0│ │ │ │ │ │ │ 3
// ┌────┬────┬────┬────┐                  ├─┴─┴─┴─┴─┴─┴─┤ 
// │    │ 00 │ 01 │ 01 │ #8           ┌─┬─┼─┬─┬─┬─┬─┐   │ 7
// ├────┴────┴────┴────┤              │0│ │ │ │ │ │ │ 2 │
// │       B    G    R │              ├─┴─┴─┴─┴─┴─┴─┤   │ 11
// │ R+G = light yellow│          ┌─┬─┼─┬─┬─┬─┬─┐   │ 6 │
//                                │0│ │ │ │ │ │ │ 1 │   │ 15
//                                ├─┴─┴─┴─┴─┴─┴─┤   │10 │
//                            ┌─┬─┼─┬─┬─┬─┬─┐   │ 5 │   │ 19
//                            │1│ │ │ │ │ │ │ 0 │   │14 │
//                            ├─┴─┴─┴─┴─┴─┴─┤   │ 9 │   │ 23
//                            │             │ 4 │   │18 │
//                            │             │   │13 │   │ 27
//                            │             │ 8 │   │22 │
//                            │             │   │17 │   │ 31
//                            │             │12 │   │26─┘
//                            │             │   │21 │ 
//                            │             │16 │   │30
//                            │             │   │25─┘
//                            │             │20 │
//                            │             │   │29
// ┌──────────────┐           │             │24─┘
// │              │           │             │
// │              │           │             │28
// │              │           └─────────────┘
// │              │
// ├──────────────┤◄────────────────────────────────────────┐
// │   32 bytes   │                                         │
// ├──────────────┤                      0: First 16 colors │
// │              │                      1: Second 16 colors│
// │              │                  ┌─S/W─┐  ▲    ┌────────┴────────┐
// │              │                  │ USE │  │    │                 │
// │              │                  ┌─┬─┬─┬─┬┼┬─┬─┬─────────────────┐
// │              │                  │ │ │ │●│●│●│●│  Pattern Number │
// │              │                  └─┴─┴─┴┼┴─┴┼┴┼┴─┴─┴─┴─┴─┴─┴─┴─┴─┘
// │              │                         │   │ └──► 1=Flip Horiz; 0=No Flip
// │              │                         │   └────► 1=Flip Vert; 0=No Flip
// │              │                         │
// │   PATTERNS   │ 0: all sprites in     ◄─┘
// │              │    front of background     
// │              │ 1: background colors     ┌─────────────────────────────────┐
// │              │    1-15 in front of     .│┌─────┬─────┬─────────────┬─────┐│─────
// │              │    sprites          .    ││$0123│$0456│             │$0265││  ▲
// │              │                 .        │├─────┴─────┴─────────────┴─────┤│  │
// │              │             .            ││                               ││  │
// │              │         .                ││                               ││ 24 
// │              │     .                    ││                               ││ rows
// ├──────────────┤ .                        ││                               ││  │
// │   SCREEN     │                          ││                               ││  │
// │     MAP      │                          ││                               ││  ▼
// ├──────────────┤ .   .   .   .   .   .   .│└───────────────────────────────┘│─────
// └──────────────┘                          └─────────────────────────────────┘
//                                                         ???
//                                                    ┌─┬─┬─┬─┬───────┐
//                                                R7: │-│-│-│-│       │ 
//                                                    └─┴─┴─┴─┴─┴─┴─┴─┘
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_vdp_render
#(  parameter string CRAM_INIT_FILE = ""       // Optional simulation-only CRAM init file
)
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
    input  wire [7:0]  i_reg1,                 // Reg 1  (mode ctrl 2: bit1=8x16 spr)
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
    output wire [7:0]  o_r,                    // VGA red output (8-bit)
    output wire [7:0]  o_g,                    // VGA green output (8-bit)
    output wire [7:0]  o_b,                    // VGA blue output (8-bit)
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
    // High-level renderer pipeline.
    //
    //             +---------------------------+
    // CPU writes  |        VRAM (TDP)         |  render reads (scheduled)
    // ----------> |  Port A            Port B | --------------------------+
    //             +---------------------------+                           |
    //                                                                     v
    //             +-------------------------------+           +----------------+
    //             | NT_FETCH / preload sequencer  | --------> | BG/SPR pattern |
    //             +-------------------------------+           | row registers  |
    //                                                         +--------+-------+
    //                                                                     |
    //             +---------------------------+                            |
    // CPU writes  |        CRAM (DP)          | <---- final CRAM index ----+
    // ----------> |  Port A            Port B |
    //             +---------------------------+
    //                              |
    //                              v
    //                    RGB decode / output gate (in SMS window only)

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // SAT bases                                //---------------------------------------
    wire [13:0] w_sat_base;                     // 
    wire [13:0] w_sat_xn_base;                  // 
    // VRAM and CRAM storage                    //---------------------------------------
    wire        w_preload_sprite_23;            // 
    wire        w_preload_sprite_01;
    wire        w_preload_sprite_line;
    wire [ 4:0] w_preload_sprite_01_off;
    wire [ 5:0] w_vram_fetch_sel_req;
    wire [13:0] w_pat0_addr;
    wire [13:0] w_pat1_addr;
    wire [13:0] w_pat2_addr;
    wire [13:0] w_pat3_addr;

    logic [ 7:0] w_vram_cpu_rdata_i;
    logic [ 7:0] w_vram_render_rdata;
    logic [ 7:0] w_cram_pix_rdata;
    logic [ 7:0] w_cram_cpu_rdata_unused;
    logic [13:0] w_vram_cpu_addr;
    logic [13:0] w_vram_render_addr;
    logic [ 5:0] r_vram_fetch_sel;
    logic [ 4:0] r_cram_rd_addr;
    logic [ 7:0] r_nt_lo;
    logic [ 8:0] r_bg_tile_num;
    logic [ 2:0] r_bg_px;
    logic [ 2:0] r_bg_py;
    logic        r_bg_pal;
    logic [ 7:0] r_bg_pat0;
    logic [ 7:0] r_bg_pat1;
    logic [ 7:0] r_bg_pat2;
    logic [ 7:0] r_bg_pat3;
    logic [ 7:0] r_spr_pat0 [0:7];
    logic [ 7:0] r_spr_pat1 [0:7];
    logic [ 7:0] r_spr_pat2 [0:7];
    logic [ 7:0] r_spr_pat3 [0:7];
    logic [ 7:0] r_sat_y_shadow [0:63];
    logic [ 7:0] r_sat_x_shadow [0:63];
    logic [7 :0] r_sat_n_shadow [0:63];
    logic        r_sprite_ovr;
    logic        r_sprite_col;

    // BG tile renderer (scrolled coordinates)
    wire [4:0]  w_tile_col;
    wire [4:0]  w_tile_row;
    wire [2:0]  w_bit_x;
    wire [2:0]  w_bit_y;
    wire [13:0] w_name_base;
    wire [13:0] w_name_addr;

    wire w_in_sms_v;
    wire w_in_sms_h;
    wire w_in_sms;

    wire [8:0] w_sms_x_full;
    wire [8:0] w_sms_y_full;
    wire [7:0] w_sms_x;
    wire [7:0] w_sms_y;
    // Sprite Cache                     //-----------------
    logic [7:0] r_spr_x    [0:7];       // 
    logic [7:0] r_spr_tile [0:7];       // 
    logic [7:0] r_spr_row  [0:7];       // pixel row within tile (y - sy - 1)
    logic       r_spr_valid[0:7];       // 
    logic [7:0] r_prev_sms_y;           //
    integer     si;                     //
    // Sprite pixel computation         //-------------------------------
    wire [7:0] w_in_x;                  // one bit per slot    
    
    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    
    // Memory wrappers
    assign w_preload_sprite_23 = w_in_sms_v && i_active_video && (i_h_count < 11'd24);
    assign w_preload_sprite_01 = w_in_sms_v && i_active_video && (i_h_count >= 11'd32) && (i_h_count < 11'd40);
    assign w_preload_sprite_line = w_preload_sprite_23 || w_preload_sprite_01;
    assign w_preload_sprite_01_off = 5'(i_h_count[4:0] - 6'd32);
    assign w_vram_fetch_sel_req = w_preload_sprite_23 ? (6'd40 + i_h_count[4:0]) :
                                      w_preload_sprite_01 ? (6'd32 + w_preload_sprite_01_off) :
                                      {2'b00, i_h_count[3:0]};
    assign w_pat0_addr = {r_bg_tile_num, 5'b0} + {9'b0, r_bg_py, 2'b0};
    assign w_pat1_addr = w_pat0_addr + 14'd1;
    assign w_pat2_addr = w_pat0_addr + 14'd2;
    assign w_pat3_addr = w_pat0_addr + 14'd3;
    // Build the base sprite pattern address (plane 0) for the current sprite row.
    // Address layout:
    //   {pattern_page, tile_index, row_within_tile[2:0], plane_select[1:0]}
    // where plane_select is forced to 2'b00 here and added later by fetch logic.
    //
    // 8x16 mode details:
    //   - Sprite patterns are fetched from an even-aligned tile pair.
    //   - row[3] selects top (0) or bottom (1) tile of the 16-pixel sprite.
    //   - row[2:0] selects the line within that 8-line tile.
    //
    // `automatic` ensures per-call temporary storage (no shared static locals).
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

    // Select sprite slot base and append the bit-plane byte offset (0..3).
    // During sprite-preload cycles, this function is used by the VRAM render-address
    // scheduler to convert {slot, plane} into a concrete VRAM byte address.
    function automatic [13:0] f_spr_fetch_addr;
        input [2:0] i_slot;
        input [1:0] i_plane;
        input       i_sprite_8x16;
        input       i_pat_page;
        begin
            case (i_slot)
                3'd0: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[0], r_spr_row[0], i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd1: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[1], r_spr_row[1], i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd2: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[2], r_spr_row[2], i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd3: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[3], r_spr_row[3], i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd4: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[4], r_spr_row[4], i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd5: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[5], r_spr_row[5], i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                3'd6: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[6], r_spr_row[6], i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
                default: f_spr_fetch_addr = f_spr_pat0_addr(r_spr_tile[7], r_spr_row[7], i_sprite_8x16, i_pat_page) + {12'd0, i_plane};
            endcase
        end
    endfunction

    assign w_vram_cpu_addr = i_vram_wr ? i_vram_addr : i_vram_cpu_rd_addr;

    // VRAM render-address scheduler (drives Port-B read address):
    //   - Normal BG path (w_preload_sprite_line=0) uses a 6-step micro-sequence
    //     selected by w_vram_fetch_sel_req[3:0]:
    //       0: name table low byte      (tile number[7:0])
    //       1: name table high/attrs    (tile[8], H/V flip, palette)
    //       2: pattern plane 0 byte
    //       3: pattern plane 1 byte
    //       4: pattern plane 2 byte
    //       5: pattern plane 3 byte
    //     Other selector values fall back to plane-3 address.
    //
    //   - Sprite preload windows repurpose early left-border cycles to read sprite
    //     pattern planes ahead of the SMS active region:
    //       h_count 0..23   -> slots 2..7 (selectors 40..63)
    //       h_count 32..39  -> slots 0..1 (selectors 32..39)
    //       fetch_sel_req[4:2] = sprite slot index
    //       fetch_sel_req[1:0] = plane index (0..3)
    //     Address generation is delegated to f_spr_fetch_addr().
    //
    // Timing note:
    //   true_dual_port_memory is configured with REGISTERED=1 for VRAM, so the
    //   read data arrives one clock after this address is presented. NT_FETCH
    //   uses r_vram_fetch_sel (registered selector) to keep decoded phase and
    //   returned data aligned cycle-to-cycle.
    assign w_vram_render_addr = w_preload_sprite_line ?
                                f_spr_fetch_addr(w_vram_fetch_sel_req[4:2], w_vram_fetch_sel_req[1:0], i_reg1[1], i_reg6[2]) :
                                (w_vram_fetch_sel_req[3:0] == 4'h0) ? w_name_addr :
                                (w_vram_fetch_sel_req[3:0] == 4'h1) ? (w_name_addr + 14'd1) :
                                (w_vram_fetch_sel_req[3:0] == 4'h2) ? w_pat0_addr :
                                (w_vram_fetch_sel_req[3:0] == 4'h3) ? w_pat1_addr :
                                (w_vram_fetch_sel_req[3:0] == 4'h4) ? w_pat2_addr :
                                (w_vram_fetch_sel_req[3:0] == 4'h5) ? w_pat3_addr :
                                w_pat3_addr;



    assign o_vram_cpu_rdata = w_vram_cpu_rdata_i;

    // Window detection and SMS pixel coordinates
    // VGA-to-SMS coordinate mapping.
    // VGA active area is 640x480. SMS image is 256x192, doubled to 512x384 and
    // centered at (SMS_XOFF, SMS_YOFF) = (64, 48).
    //
    //   VGA X: 64 ............................................... 575
    //           |<--------------- 512 pixels ------------------->|
    //   SMS X:       0                ...                     255
    //                 ^ divide-by-2 after subtracting XOFF
    //
    //   VGA Y: 48 ............................................... 431
    //           |<--------------- 384 pixels ------------------->|
    //   SMS Y:       0                ...                     191
    //                 ^ divide-by-2 after subtracting YOFF
    assign w_in_sms_h = (i_h_count >= 11'(SMS_XOFF)) && (i_h_count < 11'(SMS_XOFF + SMS_XW));
    assign w_in_sms_v = (i_v_count >= 11'(SMS_YOFF)) && (i_v_count < 11'(SMS_YOFF + SMS_YH));
    assign w_in_sms   = w_in_sms_h && w_in_sms_v && i_active_video;

    assign w_sms_x_full = (i_h_count - 11'(SMS_XOFF)) >> 1;
    assign w_sms_y_full = (i_v_count - 11'(SMS_YOFF)) >> 1;
    assign w_sms_x = w_sms_x_full[7:0];
    assign w_sms_y = w_sms_y_full[7:0];

    //-----------------------------------------------------------------------------------
    // BG scroll
    //-----------------------------------------------------------------------------------
    // Horizontal: (sms_x + reg8) mod 256
    wire [7:0] w_scr_x = w_sms_x + i_reg8;

    // Vertical: (sms_y + reg9) mod 224 (192-line mode wraps at 224 pixels)
    wire [8:0] w_raw_y = {1'b0, w_sms_y} + {1'b0, i_reg9};
    wire [7:0] w_scr_y = (w_raw_y >= 9'd224) ? w_raw_y[7:0] - 8'd224 : w_raw_y[7:0];


    // BG tile renderer (scrolled coordinates)
    assign w_tile_col  = w_scr_x[7:3];
    assign w_tile_row  = w_scr_y[7:3];
    assign w_bit_x     = w_scr_x[2:0];
    assign w_bit_y     = w_scr_y[2:0];
    assign w_name_base = {i_reg2[3:1], 11'b0};
    assign w_name_addr = w_name_base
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
    // Sprite line cache - filled once per SMS scanline
    //-----------------------------------------------------------------------------------
    // Sprite cache overview.
    // This block snapshots sprite attributes into a small per-line cache so pixel
    // selection can be done without SAT address math in the hot combinational path.
    //
    // 1) SAT shadow mirrors CPU writes in real time
    //
    //     VRAM write port
    //         |
    //         +--> [w_sat_base .. w_sat_base+63]   --> r_sat_y_shadow[0..63]
    //         |
    //         +--> [w_sat_xn_base .. +127] even    --> r_sat_x_shadow[0..63]
    //         |
    //         +--> [w_sat_xn_base .. +127] odd     --> r_sat_n_shadow[0..63]
    //
    // 2) On each new SMS scanline (w_new_sms_line), cache 8 sprite candidates
    //
    //     For si = 0..7:
    //       r_spr_x[si]    <= r_sat_x_shadow[si]
    //       r_spr_tile[si] <= r_sat_n_shadow[si]
    //       r_spr_row[si]  <= sms_y - sat_y - 1
    //       r_spr_valid[si]<= f_act(sat_y, sms_y, sprite_height)
    //
    // 3) Later in pixel stage, w_in_x[] and priority select use this cache
    //    (lowest-index visible sprite wins).
    //
    // Data layout diagram
    // -------------------
    //   SAT shadow arrays                     Per-line cache arrays
    //   -----------------                     ---------------------
    //   r_sat_y_shadow[0..63]       -----+      r_spr_x[0..7]
    //   r_sat_x_shadow[0..63]       --+  |      r_spr_tile[0..7]
    //   r_sat_n_shadow[0..63]       -+|  |      r_spr_row[0..7]
    //                                 || |      r_spr_valid[0..7]
    //   on w_new_sms_line ------------++-+-->  (snapshot for current line)
    //
    // Timing sketch (per scanline)
    // ----------------------------
    //   sms_y changes:      |^^^^ new line ^^^^|
    //   w_new_sms_line:     ___/----\________________
    //   cache update:       ___[copy+classify]_______
    //   pixel use:          _________[consume]_______
    //
    // Notes:
    //   - sy == 8'hD0 marks sprite-end/inactive in f_act().
    //   - sprite height comes from reg1[1] (8 or 16).
    //   - SAT scan stops at the first 0xD0 terminator, matching SMS list semantics.
    //   - The first 8 active sprites on the line are cached for rendering.
    //   - A 9th active sprite raises the overflow flag for the status path.

    // Return whether sprite Y entry `sy` is active on the current SMS scanline.
    // SMS SAT semantics:
    //   - sy == 8'hD0 is treated as an end marker (inactive).
    //   - Visible range is [sy + 1, sy + 1 + h), where h is 8 or 16.
    // This result gates per-line sprite cache validity for each candidate slot.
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

    //-----------------------------------------------------------------------------------
    // Sprite pixel computation (combinational, first non-transparent slot wins)
    //-----------------------------------------------------------------------------------
    // Sprite pixel selection flow.
    //
    //  r_spr_* cache (8 slots) --> in-range test (w_in_x[si])
    //                               |
    //                               +--> per-slot color index (w_spr_cidxN)
    //                                       |
    //                                       +--> transparency test (cidx != 0)
    //                                               |
    //                                               +--> w_spr_pix[si]
    //                                                       |
    //                                                       +--> priority encoder
    //                                                             (lowest si wins)
    //                                                                  |
    //                                                                  +--> w_spr_sel
    //                                                                  +--> w_spr_cidx
    //                                                                  +--> w_spr_hit
    //
    // Collision flag behavior (SMS status approximation):
    //   If more than one sprite is opaque at the current pixel,
    //   r_sprite_col is set and remains set until i_status_clr.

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

    wire [3:0] w_spr_cover_count = {3'b000, w_spr_pix[0]} + {3'b000, w_spr_pix[1]} +
                                   {3'b000, w_spr_pix[2]} + {3'b000, w_spr_pix[3]} +
                                   {3'b000, w_spr_pix[4]} + {3'b000, w_spr_pix[5]} +
                                   {3'b000, w_spr_pix[6]} + {3'b000, w_spr_pix[7]};

    assign w_spr_cidx = (w_spr_sel == 3'd0) ? w_spr_cidx0 :
                        (w_spr_sel == 3'd1) ? w_spr_cidx1 :
                        (w_spr_sel == 3'd2) ? w_spr_cidx2 :
                        (w_spr_sel == 3'd3) ? w_spr_cidx3 :
                        (w_spr_sel == 3'd4) ? w_spr_cidx4 :
                        (w_spr_sel == 3'd5) ? w_spr_cidx5 :
                        (w_spr_sel == 3'd6) ? w_spr_cidx6 :
                        w_spr_cidx7;

    // Sprites use upper 16 CRAM entries (cram[16..31])
    wire [4:0]  w_spr_cram  = {1'b1, w_spr_cidx};

    // Final pixel: sprite over BG when sprite is non-transparent
    // Final palette path.
    //
    //   BG path:      pattern planes -> bg_cidx -> bg_cram_index
    //   Sprite path:  pattern planes -> spr_cidx -> spr_cram_index (upper 16)
    //                                      |
    //                        choose sprite when non-zero + in-range
    //                                      v
    //                              w_final_cram (5 bits)
    //                                      |
    //                          registered into r_cram_rd_addr
    //                                      |
    //                                CRAM read returns byte
    //                                      |
    //                        decode xxBBGGRR to 8-bit RGB
    //                                      |
    //                          gate to black outside SMS window
    wire [4:0]  w_final_cram  = (w_spr_hit) ? w_spr_cram : w_bg_cram;

    // CRAM format: 0bxxBBGGRR, where each channel is 2 bits.
    // Use a slightly perceptual transfer curve instead of linear replication.
    function automatic [7:0] f_sms_ch2_to_u8;
        input [1:0] i_ch;
        begin
            case (i_ch)
                2'b00: f_sms_ch2_to_u8 = 8'h00;
                2'b01: f_sms_ch2_to_u8 = 8'h5B;
                2'b10: f_sms_ch2_to_u8 = 8'hB2;
                default: f_sms_ch2_to_u8 = 8'hFF;
            endcase
        end
    endfunction

    wire [7:0] w_r_px = f_sms_ch2_to_u8(w_cram_pix_rdata[1:0]);
    wire [7:0] w_g_px = f_sms_ch2_to_u8(w_cram_pix_rdata[3:2]);
    wire [7:0] w_b_px = f_sms_ch2_to_u8(w_cram_pix_rdata[5:4]);

    assign o_r = w_in_sms ? w_r_px : 8'h00;
    assign o_g = w_in_sms ? w_g_px : 8'h00;
    assign o_b = w_in_sms ? w_b_px : 8'h00;

    //-----------------------------------------------------------------------------------
    // Line counter interrupt
    //-----------------------------------------------------------------------------------
    // Counts each active SMS scanline (one per two VGA lines).
    // Fires o_line_int_n for one pixel clock when counter underflows from 0.
    //
    // State sketch:
    //
    //   VBlank edge:
    //       r_line_cnt <= reg10
    //
    //   Each w_line_tick:
    //       if r_line_cnt == 0:
    //           r_line_cnt <= reg10
    //           r_line_int <= 1 for this cycle
    //       else:
    //           r_line_cnt <= r_line_cnt - 1
    //
    // Timeline (simplified):
    //   tick:      |    |    |    |    |
    //   counter:   03 -> 02 -> 01 -> 00 -> reload(reg10)
    //   line_int:  0     0     0     1      0

    logic [7:0] r_line_cnt;
    logic       r_line_int;

    // Trigger at first pixel of each even-numbered VGA line inside active SMS area
    wire w_line_tick = (i_h_count == 11'd1) && w_in_sms_v && (i_v_count[0] == 1'b0);
    // VBlank reload: just after SMS active area ends
    wire w_vblank    = (i_v_count >= 11'(SMS_YOFF + SMS_YH)) && (i_h_count == 11'd0);

    assign o_line_int_n = ~r_line_int;
    assign o_sprite_ovr = r_sprite_ovr;
    assign o_sprite_col = r_sprite_col;

    assign w_sat_base    = {i_reg5[6:0], 7'b0};
    assign w_sat_xn_base = w_sat_base + 14'd128;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    // NT_FETCH capture state machine.
    // r_vram_fetch_sel tags which payload is expected from the current VRAM
    // read-return cycle (REGISTERED=1 memory).
    //
    //   selector  payload captured
    //   --------  ---------------------------------------------
    //   0x0       name-table low byte   -> r_nt_lo
    //   0x1       name attrs/high       -> tile[8], flip bits, palette
    //   0x2       BG plane 0            -> r_bg_pat0
    //   0x3       BG plane 1            -> r_bg_pat1
    //   0x4       BG plane 2            -> r_bg_pat2
    //   0x5       BG plane 3            -> r_bg_pat3
    //   0x20..    sprite preload plane bytes for cached sprite slots
    //
    // Timing relationship:
    //   cycle N:   w_vram_fetch_sel_req selects next address
    //   cycle N+1: w_vram_render_rdata returns; decoded by r_vram_fetch_sel
    //
    //   req:   [N] [N+1] [N+2] ...
    //   data:      [N] [N+1] ...    (one-cycle delayed)
    //   sel :      [N] [N+1] ...    (registered to align with data)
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
            if ((r_vram_fetch_sel >= 6'd32) && (r_vram_fetch_sel <= 6'd63)) begin
                case (r_vram_fetch_sel[1:0])
                    2'd0: r_spr_pat0[r_vram_fetch_sel[4:2]] <= w_vram_render_rdata;
                    2'd1: r_spr_pat1[r_vram_fetch_sel[4:2]] <= w_vram_render_rdata;
                    2'd2: r_spr_pat2[r_vram_fetch_sel[4:2]] <= w_vram_render_rdata;
                    default: r_spr_pat3[r_vram_fetch_sel[4:2]] <= w_vram_render_rdata;
                endcase
            end else begin
                case (r_vram_fetch_sel)
                    6'd0: r_nt_lo <= w_vram_render_rdata;
                    6'd1: begin
                        r_bg_tile_num <= {w_vram_render_rdata[0], r_nt_lo};
                        r_bg_px <= w_vram_render_rdata[1] ? (3'd7 - w_bit_x) : w_bit_x;
                        r_bg_py <= w_vram_render_rdata[2] ? (3'd7 - w_bit_y) : w_bit_y;
                        r_bg_pal <= w_vram_render_rdata[3];
                    end
                    6'd2: r_bg_pat0 <= w_vram_render_rdata;
                    6'd3: r_bg_pat1 <= w_vram_render_rdata;
                    6'd4: r_bg_pat2 <= w_vram_render_rdata;
                    6'd5: r_bg_pat3 <= w_vram_render_rdata;
                    default: begin
                    end
                endcase
            end

            r_vram_fetch_sel <= w_vram_fetch_sel_req;
        end
    end : NT_FETCH

    always_ff @(posedge i_clk, negedge i_rstn) begin : SPRITE_CACHE
        integer active_count;
        integer cache_idx;
        logic scan_stop;
        logic sprite_active;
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
            if (i_status_clr)
                r_sprite_ovr <= 1'b0;

            if (i_vram_wr) begin
                if ((i_vram_addr >= w_sat_base) && (i_vram_addr < (w_sat_base + 14'd64))) begin
                    r_sat_y_shadow[(i_vram_addr - w_sat_base) & 14'h003F] <= i_vram_wdata;
                end
                if ((i_vram_addr >= w_sat_xn_base) && (i_vram_addr < (w_sat_xn_base + 14'd128))) begin
                    if (((i_vram_addr - w_sat_xn_base) & 14'd1) == 14'd0)
                        r_sat_x_shadow[((i_vram_addr - w_sat_xn_base) >> 1) & 14'h003F] <= i_vram_wdata;
                    else
                        r_sat_n_shadow[((i_vram_addr - w_sat_xn_base) >> 1) & 14'h003F] <= i_vram_wdata;
                end
            end

            r_prev_sms_y <= w_sms_y;
            if (w_new_sms_line) begin
                active_count = 0;
                cache_idx = 0;
                scan_stop = 1'b0;
                for (si = 0; si < 8; si = si + 1) begin
                    r_spr_x[si] <= 8'h00;
                    r_spr_tile[si] <= 8'h00;
                    r_spr_row[si] <= 8'h00;
                    r_spr_valid[si] <= 1'b0;
                end
                for (si = 0; si < 64; si = si + 1) begin
                    if (!scan_stop) begin
                        if (r_sat_y_shadow[si] == 8'hD0) begin
                            scan_stop = 1'b1;
                        end else begin
                            sprite_active = f_act(r_sat_y_shadow[si], w_sms_y, w_spr_h);
                            if (sprite_active) begin
                                active_count = active_count + 1;
                                if (cache_idx < 8) begin
                                    r_spr_x[cache_idx] <= r_sat_x_shadow[si];
                                    r_spr_tile[cache_idx] <= r_sat_n_shadow[si];
                                    r_spr_row[cache_idx] <= w_sms_y - r_sat_y_shadow[si] - 8'd1;
                                    r_spr_valid[cache_idx] <= 1'b1;
                                    cache_idx = cache_idx + 1;
                                end
                            end
                        end
                    end
                end
                if (active_count > 8)
                    r_sprite_ovr <= 1'b1;
            end
        end
    end : SPRITE_CACHE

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

    always_ff @(posedge i_clk or negedge i_rstn) begin : CRAM_RD_ADDR
        if (!i_rstn)
            r_cram_rd_addr <= 5'd0;
        else
            r_cram_rd_addr <= w_final_cram;
    end : CRAM_RD_ADDR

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

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------

    // Memory interface summary.
    //
    //                +--------------------------------+
    // CPU interface  | VRAM Port A                    |
    // i_vram_* ----> | write/read for host accesses   |
    //                +--------------------------------+
    //                             ||
    //                             || shared memory array
    //                             ||
    //                +--------------------------------+
    // Render path    | VRAM Port B                    |
    // scheduler ---> | read-only fetch for BG/SPR     |
    //                +--------------------------------+
    //
    // CRAM follows the same concept:
    //   - Port A: CPU writes palette entries
    //   - Port B: renderer reads selected palette entry per pixel

    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              //  Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 8                 ), // Data width in bits
        .N                  ( 16384             ), // Number of elements in memory
        .A                  ( 14                ), // Address width in bits
        .REGISTERED         ( 1                 ), // Registered output
        .RESET_RDAT         ( 0                 )) // Reset read data to zero
    u_vram                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A (CPU write)                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [ 1] Clock input
        .i_arstn            ( 1'b1              ), // [ 1] Active-low reset
        .i_aadr             ( w_vram_cpu_addr   ), // [14] Address input
        .i_aena             ( 1'b1              ), // [ 1] Enable input
        .i_awena            ( i_vram_wr         ), // [ 1] Write enable input
        .i_awstrb           ( 1'b1              ), // [ 1] Write strobe input
        .i_awdat            ( i_vram_wdata      ), // [ 8] Write data input
        .o_ardat            ( w_vram_cpu_rdata_i), // [ 8] Read data output
        //-----------------------------------------//------------------------------------
        // Port B (VDP read)                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_bclk             ( i_clk             ), // [ 1] Clock input
        .i_brstn            ( 1'b1              ), // [ 1] Active-low reset
        .i_badr             ( w_vram_render_addr), // [14] Address input
        .i_bena             ( 1'b1              ), // [ 1] Enable input
        .i_bwena            ( 1'b0              ), // [ 1] Write enable input
        .i_bwstrb           ( 1'b0              ), // [ 1] Write strobe input
        .i_bwdat            ( 8'h00             ), // [ 8] Write data input
        .o_brdat            ( w_vram_render_rdata));// [ 8] Read data output

    sms_ram_dp
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              //  Descriptions
        //-----------------------------------------//------------------------------------
        .DATA_W             ( 8                 ), // Data width in bits
        .ADDR_W             ( 5                 ), // Address width in bits
        .DEPTH              ( 32                ), // Number of elements in memory
        .MEM_INIT_FILE      ( CRAM_INIT_FILE    )) // Optional simulation-only init file
    u_cram                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A (CPU write)                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [ 1] Clock input
        .i_we_a             ( i_cram_wr         ), // [ 1] Write enable
        .i_addr_a           ( i_cram_addr       ), // [ 5] Write address
        .i_wdata_a          ( i_cram_wdata      ), // [ 8] Write data
        .o_rdata_a          ( w_cram_cpu_rdata_unused ), // [ 8] Read data (unused)
        //-----------------------------------------//------------------------------------
        // Port B (VDP read)                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_we_b             ( 1'b0              ), // [ 1] Write enable
        .i_addr_b           ( r_cram_rd_addr    ), // [ 5] Read address
        .i_wdata_b          ( 8'h00             ), // [ 8] Write data (unused)
        .o_rdata_b          ( w_cram_pix_rdata) ); // [ 8] Read data

endmodule : sms_vdp_render
`default_nettype wire
