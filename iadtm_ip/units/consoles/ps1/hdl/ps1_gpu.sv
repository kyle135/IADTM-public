//---------------------------------------------------------------------------------------
// File Name: ps1_gpu.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 GPU (Graphics Processing Unit)
//      Custom 2D/3D rasterizer with 1 MB of dedicated VRAM. The CPU talks to
//      the GPU through exactly two 32-bit ports:
//        GP0 (0x1F801810) - drawing commands / packet data (write),
//                            VRAM readback / "GPUREAD" (read)
//        GP1 (0x1F801814) - display control commands (write),
//                            GPUSTAT status register (read)
//      DMA channel 2 (ps1_dma) has its own port: i_dma_wr pushes a word into the GP0
//      FIFO as a GP0 write would (only while o_dma_wrdy, the FIFO not full), i_dma_rd
//      takes GPUREAD (o_dma_rdat) as a GP0 read would (only while o_dma_rrdy, no VRAM
//      word being fetched), and o_dma_req is GPUSTAT 25.
//
//      Gate 5 so far: display control, video timing, VRAM (ps1_vram), every GP0
//      drawing command, and a VGA scan-out of the display area (ps1_gpu_scanout,
//      640 x 480 on i_vclk; VRAM_ROWS cuts VRAM for a board that cannot hold 1 MB). The
//      registers follow psx-spx and DuckStation for a v2 GPU (GPU info index 7
//      reads 2; GPUSTAT bit 13 reads 1 while interlace is off):
//        * GP0 words go through a 16-word FIFO (a word that finds it full is
//          dropped) to an executor that takes one word or writes one pixel per
//          cycle: E1h-E6h set the rendering attributes (GPUSTAT 0-12 and 15), 1Fh
//          raises the interrupt, 02h fills a rectangle (x down and width up to 16
//          pixels, the 24-bit colour cut to 15 bits, no mask bit), A0h writes the
//          CPU's pixels (two per word; an odd width drops the last word's second),
//          C0h sends VRAM to the CPU through GPUREAD (each read waits until its two
//          pixels are fetched, in raster order), and 80h copies a rectangle (two
//          cycles a pixel). A0h and 80h set bit 15 when E6h bit 0 is set; E6h bit 1
//          (skip masked pixels) applies to drawing only. Rectangles wrap around VRAM.
//        * Flat rectangles (60h-7Bh without the texture bit; variable, 1x1, 8x8 and
//          16x16): the vertex plus the E5h offset, truncated to 11 signed bits, is
//          clipped to the E3h/E4h drawing area (inclusive); each pixel is read, then
//          written unless E6h bit 1 is set and it has bit 15, opaque or blended by
//          E1h bits 5-6 (B/2+F/2, B+F, B-F, B+F/4, clamped), with E6h bit 0 as bit 15.
//        * Flat and Gouraud triangles and quads (20h-23h, 28h-2Bh, 30h-33h,
//          38h-3Bh; a quad is (v0,v1,v2) and (v2,v1,v3), as DuckStation splits it):
//          vertex + offset, culled at 1024 or more wide, 512 or more
//          high, or zero area; rows y0 <= y < y2 of the y-sorted vertices, and on
//          each row ceil(left crossing) <= x < ceil(right crossing), as DuckStation
//          draws them. Each edge is walked with an integer and a remainder; each
//          span is clipped to the drawing area and drawn like a rectangle row (no
//          dithering for flat polygons; the 480i skip of the displayed field's
//          rows is not applied yet). Gouraud colour, per DuckStation: the origin
//          vertex is picked by x before the sort; each channel's step is
//          (N * 4096 / det, truncated) << 12, mod 2^32 (six divisions on one
//          10-cycle divider, four bits a cycle); the value at a pixel is C_tl * 2^24 + 2^23 +
//          dC/dx (x - x_tl) + dC/dy (y - y_tl), mod 2^32, set at each span's first
//          pixel and stepped by dC/dx; its top byte, plus the 4 x 4 dither offset
//          when E1h bit 9 is set, shifted down 3 and clamped, is the 5-bit channel.
//        * Textured rectangles (64h-7Fh): the page, colour mode and flips from E1h,
//          UV and CLUT from the second word, the E2h window, texels from a 4-bit or
//          8-bit CLUT (through a 256-entry cache reloaded only when the CLUT word
//          changes or an 8-bit texture finds a 4-bit load; GP0 01h and GP1 00h/01h
//          empty it) or 15-bit direct; a 0000h texel is not drawn, semi-transparency
//          applies only to texels with bit 15, modulation is (texel * colour) >> 7
//          clamped unless raw, and bit 15 is the texel's. Three cycles a pixel, two
//          when its texel is in the word the pixel before it used. The pixel already
//          there is read only to blend or for E6h bit 1 (flat shapes then draw a
//          pixel a cycle without it).
//        * Textured triangles and quads (24h-27h, 2Ch-2Fh, 34h-37h, 3Ch-3Fh): a UV
//          word after each vertex; the first carries the CLUT, the second the texture
//          page (E1h bits 0-8 and 11; 9-10 and the flips stay). U and V are
//          interpolated as the colours are (four more divisions), never flipped, then
//          windowed; texels as for rectangles, but modulation is ((texel * colour)
//          >> 4, plus the dither offset when E1h bit 9 is set) >> 3, clamped, with the
//          interpolated colour on a shaded polygon. A CLUT reload runs before the first
//          triangle.
//        * Lines and polylines (40h-5Fh), as DuckStation's DrawLine: vertex + offset;
//          a segment 1024 or more wide or 512 or more high is not drawn; k = max(|dx|,
//          |dy|), k + 1 pixels; the ends swap when x0 >= x1; x and y step in 11.32 by
//          ((d << 32) +/- (k - 1)) / k from x0 + 1/2 - 2^-22 and y0 + 1/2 (- 2^-22 if
//          dy < 0), colours by (d << 12) / k truncated (two or five divisions on a
//          46-cycle divider); a pixel inside the drawing area is drawn as a 1 x 1
//          rectangle, dithered whenever E1h bit 9 is set. A polyline takes a vertex at
//          a time until a 5xxx5xxx word where a vertex (or a shaded one's colour)
//          starts. Other GP0 words are one-word no-ops.
//        * GP1 00h resets the registers (GPUSTAT 14802000h, display ranges
//          200h-C00h and 10h-100h) but not the timing, GPUREAD or 09h; 02h
//          acknowledges the interrupt; 03h-09h set the display enable, DMA
//          direction, display start and ranges, mode and VRAM size; 10h-1Fh latch
//          GPU info into GPUREAD (index 2-5: the E2h-E5h values, 7: 2, 8: 0, others
//          keep the latch). Other GP1 commands do nothing.
//        * GPUSTAT 26 is idle (FIFO empty, nothing running), 27 a VRAM-to-CPU
//          transfer under way, 28 ready for DMA (not filling, copying or sending,
//          FIFO not full), 25 the DMA request by direction (FIFO: not full; CPU-to-
//          GP0: bit 28; GPUREAD: bit 27). GP1 01h, and 00h, empty the FIFO and stop
//          the command.
//      Video timing: the video clock runs at 715909/451584 (NTSC) or
//      709379/451584 (PAL) GPU ticks per system clock (53.693175 or 53.203425 MHz
//      over 33.8688 MHz), with 3413 or 3406 ticks per scanline and 263 or 314
//      scanlines per frame, one fewer in the odd interlaced field. hblank covers
//      ticks 0-487 and 3288 (NTSC) or 3300 (PAL) on; vblank starts on reaching
//      GP1(07h)'s Y2 and ends on reaching Y1, so a Y2 past the frame stops it. The
//      dot clock is the video clock / 10, 8, 5, 4 or 7 (256, 320, 512, 640, 368
//      wide). GPUSTAT 31 is 0 in vblank, the field in 480i, and otherwise the
//      parity of the VRAM row on display. From power-up the timing starts at line
//      16, the first displayed line, outside vblank.
//      VRAM outside the GPU (EXT_VRAM = 1, FEAT-091): port A and the scan-out's port
//      come out as o_vram_* and o_scan_vaddr / i_scan_vdat / i_scan_vdat2, the scan-out
//      reads through a line buffer (ps1_gpu_scanout LBUF = 1: two halfwords a read, the
//      next line's row and span on o_scan_lreq_*, step 3), and i_vram_wait holds the
//      drawing engine. A request on port A (o_vram_we or o_vram_re) is taken in a cycle
//      when i_vram_wait is low; a write is then done, and a read's data is on i_vram_rdat
//      in the first later cycle when i_vram_wait is low, and stays there until the next
//      taken read's data replaces it. While i_vram_wait is high the drawing engine's
//      registers, its FIFO pops and the CLUT cache hold, and the request stays on the
//      port; GP0 pushes, GP1, GPUSTAT and the video timing go on, and GP1 00h or 01h
//      may drop a request not yet taken. The memory may raise the wait only in a cycle
//      with a request or after a taken read. With EXT_VRAM = 0, VRAM is ps1_vram inside
//      the GPU and i_vram_wait is not used.
//      Two more outputs save the outside VRAM waits. o_vram_w4 makes a write one of four
//      pixels, x to x + 3 (x a multiple of 4), all o_vram_wdat: opaque flat rectangles and
//      polygons, and fills, so these take a cycle per four pixels. o_vram_pf, with a read,
//      says which line of 16 pixels will be read next; it is a hint and may be wrong. Both
//      are 0 or harmless with EXT_VRAM = 0.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_gpu
#(
    parameter int VRAM_ROWS = 512,      // VRAM rows held (ps1_vram); 512 is the PS1's
    parameter bit EXT_VRAM  = 1'b0      // 1: VRAM outside the GPU, on the o_vram_* ports
)
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire         i_gp1,          // 0 = GP0 (data) access, 1 = GP1 (control) access
    input  wire  [31:0] i_wdat,         // Write data (GP0 command/packet or GP1 control word)
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data (GPUREAD on GP0, GPUSTAT on GP1)
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // DMA2 (GPU) FIFO feed             // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_dma_wr,       // Push i_dma_wdat into the GP0 FIFO (o_dma_wrdy only)
    input  wire  [31:0] i_dma_wdat,     // The word
    output logic        o_dma_wrdy,     // The GP0 FIFO has room
    input  wire         i_dma_rd,       // Take GPUREAD (o_dma_rrdy only)
    output logic [31:0] o_dma_rdat,     // GPUREAD
    output logic        o_dma_rrdy,     // GPUREAD holds a word (none being fetched)
    output logic        o_dma_req,      // GPUSTAT 25: the DMA request by direction
    //----------------------------------//-----------------------------------------------
    // Video timing / pixel output      // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_vclk,         // VGA pixel clock (25.175 MHz) for the scan-out
    output wire         o_vga_hsync,    // VGA horizontal sync (active low)
    output wire         o_vga_vsync,    // VGA vertical sync (active low)
    output wire  [ 7:0] o_vga_r,        // VGA red signal (8-bit)
    output wire  [ 7:0] o_vga_g,        // VGA green signal (8-bit)
    output wire  [ 7:0] o_vga_b,        // VGA blue signal (8-bit)
    output wire         o_vga_de,       // In the visible 640 x 480
    //----------------------------------//-----------------------------------------------
    // Video timing (to the timers and the interrupt controller)
    //----------------------------------//-----------------------------------------------
    output wire         o_hblank,       // Horizontal blank (timer 0 gate, timer 1 clock)
    output wire         o_vblank,       // Vertical blank (timer 1 gate, IRQ0 on its rise)
    output wire         o_dot,          // One-cycle pulse per dot (timer 0 clock)
    //----------------------------------//-----------------------------------------------
    // VRAM outside the GPU (EXT_VRAM = 1; otherwise outputs only, inputs unused)
    //----------------------------------//-----------------------------------------------
    output logic        o_vram_we,      // Port A write
    output logic [18:0] o_vram_waddr,   // Write address {y, x}
    output logic [15:0] o_vram_wdat,    // Write data
    output logic        o_vram_re,      // Port A read
    output logic [18:0] o_vram_raddr,   // Read address {y, x}
    output wire         o_vram_w4,      // With a write: also pixels x + 1 to x + 3, the same data
    output wire  [ 1:0] o_vram_pf,      // With a read, the line read next: 1 the one after
                                        // it, 2 a row down, 3 two rows down, 0 not known
    input  wire  [15:0] i_vram_rdat,    // Read data (see the header)
    input  wire         i_vram_wait,    // Hold the drawing engine; the request is not taken
    output wire  [18:0] o_scan_vaddr,   // Scan-out read address, on i_vclk
    input  wire  [15:0] i_scan_vdat,    // Scan-out read data, the i_vclk cycle after
    input  wire  [15:0] i_scan_vdat2,   // ... and the next halfword (x + 1)
    output wire         o_scan_lreq_stb,// Scan-out read-ahead (ps1_gpu_scanout LBUF), on i_vclk
    output wire  [ 8:0] o_scan_lreq_y,
    output wire  [ 9:0] o_scan_lreq_x,
    output wire  [10:0] o_scan_lreq_n,
    //----------------------------------//-----------------------------------------------
    // Interrupt                        // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_irq           // GPU interrupt request (IRQ1, active high)
);

    //-----------------------------------------------------------------------------------
    // Constants
    //-----------------------------------------------------------------------------------
    // GPU ticks per system clock: the video clock over the CPU clock, 53.693175 MHz
    // (NTSC) or 53.203425 MHz (PAL) over 33.8688 MHz, as 715909 or 709379 / 451584
    localparam logic [20:0] TICK_DEN      = 21'd451584;
    localparam logic [20:0] TICK_NUM_NTSC = 21'd715909;
    localparam logic [20:0] TICK_NUM_PAL  = 21'd709379;
    localparam logic [11:0] LINE_NTSC     = 12'd3413;   // GPU ticks per scanline
    localparam logic [11:0] LINE_PAL      = 12'd3406;
    localparam logic [ 8:0] FRAME_NTSC    = 9'd263;     // scanlines per frame (field)
    localparam logic [ 8:0] FRAME_PAL     = 9'd314;
    localparam logic [11:0] HBLANK_END    = 12'd488;    // hblank: ticks before this ...
    localparam logic [11:0] HBLANK_NTSC   = 12'd3288;   // ... and from this one on
    localparam logic [11:0] HBLANK_PAL    = 12'd3300;
    localparam logic [ 8:0] RESET_LINE    = 9'd16;      // GP1(07h)'s reset Y1

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    // Rendering attributes (GP0 E1h-E6h)
    logic [13:0] r_draw_mode;           // E1h
    logic [19:0] r_tex_window;          // E2h
    logic [19:0] r_area_tl;             // E3h
    logic [19:0] r_area_br;             // E4h
    logic [21:0] r_offset;              // E5h
    logic [ 1:0] r_mask;                // E6h
    // Display control (GP1)
    logic        r_irq;                 // GPUSTAT 24: GP0(1Fh), acknowledged by GP1(02h)
    logic        r_display_off;         // GPUSTAT 23
    logic [ 1:0] r_dma_dir;             // GPUSTAT 29-30
    logic [ 9:0] r_disp_x;              // GP1(05h)
    logic [ 9:0] r_disp_y;
    logic [11:0] r_h1;                  // GP1(06h)
    logic [11:0] r_h2;
    logic [ 9:0] r_v1;                  // GP1(07h)
    logic [ 9:0] r_v2;
    logic [ 7:0] r_mode;                // GP1(08h)
    logic        r_vram_2mb;            // GP1(09h)
    logic [31:0] r_gpuread;             // GPUREAD latch
    // Video timing
    logic [20:0] r_frac;                // GPU tick remainder, over TICK_DEN
    logic [11:0] r_tick;                // GPU tick in the scanline
    logic [ 8:0] r_line;                // scanline in the frame
    logic        r_field;               // interlace field (1 = odd, the shorter one)
    logic        r_vblank;
    logic        r_dfield;              // the field on display, or in vblank the next one
    logic        r_hblank;
    logic [ 3:0] r_dot_phase;           // GPU ticks into the current dot
    logic        r_dot;                 // one-cycle pulse per dot
    // GP0 command FIFO and executor
    localparam logic [4:0] S_IDLE = 5'd0, S_PARAM = 5'd1, S_SETUP = 5'd2, S_FILL = 5'd3,
                           S_WRITE_LO = 5'd4, S_WRITE_HI = 5'd5, S_READ_A = 5'd6,
                           S_READ_B = 5'd7, S_READ_C = 5'd8, S_READ_W = 5'd9,
                           S_COPY_R = 5'd10, S_COPY_W = 5'd11, S_LINE = 5'd12,
                           S_RECT_R = 5'd13, S_RECT_W = 5'd14, S_PREP = 5'd15,
                           S_EDGE0 = 5'd16, S_EDGE1 = 5'd17, S_EDGE2 = 5'd18,
                           S_ROW = 5'd19, S_STEP = 5'd20, S_GRAD = 5'd21,
                           S_CLUT = 5'd22, S_TEX_A = 5'd23, S_TEX_B = 5'd24, S_TEX_W = 5'd25,
                           S_LDIV = 5'd26, S_LPIX = 5'd27, S_LNEXT = 5'd28, S_LNEXTV = 5'd29;
    logic [31:0] r_fifo [0:15];
    logic [ 3:0] r_rptr;
    logic [ 3:0] r_wptr;
    logic [ 4:0] r_count;               // words in the FIFO (0-16)
    logic [ 4:0] r_state;
    logic [ 7:0] r_cmd;
    logic [ 3:0] r_pidx;                // parameter being collected
    logic [31:0] r_p [0:10];            // parameters (up to 11: a shaded textured quad)
    // Gouraud shading and texture coordinates: vertex 0's colour (the command word), the
    // sorted vertices' attributes {V, U, B, G, R}, the origin vertex, the gradients and
    // the attributes at the current pixel
    logic        r_shaded;
    logic        r_tex;                 // textured polygon
    logic [23:0] r_c0;
    logic [39:0] r_tc0, r_tc1, r_tc2;
    logic [ 1:0] r_tl;
    logic [31:0] r_grad [0:9];          // d/dx of R G B U V, then d/dy of R G B U V
    logic [ 3:0] r_gk;                  // gradient being divided
    logic [ 5:0] r_gi;                  // divider step
    logic [31:0] r_gnum;                // |N * 4096|, shifted out as the quotient forms
    logic [21:0] r_grem;
    logic [21:0] r_gdet;                // |det|
    logic        r_gneg;
    logic [31:0] r_acc [0:4];           // attributes at the current pixel, R G B U V
    // Textures: the primitive's first texel coordinate (at the clipped origin), its CLUT,
    // and the CLUT cache (reloaded only when the CLUT word changes, or when an 8-bit
    // texture finds a 4-bit load; GP0 01h and GP1 00h/01h empty it)
    logic        r_raw;                 // no modulation
    logic [ 7:0] r_u0;
    logic [ 7:0] r_v0;
    logic [15:0] r_clut;                // the CLUT word (x / 16 in bits 0-5, y in 6-14)
    logic [15:0] r_clut_cached;
    logic        r_clut_valid;
    logic        r_clut_8bit;           // the cache holds 256 entries
    logic [ 8:0] r_cl_idx;              // CLUT load step
    logic [15:0] r_clut_mem [0:255];
    logic [15:0] r_clut_rdat;
    logic [15:0] r_texw;                // the fetched texel word
    logic        r_thold;               // r_texw holds this pixel's texel: not fetched again
    // Flat triangles: sorted vertices (offset added), and three edge walkers that hold
    // the exact crossing at the current row as an integer and a remainder over dy
    logic        r_tri;                 // second triangle of a quad
    logic        r_poly;                // the span being drawn belongs to a triangle
    logic signed [12:0] r_tx0, r_tx1, r_tx2;
    logic signed [12:0] r_ty0, r_ty1, r_ty2;
    logic        r_right;               // the short edges are on the right
    logic signed [12:0] r_row;
    logic signed [12:0] r_lx, r_ux, r_bx;     // long, upper short, lower short: x
    logic [ 8:0] r_lr, r_ur, r_br;            // remainders
    logic signed [12:0] r_lq, r_uq, r_bq;     // floor(dx / dy)
    logic [ 8:0] r_lm, r_um, r_bm;            // dx mod dy
    logic [ 8:0] r_ld, r_ud, r_bd;            // dy
    logic [15:0] r_color;               // fill colour, 15-bit
    logic [ 9:0] r_x0;                  // destination rectangle (VRAM wraps)
    logic [ 8:0] r_y0;
    logic [ 9:0] r_sx0;                 // copy source
    logic [ 8:0] r_sy0;
    logic [10:0] r_w;                   // width 1-1024
    logic [10:0] r_cx;                  // position in the rectangle
    logic [ 9:0] r_cy;
    logic [19:0] r_left;                // pixels still to write, or to fetch
    logic [15:0] r_hi;                  // CPU-to-VRAM: the word's second pixel
    logic [15:0] r_rd_lo;               // VRAM-to-CPU: the word's first pixel
    // Lines: the segment's two vertex words and colours (a polyline moves on a vertex
    // at a time), the swapped start, its deltas and steps, the position (11.32, mod
    // 2^43) and colour (top byte, as r_acc) at the next pixel, and the line divider
    logic        r_polyline;            // runs to a 5xxx5xxx word where a vertex starts
    logic        r_is_line;             // the pixel being drawn belongs to a line
    logic [31:0] r_la, r_lb;
    logic [23:0] r_lca, r_lcb;
    logic signed [12:0] r_ldxv, r_ldyv;       // p1 - p0 after the swap
    logic [23:0] r_lc0, r_lc1;                // colours of p0 and p1
    logic [ 9:0] r_lk;                        // max(|dx|, |dy|)
    logic [10:0] r_lleft;                     // pixels still to step (k + 1)
    logic [42:0] r_lcx, r_lcy, r_ldx, r_ldy;
    logic [31:0] r_lc  [0:2];
    logic [31:0] r_ldc [0:2];
    logic [ 2:0] r_ldi;                       // division: x, y, then R G B if shaded
    logic [ 5:0] r_lgi;                       // divider step
    logic [43:0] r_lnum;
    logic [ 9:0] r_lrem;
    logic        r_lneg;
    logic        r_semi;                // semi-transparent rectangle

    //-----------------------------------------------------------------------------------
    // Bus decode
    //-----------------------------------------------------------------------------------
    wire         w_access  = i_sel && (i_we || i_re);
    // A GPUREAD read waits (no acknowledgement) while the next VRAM word is fetched
    wire         w_fetching = (r_state == S_READ_A) || (r_state == S_READ_B) || (r_state == S_READ_C);
    wire         w_hold    = i_re && !i_gp1 && w_fetching;
    wire         w_commit  = w_access && !o_ack && !w_hold;
    wire         w_gp0     = (w_commit && i_we && !i_gp1) || i_dma_wr;
    wire         w_gp1     = w_commit && i_we && i_gp1;
    wire         w_gpuread = (w_commit && i_re && !i_gp1) || i_dma_rd;
    wire  [ 7:0] w_cmd     = i_wdat[31:24];

    // GP0 FIFO: a word that arrives with 16 waiting is dropped
    wire         w_push    = w_gp0 && (r_count != 5'd16);
    wire  [31:0] w_head    = r_fifo[r_rptr];
    wire         w_have    = (r_count != 5'd0);
    // The command: every opcode of 80h-9Fh copies, A0h-BFh writes, C0h-DFh reads VRAM
    wire  [ 7:0] w_op      = (w_head[31:29] inside {3'd4, 3'd5, 3'd6}) ? {w_head[31:29], 5'd0}
                                                                       : w_head[31:24];
    wire         w_reading = w_fetching || (r_state == S_READ_W);
    wire         w_busy    = w_reading || (r_state == S_FILL) || (r_state == S_COPY_R)
                             || (r_state == S_COPY_W) || (r_state == S_RECT_R)
                             || (r_state >= S_PREP && r_state <= S_LPIX) || (r_state == S_LINE)
                             || (r_state == S_RECT_W);
    logic        w_pop;
    // The drawing engine holds while external VRAM has not taken a request or has not
    // returned a read
    wire         w_vstall = EXT_VRAM && i_vram_wait;

    // Semi-transparency on 5-bit channels (E1h bits 5-6): B/2 + F/2, B + F, B - F,
    // B + F/4, each clamped to 0-31
    function automatic logic [14:0] blend(input logic [14:0] b, input logic [14:0] f,
                                          input logic [1:0] mode);
        for (int c = 0; c < 3; c++) begin
            logic [6:0] bc, fc, r;
            bc = 7'(b[5*c +: 5]);
            fc = 7'(f[5*c +: 5]);
            case (mode)
                2'd0:    r = (bc + fc) >> 1;
                2'd1:    r = bc + fc;
                2'd2:    r = (bc > fc) ? bc - fc : 7'd0;
                default: r = bc + (fc >> 2);
            endcase
            blend[5*c +: 5] = (r > 7'd31) ? 5'd31 : r[4:0];
        end
    endfunction

    function automatic logic signed [12:0] sext11(input logic [10:0] v);
        return 13'(signed'(v));
    endfunction

    //-----------------------------------------------------------------------------------
    // Flat triangles. Coverage is DuckStation's: rows y0 <= y < y2 of the y-sorted
    // vertices, and on each row ceil(left crossing) <= x < ceil(right crossing), which its
    // 32.32 edge stepping gives exactly (crossings are k/dy with dy <= 511, never within
    // its 2^-20 rounding of an integer). Triangles 1024 or more pixels wide or 512 or more
    // high, or of zero area, are not drawn.
    //-----------------------------------------------------------------------------------
    // One edge row: x + floor(dx/dy), plus one when the remainder passes dy
    function automatic logic [21:0] edge_step(input logic signed [12:0] x, input logic [8:0] rem,
                                              input logic signed [12:0] q, input logic [8:0] m,
                                              input logic [8:0] d);
        logic [9:0] sum;
        logic       carry;
        sum   = 10'(rem) + 10'(m);
        carry = sum >= 10'(d);
        return {x + q + 13'(carry), carry ? 9'(sum - 10'(d)) : sum[8:0]};
    endfunction

    // Current triangle's vertices with the E5h offset, and their colours. A quad is
    // (v0, v1, v2) then (v2, v1, v3), as DuckStation splits it (the order picks the
    // shading origin).
    logic signed [12:0] w_vx [0:2];
    logic signed [12:0] w_vy [0:2];
    logic [39:0] w_vc [0:2];
    logic signed [12:0] w_sx0, w_sx1, w_sx2, w_sy0, w_sy1, w_sy2;
    logic [39:0] w_sc0, w_sc1, w_sc2;
    // Words per corner (a colour after the first if shaded, a vertex, a UV word if
    // textured) and the index of the command's last parameter
    wire  [ 3:0] w_stride    = 4'd1 + 4'(r_cmd[4]) + 4'(r_cmd[2]);
    wire  [ 3:0] w_poly_last = 4'((r_cmd[3] ? 4'd4 : 4'd3) * w_stride) - 4'(r_cmd[4]) - 4'd1;
    logic [ 1:0] w_tl;
    logic        w_tri_draw;
    logic        w_tri_right;
    always_comb begin
        logic [31:0] v [0:2];
        logic signed [12:0] tx, ty, minx, maxx, miny, maxy;
        logic [39:0] tc;
        logic [ 2:0] tl;
        logic [ 1:0] k [0:2];
        logic [ 3:0] pi;
        logic [23:0] col;
        logic [15:0] uv;
        logic signed [25:0] cross_a, cross_b;
        tx = '0;  ty = '0;  tc = '0;
        // corner k's vertex is parameter stride * k, its colour the one before, its UV
        // word the one after
        k[0] = r_tri ? 2'd2 : 2'd0;
        k[1] = 2'd1;
        k[2] = r_tri ? 2'd3 : 2'd2;
        for (int i = 0; i < 3; i++) begin
            pi    = 4'(w_stride * 4'(k[i]));
            v[i]  = r_p[pi];
            col   = (r_shaded && k[i] != 2'd0) ? r_p[pi - 4'd1][23:0] : r_c0;
            uv    = r_tex ? r_p[pi + 4'd1][15:0] : 16'd0;
            w_vc[i] = {uv, col};
        end
        for (int i = 0; i < 3; i++) begin
            w_vx[i] = sext11(v[i][10:0])  + sext11(r_offset[10:0]);
            w_vy[i] = sext11(v[i][26:16]) + sext11(r_offset[21:11]);
        end
        // Shading origin: one-hot by x before the sort (DuckStation's choice)
        if (w_vx[1] <= w_vx[0])     tl = (w_vx[2] <= w_vx[1]) ? 3'b100 : 3'b010;
        else if (w_vx[2] < w_vx[0]) tl = 3'b100;
        else                        tl = 3'b001;
        // Sort by y: swap(1,2) if y2 < y1, swap(0,1) if y1 < y0, swap(1,2) if y2 < y1,
        // carrying the colours and the origin bit along
        w_sx0 = w_vx[0];  w_sy0 = w_vy[0];  w_sc0 = w_vc[0];
        w_sx1 = w_vx[1];  w_sy1 = w_vy[1];  w_sc1 = w_vc[1];
        w_sx2 = w_vx[2];  w_sy2 = w_vy[2];  w_sc2 = w_vc[2];
        if (w_sy2 < w_sy1) begin
            tx = w_sx1; ty = w_sy1; tc = w_sc1;
            w_sx1 = w_sx2; w_sy1 = w_sy2; w_sc1 = w_sc2; w_sx2 = tx; w_sy2 = ty; w_sc2 = tc;
            tl = {tl[1], tl[2], tl[0]};
        end
        if (w_sy1 < w_sy0) begin
            tx = w_sx0; ty = w_sy0; tc = w_sc0;
            w_sx0 = w_sx1; w_sy0 = w_sy1; w_sc0 = w_sc1; w_sx1 = tx; w_sy1 = ty; w_sc1 = tc;
            tl = {tl[2], tl[0], tl[1]};
        end
        if (w_sy2 < w_sy1) begin
            tx = w_sx1; ty = w_sy1; tc = w_sc1;
            w_sx1 = w_sx2; w_sy1 = w_sy2; w_sc1 = w_sc2; w_sx2 = tx; w_sy2 = ty; w_sc2 = tc;
            tl = {tl[1], tl[2], tl[0]};
        end
        w_tl = tl[0] ? 2'd0 : tl[1] ? 2'd1 : 2'd2;
        minx = w_vx[0]; maxx = w_vx[0];
        for (int i = 1; i < 3; i++) begin
            if (w_vx[i] < minx) minx = w_vx[i];
            if (w_vx[i] > maxx) maxx = w_vx[i];
        end
        miny = w_sy0;  maxy = w_sy2;
        // (x1 - x0)(y2 - y0) against (x2 - x0)(y1 - y0): the sign says which side v1 is on
        cross_a = 26'(w_sx1 - w_sx0) * 26'(w_sy2 - w_sy0);
        cross_b = 26'(w_sx2 - w_sx0) * 26'(w_sy1 - w_sy0);
        w_tri_draw  = (maxx - minx < 13'sd1024) && (maxy - miny < 13'sd512)
                      && (w_sy0 != w_sy2) && (cross_a != cross_b);
        // the short edges are right of the long one when v1 is
        w_tri_right = (w_sy1 == w_sy0) ? (w_sx1 > w_sx0) : (cross_a > cross_b);
    end

    // Gouraud and texture gradients: det = (x1-x0)(y2-y1) - (x2-x1)(y1-y0); per channel
    // NX = (C1-C0)(y2-y1) - (C2-C1)(y1-y0), NY = (x1-x0)(C2-C1) - (x2-x1)(C1-C0); the
    // step is (N * 4096 / det, truncated) << 12, mod 2^32. Shaded polygons divide for
    // R, G and B, textured ones for U and V: r_gk runs 0-2, 5-7 (shaded), 3-4, 8-9
    // (textured) or 0-9 (both).
    logic signed [31:0] w_det;
    logic signed [31:0] w_gn;           // N * 4096 for the gradient r_gk
    wire  [ 3:0] w_gk_first = r_shaded ? 4'd0 : 4'd3;
    wire  [ 3:0] w_gk_last  = r_tex ? 4'd9 : 4'd7;
    wire  [ 3:0] w_gk_next  = (r_gk == 4'd2 && !r_tex) ? 4'd5 : (r_gk == 4'd4 && !r_shaded) ? 4'd8
                                                                  : r_gk + 4'd1;
    always_comb begin
        logic signed [9:0] c0, c1, c2;
        logic signed [31:0] n;
        logic [2:0] ch;
        ch = 3'((r_gk >= 4'd5) ? r_gk - 4'd5 : r_gk);
        c0 = 10'(r_tc0[8*ch +: 8]);
        c1 = 10'(r_tc1[8*ch +: 8]);
        c2 = 10'(r_tc2[8*ch +: 8]);
        w_det = 32'(r_tx1 - r_tx0) * 32'(r_ty2 - r_ty1) - 32'(r_tx2 - r_tx1) * 32'(r_ty1 - r_ty0);
        if (r_gk < 4'd5) n = 32'(c1 - c0) * 32'(r_ty2 - r_ty1) - 32'(c2 - c1) * 32'(r_ty1 - r_ty0);
        else             n = 32'(r_tx1 - r_tx0) * 32'(c2 - c1) - 32'(r_tx2 - r_tx1) * 32'(c1 - c0);
        w_gn = n <<< 12;
    end

    // The edge divider: floor(dx / dy) and dx mod dy for the edge being set up, over the
    // edge state's two cycles (restoring division of |dx| by dy, 12 by 9 bits): the
    // first (r_ehalf = 0) quotient bits 11-6 into r_dv_*, the second bits 5-0 and the
    // floor of a negative dx. dy = 0 gives 0, 0.
    function automatic logic [14:0] div_half(input logic [8:0] rem_in, input logic [5:0] bits,
                                             input logic [8:0] d);
        logic [9:0] rem;                        // {quotient 6, remainder 9}
        logic [5:0] q;
        rem = {1'b0, rem_in};
        for (int i = 5; i >= 0; i--) begin
            rem = {rem[8:0], bits[i]};
            q[i] = (rem >= {1'b0, d});
            if (q[i]) rem = rem - {1'b0, d};
        end
        return {q, rem[8:0]};
    endfunction

    logic signed [12:0] w_div_dx;
    logic [ 8:0] w_div_dy;
    always_comb begin
        case (r_state)
            S_EDGE0: begin w_div_dx = r_tx2 - r_tx0; w_div_dy = 9'(r_ty2 - r_ty0); end
            S_EDGE1: begin w_div_dx = r_tx1 - r_tx0; w_div_dy = 9'(r_ty1 - r_ty0); end
            default: begin w_div_dx = r_tx2 - r_tx1; w_div_dy = 9'(r_ty2 - r_ty1); end
        endcase
    end

    logic        r_ehalf;                   // second cycle of an edge state
    logic        r_dv_neg;                  // dx < 0
    logic [ 5:0] r_dv_qhi, r_dv_lo;         // quotient bits 11-6; |dx| bits 5-0
    logic [ 8:0] r_dv_rem;                  // remainder after bits 11-6
    logic [ 8:0] r_dv_d;                    // dy
    wire  [11:0] w_div_mag = w_div_dx[12] ? 12'(-w_div_dx) : 12'(w_div_dx);
    wire  [14:0] w_div_hi  = div_half(9'd0, w_div_mag[11:6], w_div_dy);
    wire  [14:0] w_div_lo  = div_half(r_dv_rem, r_dv_lo, r_dv_d);

    // Set in an edge state's second cycle; clear outside them, so an edge state
    // stopped by GP1(00h/01h) leaves it clear
    always_ff @(posedge i_clk)
        if (!i_rst_n) r_ehalf <= 1'b0;
        else if (!w_vstall) r_ehalf <= !r_ehalf && (r_state == S_EDGE0 || r_state == S_EDGE1 ||
                                              r_state == S_EDGE2);

    always_ff @(posedge i_clk)
        if (!r_ehalf) begin
            r_dv_neg <= w_div_dx[12];
            r_dv_qhi <= w_div_hi[14:9];
            r_dv_rem <= w_div_hi[8:0];
            r_dv_lo  <= w_div_mag[5:0];
            r_dv_d   <= w_div_dy;
        end

    logic signed [12:0] w_div_q;
    logic [ 8:0] w_div_r;
    logic [ 8:0] w_div_d;
    always_comb begin
        logic [11:0] quo;
        logic [ 8:0] rem;
        w_div_d = r_dv_d;
        if (r_dv_d == 9'd0) begin
            quo = 12'd0;  rem = 9'd0;
        end else begin
            quo = {r_dv_qhi, w_div_lo[14:9]};
            rem = w_div_lo[8:0];
        end
        if (!r_dv_neg || rem == 9'd0) begin
            w_div_q = r_dv_neg ? -13'(quo) : 13'(quo);
            w_div_r = rem;
        end else begin
            w_div_q = -13'(quo) - 13'sd1;
            w_div_r = w_div_d - rem;
        end
    end

    // This row's span
    logic signed [12:0] w_span_x0;
    logic [10:0] w_span_w;
    logic        w_span_draw;
    always_comb begin
        logic signed [12:0] lc, sc, left, right, x0, x1;
        logic        upper;
        upper = (r_row < r_ty1);
        lc = r_lx + 13'(r_lr != 9'd0);                                  // ceil of each edge
        sc = upper ? (r_ux + 13'(r_ur != 9'd0)) : (r_bx + 13'(r_br != 9'd0));
        left  = r_right ? lc : sc;
        right = r_right ? sc : lc;
        x0 = (left > $signed({3'b000, r_area_tl[9:0]})) ? left : $signed({3'b000, r_area_tl[9:0]});
        x1 = (right - 13'sd1 < $signed({3'b000, r_area_br[9:0]})) ? right - 13'sd1
                                                                  : $signed({3'b000, r_area_br[9:0]});
        w_span_x0   = x0;
        w_span_w    = 11'(x1 - x0 + 13'sd1);
        w_span_draw = (x0 <= x1) && (r_row >= $signed({3'b000, r_area_tl[19:10]}))
                      && (r_row <= $signed({3'b000, r_area_br[19:10]}));
    end

    // Attributes at the span's first pixel: C_tl * 2^24 + 2^23 + dC/dx (x - x_tl)
    // + dC/dy (y - y_tl), mod 2^32 (the channel, or coordinate, is the top byte)
    logic [31:0] w_span_acc [0:4];
    always_comb begin
        logic signed [12:0] xt, yt;
        logic [39:0] ct;
        case (r_tl)
            2'd0:    begin xt = r_tx0; yt = r_ty0; ct = r_tc0; end
            2'd1:    begin xt = r_tx1; yt = r_ty1; ct = r_tc1; end
            default: begin xt = r_tx2; yt = r_ty2; ct = r_tc2; end
        endcase
        for (int c = 0; c < 5; c++) begin
            w_span_acc[c] = {ct[8*c +: 8], 24'h800000}
                            + r_grad[c]     * 32'(w_span_x0 - xt)
                            + r_grad[c + 5] * 32'(r_row - yt);
        end
    end

    // The shaded pixel's colour: each top byte plus the dither offset for (x & 3, y & 3)
    // when E1h bit 9 is set, shifted down to 5 bits and clamped to 0-31
    logic signed [3:0] w_dither;        // the offset at (x & 3, y & 3)
    always_comb begin
        case ({w_py[1:0], w_px[1:0]})
            4'h0: w_dither = -4'sd4;  4'h1: w_dither =  4'sd0;  4'h2: w_dither = -4'sd3;  4'h3: w_dither =  4'sd1;
            4'h4: w_dither =  4'sd2;  4'h5: w_dither = -4'sd2;  4'h6: w_dither =  4'sd3;  4'h7: w_dither = -4'sd1;
            4'h8: w_dither = -4'sd3;  4'h9: w_dither =  4'sd1;  4'hA: w_dither = -4'sd4;  4'hB: w_dither =  4'sd0;
            4'hC: w_dither =  4'sd3;  4'hD: w_dither = -4'sd1;  4'hE: w_dither =  4'sd2;  default: w_dither = -4'sd2;
        endcase
    end
    logic [15:0] w_shade;
    always_comb begin
        logic signed [3:0] d;
        logic signed [9:0] v;
        d = r_draw_mode[9] ? w_dither : 4'sd0;
        w_shade = 16'd0;
        for (int c = 0; c < 3; c++) begin
            v = 10'(r_acc[c][31:24]) + 10'(d);
            w_shade[5*c +: 5] = (v < 10'sd0) ? 5'd0 : (v > 10'sd255) ? 5'd31 : v[7:3];
        end
    end
    // Lines are dithered whenever E1h bit 9 is set (DuckStation), flat or shaded; a
    // flat line's r_acc holds its colour with no steps
    wire  [15:0] w_draw_color = (r_is_line || (r_poly && r_shaded)) ? w_shade : r_color;

    //-----------------------------------------------------------------------------------
    // Lines (DuckStation's DrawLine): vertex + offset, not truncated; not drawn if
    // |dx| >= 1024 or |dy| >= 512; k = max(|dx|, |dy|); p0 and p1 swap when x0 >= x1
    // and k > 0; x and y step by ((d << 32) +/- (k - 1), away from zero) / k from
    // x0 + 1/2 - 1024/2^32 and y0 + 1/2 (- 1024/2^32 if dy < 0); colours by (d << 12) / k
    // truncated, from c0 + 1/2; k + 1 pixels, each at the integer parts (11 bits) and
    // drawn when inside the drawing area.
    //-----------------------------------------------------------------------------------
    logic signed [12:0] w_lax, w_lay, w_lbx, w_lby;
    logic [10:0] w_ladx, w_lady;
    logic        w_lswap, w_lcull;
    logic [ 9:0] w_lk;
    always_comb begin
        logic signed [12:0] dx, dy;
        w_lax = sext11(r_la[10:0])  + sext11(r_offset[10:0]);
        w_lay = sext11(r_la[26:16]) + sext11(r_offset[21:11]);
        w_lbx = sext11(r_lb[10:0])  + sext11(r_offset[10:0]);
        w_lby = sext11(r_lb[26:16]) + sext11(r_offset[21:11]);
        dx = w_lbx - w_lax;
        dy = w_lby - w_lay;
        w_ladx  = dx[12] ? 11'(-dx) : 11'(dx);
        w_lady  = dy[12] ? 11'(-dy) : 11'(dy);
        w_lcull = (w_ladx >= 11'd1024) || (w_lady >= 11'd512);
        w_lk    = 10'((w_ladx > w_lady) ? w_ladx : w_lady);
        w_lswap = (w_lax >= w_lbx) && (w_lk != 10'd0);
    end
    // The division r_ldi's numerator: |d| << 32 plus k - 1 (x, y), or |d| << 12 (colour)
    logic [43:0] w_lmag;
    logic        w_lnegd;
    always_comb begin
        logic signed [12:0] d;
        logic [1:0] ch;
        ch = 2'(r_ldi - 3'd2);
        case (r_ldi)
            3'd0:    d = r_ldxv;
            3'd1:    d = r_ldyv;
            default: d = 13'(10'(r_lc1[8*ch +: 8])) - 13'(10'(r_lc0[8*ch +: 8]));
        endcase
        w_lnegd = d[12];
        if (r_ldi < 3'd2) w_lmag = {1'b0, 11'(d[12] ? -d : d), 32'd0}
                                  + ((d != 13'sd0) ? 44'(r_lk) - 44'd1 : 44'd0);
        else              w_lmag = 44'(11'(d[12] ? -d : d)) << 12;
    end
    wire         w_lend  = (r_lgi == 6'd45) && (r_ldi == (r_shaded ? 3'd4 : 3'd1));
    wire  [10:0] w_lpx = r_lcx[42:32];
    wire  [10:0] w_lpy = r_lcy[42:32];
    wire         w_lin = (w_lpx >= {1'b0, r_area_tl[9:0]})  && (w_lpx <= {1'b0, r_area_br[9:0]})
                      && (w_lpy >= {1'b0, r_area_tl[19:10]}) && (w_lpy <= {1'b0, r_area_br[19:10]});
    wire         w_lterm = (w_head & 32'hF000_F000) == 32'h5000_5000;

    //-----------------------------------------------------------------------------------
    // Textures (DuckStation's rules): the page from E1h (x base bits 0-3 * 64, y base
    // bit 4 * 256, colour mode bits 7-8: 4-bit CLUT, 8-bit CLUT, 15-bit direct), the
    // E2h window u' = (u & ~(mask * 8)) | ((offset & mask) * 8), the CLUT at x = bits
    // 0-5 * 16, y = bits 6-14 of its word
    //-----------------------------------------------------------------------------------
    wire  [ 1:0] w_tmode  = r_draw_mode[8:7];
    wire  [ 8:0] w_clut_size = (w_tmode == 2'd1) ? 9'd256 : 9'd16;
    // The primitive's CLUT word: a rectangle's goes into r_clut in the cycle (S_SETUP) that
    // decides on the load
    wire  [15:0] w_clut_new  = (r_cmd[7:5] == 3'b011) ? r_p[1][31:16] : r_clut;
    wire         w_clut_load = (w_tmode < 2'd2) && (!r_clut_valid || w_clut_new != r_clut_cached
                                                    || (w_tmode == 2'd1 && !r_clut_8bit));
    wire  [ 9:0] w_clut_x = {r_clut[5:0], 4'd0};
    wire  [ 8:0] w_clut_y = r_clut[14:6];
    logic [ 7:0] w_tu, w_tv;            // windowed texel coordinate
    logic [18:0] w_texel_addr;
    logic [ 7:0] w_tindex;              // CLUT index from the fetched word
    wire  [15:0] w_tword = r_thold ? r_texw : w_vram_rdat;
    always_comb begin
        logic [7:0] u, v;
        logic [9:0] xbase;
        if (r_poly) begin                   // polygons: interpolated, never flipped
            u = r_acc[3][31:24];
            v = r_acc[4][31:24];
        end else begin
            u = r_draw_mode[12] ? r_u0 - r_cx[7:0] : r_u0 + r_cx[7:0];
            v = r_draw_mode[13] ? r_v0 - r_cy[7:0] : r_v0 + r_cy[7:0];
        end
        w_tu = (u & ~{r_tex_window[4:0],   3'd0}) | ({r_tex_window[14:10] & r_tex_window[4:0],  3'd0});
        w_tv = (v & ~{r_tex_window[9:5],   3'd0}) | ({r_tex_window[19:15] & r_tex_window[9:5],  3'd0});
        xbase = {r_draw_mode[3:0], 6'd0};
        case (w_tmode)
            2'd0:    w_texel_addr = {r_draw_mode[4], w_tv, xbase + 10'(w_tu[7:2])};
            2'd1:    w_texel_addr = {r_draw_mode[4], w_tv, xbase + 10'(w_tu[7:1])};
            default: w_texel_addr = {r_draw_mode[4], w_tv, xbase + 10'(w_tu)};
        endcase
        // the fetched word is on the read port during S_TEX_B (or held in r_texw)
        w_tindex = (w_tmode == 2'd0) ? 8'(w_tword >> {w_tu[1:0], 2'b00}) & 8'h0F
                                     : 8'(w_tword >> {w_tu[0], 3'b000});
    end

    // The texel, and its colour unless raw: ((texel * colour) >> 4, plus the dither
    // offset, shifted down 3 and clamped per channel; bit 15 is the texel's. The colour is
    // the command's, or the interpolated one on a shaded polygon. Polygons are dithered
    // when E1h bit 9 is set, rectangles never. A texel of 0 is not drawn; semi-
    // transparency applies only when the texel's bit 15 is set.
    wire  [15:0] w_texel = (w_tmode >= 2'd2) ? r_texw : r_clut_rdat;
    logic [15:0] w_tex_color;
    always_comb begin
        logic        [ 7:0] col;
        logic signed [ 3:0] d;
        logic signed [10:0] q;
        w_tex_color = w_texel;
        col = 8'd0;
        q   = 11'sd0;
        d   = (r_poly && r_draw_mode[9]) ? w_dither : 4'sd0;
        if (!r_raw) begin
            for (int c = 0; c < 3; c++) begin
                col = (r_poly && r_shaded) ? r_acc[c][31:24] : r_c0[8*c +: 8];
                q   = 11'((13'(w_texel[5*c +: 5]) * 13'(col)) >> 4) + 11'(d);
                w_tex_color[5*c +: 5] = (q < 11'sd0) ? 5'd0 : (q > 11'sd255) ? 5'd31 : q[7:3];
            end
        end
    end

    // CLUT cache: written while loading, read with the fetched word's index in S_TEX_B
    always_ff @(posedge i_clk) begin
        if (!w_vstall && r_state == S_CLUT && r_cl_idx != 9'd0) r_clut_mem[8'(r_cl_idx - 9'd1)] <= w_vram_rdat;
        if (!w_vstall && r_state == S_TEX_B) r_clut_rdat <= r_clut_mem[w_tindex];
    end

    // VRAM ports
    logic        w_vram_we;
    logic [18:0] w_vram_waddr;
    logic [15:0] w_vram_wdat;
    logic        w_vram_re;
    logic [18:0] w_vram_raddr;
    logic [15:0] w_vram_rdat;
    wire  [ 9:0] w_px  = r_x0 + r_cx[9:0];                 // destination pixel
    wire  [ 8:0] w_py  = r_y0 + r_cy[8:0];
    wire  [ 9:0] w_spx = r_sx0 + r_cx[9:0];                // copy source pixel
    wire  [ 8:0] w_spy = r_sy0 + r_cy[8:0];
    wire  [15:0] w_mask_bit = {r_mask[0], 15'd0};          // E6h bit 0: set the mask bit
    // Only blending and E6h bit 1 look at the pixel already there
    wire         w_need_dst = r_semi || r_mask[1];
    // External VRAM takes four pixels of one colour (x to x + 3, x a multiple of 4) in a
    // write: opaque flat rectangles and polygons, and fills
    logic        w_w4;
    always_comb w_w4 = EXT_VRAM && (w_px[1:0] == 2'd0) && (r_w - r_cx >= 11'd4) && !w_row_skip
                       && ((r_state == S_FILL) || (r_state == S_RECT_W && !w_need_dst && !r_is_line
                                                   && !(r_poly && r_shaded)));
    wire  [ 2:0] w_step = w_w4 ? 3'd4 : 3'd1;
    wire         w_last = (r_left == 20'(w_step));
    wire         w_row_end = (r_cx + 11'(w_step) == r_w);

    // In S_TEX_W: the next pixel's texel is in the word just used (4 or 2 texels a word),
    // and this pixel is not written over that word. The E2h window leaves u bits 0-2 alone.
    wire  [31:0] w_u_next = r_acc[3] + r_grad[3];
    wire  [31:0] w_v_next = r_acc[4] + r_grad[4];
    logic        w_tex_same;
    always_comb begin
        logic rect, poly;
        rect = !w_row_end && ((w_tmode == 2'd0) ? (w_tu[1:0] != (r_draw_mode[12] ? 2'd0 : 2'd3))
                                                : (w_tu[0]   == r_draw_mode[12]));
        poly = (w_v_next[31:24] == r_acc[4][31:24]) && (w_u_next[31:26] == r_acc[3][31:26])
               && (w_tmode == 2'd0 || w_u_next[25] == r_acc[3][25]);
        w_tex_same = !w_tmode[1] && (r_poly ? poly : rect)
                     && !(w_vram_we && w_vram_waddr == w_texel_addr);
    end

    // 480-line interlace with E1h bit 10 clear: fills, rectangles, polygons and lines leave
    // out the rows of the field on display. Rectangles and fills pass such a row in a cycle.
    logic        r_fs_on, r_fs_lsb;
    always_ff @(posedge i_clk) if (!w_vstall) begin         // not under a request that waits
        r_fs_on  <= r_mode[5] && r_mode[2] && !r_draw_mode[10];
        r_fs_lsb <= r_dfield ^ r_disp_y[0];
    end
    wire         w_row_skip  = r_fs_on && !r_poly && !r_is_line && (r_cx == 11'd0) && (w_py[0] == r_fs_lsb)
                               && (r_state == S_FILL || r_state == S_RECT_R || r_state == S_TEX_A);
    wire         w_skip_last = (r_left == 20'(r_w));

    wire         w_pal       = r_mode[3];
    wire         w_interlace = r_mode[5];
    wire         w_480i      = r_mode[5] && r_mode[2];

    // GPUSTAT
    logic        w_odd_line;
    logic        w_dreq;
    logic [31:0] w_gpustat;
    always_comb begin
        if (r_vblank)    w_odd_line = 1'b0;
        else if (w_480i) w_odd_line = r_field;
        else             w_odd_line = r_disp_y[0] ^ r_line[0] ^ r_v1[0];
        case (r_dma_dir)
            2'd0:    w_dreq = 1'b0;
            2'd1:    w_dreq = (r_count != 5'd16);             // FIFO not full
            2'd2:    w_dreq = !w_busy && (r_count != 5'd16);  // bit 28
            default: w_dreq = w_reading;                      // bit 27
        endcase
        // 28: ready for DMA (not filling, copying or reading, FIFO not full); 27: a
        // VRAM-to-CPU transfer is under way; 26: idle (FIFO empty, nothing running)
        w_gpustat = {w_odd_line, r_dma_dir, !w_busy && (r_count != 5'd16), w_reading,
                     (r_count == 5'd0) && (r_state == S_IDLE), w_dreq, r_irq, r_display_off,
                     r_mode[5], r_mode[4], r_mode[3], r_mode[2], r_mode[1:0], r_mode[6],
                     r_draw_mode[11], r_mode[7], w_interlace ? r_field : 1'b1, r_mask,
                     r_draw_mode[10:0]};
    end

    //-----------------------------------------------------------------------------------
    // Video timing: one or two GPU ticks per system clock
    //-----------------------------------------------------------------------------------
    logic [20:0] w_frac_next;
    logic [ 1:0] w_ticks;
    logic [11:0] w_tick_next;
    logic [ 8:0] w_line_next;
    logic        w_field_next;
    logic        w_vblank_next;
    logic [ 3:0] w_dot_phase_next;
    logic        w_dot_next;
    always_comb begin
        logic [20:0] sum;
        logic [12:0] tick_sum;
        logic [ 8:0] frame;
        logic [ 3:0] divider;
        logic [ 4:0] dot_sum;
        sum = r_frac + (w_pal ? TICK_NUM_PAL : TICK_NUM_NTSC);
        if (sum >= 21'(2 * TICK_DEN)) begin
            w_ticks = 2'd2;  w_frac_next = sum - 21'(2 * TICK_DEN);
        end else begin
            w_ticks = 2'd1;  w_frac_next = sum - TICK_DEN;
        end
        tick_sum      = 13'(r_tick) + 13'(w_ticks);
        frame         = (w_pal ? FRAME_PAL : FRAME_NTSC) - 9'(w_interlace && r_field);
        w_line_next   = r_line;
        w_field_next  = r_field;
        w_vblank_next = r_vblank;
        if (tick_sum >= 13'(w_pal ? LINE_PAL : LINE_NTSC)) begin
            w_tick_next = 12'(tick_sum - 13'(w_pal ? LINE_PAL : LINE_NTSC));
            if (r_line + 9'd1 >= frame) begin
                w_line_next  = 9'd0;
                w_field_next = w_interlace ? !r_field : r_field;
            end else begin
                w_line_next  = r_line + 9'd1;
            end
            // vblank ends at Y1 and starts at Y2 (Y2 wins a tie)
            if (10'(w_line_next) == r_v1) w_vblank_next = 1'b0;
            if (10'(w_line_next) == r_v2) w_vblank_next = 1'b1;
        end else begin
            w_tick_next = tick_sum[11:0];
        end
        // Dot clock: the video clock / 10, 8, 5, 4 (256-640 wide) or 7 (368 wide)
        if (r_mode[6]) divider = 4'd7;
        else begin
            case (r_mode[1:0])
                2'd0: divider = 4'd10;
                2'd1: divider = 4'd8;
                2'd2: divider = 4'd5;
                default: divider = 4'd4;
            endcase
        end
        dot_sum = 5'(r_dot_phase) + 5'(w_ticks);
        w_dot_next       = dot_sum >= 5'(divider);
        w_dot_phase_next = w_dot_next ? 4'(dot_sum - 5'(divider)) : dot_sum[3:0];
    end

    //-----------------------------------------------------------------------------------
    // Executor: VRAM ports and FIFO pops
    //-----------------------------------------------------------------------------------
    always_comb begin
        w_pop        = 1'b0;
        w_vram_we    = 1'b0;
        w_vram_waddr = {w_py, w_px};
        w_vram_wdat  = 16'd0;
        w_vram_re    = 1'b0;
        w_vram_raddr = {w_py, w_px};
        case (r_state)
            S_IDLE, S_PARAM: w_pop = w_have;
            S_FILL: begin
                w_vram_we   = !w_row_skip;
                w_vram_wdat = r_color;
            end
            S_WRITE_LO: begin
                w_pop       = w_have;
                w_vram_we   = w_have;
                w_vram_wdat = w_head[15:0] | w_mask_bit;
            end
            S_WRITE_HI: begin
                w_vram_we   = 1'b1;
                w_vram_wdat = r_hi | w_mask_bit;
            end
            S_READ_A, S_READ_B: w_vram_re = 1'b1;
            S_COPY_R: begin
                w_vram_re    = 1'b1;
                w_vram_raddr = {w_spy, w_spx};
            end
            S_COPY_W: begin
                w_vram_we   = 1'b1;
                w_vram_wdat = w_vram_rdat | w_mask_bit;
            end
            S_LNEXT, S_LNEXTV: w_pop = w_have;
            S_RECT_R: w_vram_re = !w_row_skip && w_need_dst;
            S_CLUT: begin
                w_vram_re    = (r_cl_idx < w_clut_size);
                w_vram_raddr = {w_clut_y, w_clut_x + 10'(r_cl_idx)};
            end
            S_TEX_A: begin
                w_vram_re    = !w_row_skip;
                w_vram_raddr = w_texel_addr;
            end
            S_TEX_B: w_vram_re = w_need_dst;        // the destination pixel
            S_TEX_W: begin
                w_vram_we   = (w_texel != 16'd0) && !(r_mask[1] && w_vram_rdat[15]);
                w_vram_wdat = ((r_semi && w_texel[15])
                               ? {1'b1, blend(w_vram_rdat[14:0], w_tex_color[14:0], r_draw_mode[6:5])}
                               : w_tex_color) | w_mask_bit;
            end
            S_RECT_W: begin                     // E6h bit 1: leave masked pixels alone
                w_vram_we   = !(r_mask[1] && w_vram_rdat[15]);
                w_vram_wdat = (r_semi ? {1'b0, blend(w_vram_rdat[14:0], w_draw_color[14:0], r_draw_mode[6:5])}
                                      : w_draw_color) | w_mask_bit;
            end
            default: ;
        endcase
        if (w_vstall) w_pop = 1'b0;
    end

    logic [18:0] w_scan_addr;
    logic [15:0] w_scan_dat;
    assign o_vram_we    = w_vram_we;
    assign o_vram_w4    = w_w4;
    assign o_vram_waddr = w_vram_waddr;
    assign o_vram_wdat  = w_vram_wdat;
    assign o_vram_re    = w_vram_re;
    assign o_vram_raddr = w_vram_raddr;
    // Reading ahead (lines of 16 pixels): from a row's first pixel, and each line's, the
    // rest of the row, or the row below when little is left of this one. A rectangle's
    // texels go on along their row.
    wire         w_pf_on  = (r_cx == 11'd0) || (w_px[3:0] == 4'd0);
    wire         w_pf_far = (r_w - r_cx) > 11'd16;
    assign o_vram_pf    = (r_state == S_RECT_R || r_state == S_TEX_B)
                              ? ((!w_pf_on || r_is_line) ? 2'd0 : w_pf_far ? 2'd1 : r_fs_on ? 2'd3 : 2'd2)
                        : (r_state == S_TEX_A && !r_poly && !r_draw_mode[12] && w_pf_far) ? 2'd1 : 2'd0;
    assign o_scan_vaddr = w_scan_addr;
    generate
        if (EXT_VRAM) begin : g_ext_vram
            assign w_vram_rdat = i_vram_rdat;
            assign w_scan_dat  = i_scan_vdat;
        end else begin : g_vram
            ps1_vram #( .ROWS ( VRAM_ROWS ) ) u_vram (
                .i_clk   ( i_clk        ),
                .i_we    ( w_vram_we    ),
                .i_waddr ( w_vram_waddr ),
                .i_wdat  ( w_vram_wdat  ),
                .i_re    ( w_vram_re    ),
                .i_raddr ( w_vram_raddr ),
                .o_rdat  ( w_vram_rdat  ),
                .i_vclk  ( i_vclk       ),
                .i_vaddr ( w_scan_addr  ),
                .o_vdat  ( w_scan_dat   )
            );
            wire w_ext_unused = &{1'b0, i_vram_rdat, i_vram_wait, i_scan_vdat, i_scan_vdat2};
        end
    endgenerate

    // Scan-out: the display area on 640 x 480 VGA, in the i_vclk domain, with a reset
    // asserted with i_rst_n and released on i_vclk
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_vrst;
    always_ff @(posedge i_vclk or negedge i_rst_n) begin
        if (!i_rst_n) r_vrst <= 2'b00;
        else          r_vrst <= {r_vrst[0], 1'b1};
    end
    // The lines GP1(07h) shows, at most 240
    logic [7:0] r_rows;
    wire  [9:0] w_rows = r_v2 - r_v1;
    always_ff @(posedge i_clk)
        r_rows <= (r_v2 <= r_v1) ? 8'd0 : (w_rows > 10'd240) ? 8'd240 : w_rows[7:0];
    ps1_gpu_scanout #( .LBUF ( EXT_VRAM ) ) u_scanout (
        .i_vclk        ( i_vclk        ),
        .i_vrst_n      ( r_vrst[1]     ),
        .i_disp_x      ( r_disp_x      ),
        .i_disp_y      ( r_disp_y      ),
        .i_mode        ( r_mode        ),
        .i_display_off ( r_display_off ),
        .i_rows        ( r_rows        ),
        .i_vblank      ( r_vblank      ),
        .i_bob         ( r_fs_on       ),
        .i_field       ( r_dfield      ),
        .o_vaddr       ( w_scan_addr   ),
        .i_vdat        ( w_scan_dat    ),
        .i_vdat2       ( i_scan_vdat2  ),
        .o_lreq_stb    ( o_scan_lreq_stb ),
        .o_lreq_y      ( o_scan_lreq_y ),
        .o_lreq_x      ( o_scan_lreq_x ),
        .o_lreq_n      ( o_scan_lreq_n ),
        .o_hsync_n     ( o_vga_hsync   ),
        .o_vsync_n     ( o_vga_vsync   ),
        .o_de          ( o_vga_de      ),
        .o_r           ( o_vga_r       ),
        .o_g           ( o_vga_g       ),
        .o_b           ( o_vga_b       )
    );

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_draw_mode   <= 14'd0;
            r_tex_window  <= 20'd0;
            r_area_tl     <= 20'd0;
            r_area_br     <= 20'd0;
            r_offset      <= 22'd0;
            r_mask        <= 2'd0;
            r_irq         <= 1'b0;
            r_display_off <= 1'b1;
            r_dma_dir     <= 2'd0;
            r_disp_x      <= 10'd0;
            r_disp_y      <= 10'd0;
            r_h1          <= 12'h200;
            r_h2          <= 12'hC00;
            r_v1          <= 10'h010;
            r_v2          <= 10'h100;
            r_mode        <= 8'd0;
            r_vram_2mb    <= 1'b0;
            r_gpuread     <= 32'd0;
            r_frac        <= 21'd0;
            r_tick        <= 12'd0;
            r_line        <= RESET_LINE;
            r_field       <= 1'b0;
            r_vblank      <= 1'b0;
            r_dfield      <= 1'b0;
            r_hblank      <= 1'b1;
            r_dot_phase   <= 4'd0;
            r_dot         <= 1'b0;
            r_rptr        <= 4'd0;
            r_wptr        <= 4'd0;
            r_count       <= 5'd0;
            r_state       <= S_IDLE;
            r_cmd         <= 8'd0;
            r_pidx        <= 4'd0;
            for (int i = 0; i < 11; i++) r_p[i] <= 32'd0;
            r_shaded      <= 1'b0;
            r_tex         <= 1'b0;
            r_c0          <= 24'd0;
            r_tc0 <= '0; r_tc1 <= '0; r_tc2 <= '0; r_tl <= '0;
            for (int i = 0; i < 10; i++) r_grad[i] <= 32'd0;
            for (int i = 0; i < 5; i++) r_acc[i] <= 32'd0;
            r_gk <= '0; r_gi <= '0; r_gnum <= '0; r_grem <= '0; r_gneg <= 1'b0;
            r_tri         <= 1'b0;
            r_poly        <= 1'b0;
            r_tx0 <= '0; r_tx1 <= '0; r_tx2 <= '0; r_ty0 <= '0; r_ty1 <= '0; r_ty2 <= '0;
            r_right       <= 1'b0;
            r_row         <= '0;
            r_lx <= '0; r_ux <= '0; r_bx <= '0; r_lr <= '0; r_ur <= '0; r_br <= '0;
            r_lq <= '0; r_uq <= '0; r_bq <= '0; r_lm <= '0; r_um <= '0; r_bm <= '0;
            r_ld <= '0; r_ud <= '0; r_bd <= '0;
            r_color       <= 16'd0;
            r_x0          <= 10'd0;
            r_y0          <= 9'd0;
            r_sx0         <= 10'd0;
            r_sy0         <= 9'd0;
            r_w           <= 11'd0;
            r_cx          <= 11'd0;
            r_cy          <= 10'd0;
            r_left        <= 20'd0;
            r_hi          <= 16'd0;
            r_rd_lo       <= 16'd0;
            r_polyline    <= 1'b0;
            r_is_line     <= 1'b0;
            r_la <= '0; r_lb <= '0; r_lca <= '0; r_lcb <= '0;
            r_ldxv <= '0; r_ldyv <= '0; r_lc0 <= '0; r_lc1 <= '0; r_lk <= '0; r_lleft <= '0;
            r_lcx <= '0; r_lcy <= '0; r_ldx <= '0; r_ldy <= '0;
            for (int i = 0; i < 3; i++) begin r_lc[i] <= '0; r_ldc[i] <= '0; end
            r_ldi <= '0; r_lgi <= '0; r_lnum <= '0; r_lrem <= '0; r_lneg <= 1'b0;
            r_semi        <= 1'b0;
            r_raw         <= 1'b0;
            r_u0          <= 8'd0;
            r_v0          <= 8'd0;
            r_clut        <= 16'd0;
            r_clut_cached <= 16'd0;
            r_clut_valid  <= 1'b0;
            r_clut_8bit   <= 1'b0;
            r_cl_idx      <= 9'd0;
            r_texw        <= 16'd0;
            r_thold       <= 1'b0;
            r_gdet        <= '0;
            o_ack         <= 1'b0;
            o_rdat        <= 32'd0;
        end else begin
            o_ack <= w_access && !w_hold;
            if (w_commit && i_re) begin
                o_rdat <= i_gp1 ? w_gpustat : r_gpuread;
            end

            // Video timing (a GP1(08h) write restarts the dot)
            r_frac      <= w_frac_next;
            r_tick      <= w_tick_next;
            r_line      <= w_line_next;
            r_field     <= w_field_next;
            r_vblank    <= w_vblank_next;
            if (!w_interlace)                     r_dfield <= 1'b0;
            else if (w_vblank_next && !r_vblank)  r_dfield <= !w_field_next;
            else if (w_field_next != r_field)     r_dfield <= w_field_next;
            r_hblank    <= (w_tick_next < HBLANK_END) || (w_tick_next >= (w_pal ? HBLANK_PAL : HBLANK_NTSC));
            r_dot       <= w_dot_next;
            r_dot_phase <= w_dot_phase_next;

            // GP0 FIFO
            if (w_push) begin
                r_fifo[r_wptr] <= i_dma_wr ? i_dma_wdat : i_wdat;
                r_wptr         <= r_wptr + 4'd1;
            end
            if (w_pop) r_rptr <= r_rptr + 4'd1;
            r_count <= r_count + 5'(w_push) - 5'(w_pop);

            // Executor: one FIFO word or one pixel per cycle (two per pixel to copy); it
            // holds while external VRAM waits
            if (!w_vstall) case (r_state)
                S_IDLE: if (w_have) begin
                    r_cmd  <= w_op;
                    r_pidx <= 4'd0;
                    case (w_op)
                        8'h02: begin            // fill: 24-bit colour to 15-bit
                            r_color <= {1'b0, w_head[23:19], w_head[15:11], w_head[7:3]};
                            r_state <= S_PARAM;
                        end
                        8'h80, 8'hA0, 8'hC0: r_state <= S_PARAM;
                        8'h20, 8'h21, 8'h22, 8'h23, 8'h24, 8'h25, 8'h26, 8'h27,
                        8'h28, 8'h29, 8'h2A, 8'h2B, 8'h2C, 8'h2D, 8'h2E, 8'h2F,
                        8'h30, 8'h31, 8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37,
                        8'h38, 8'h39, 8'h3A, 8'h3B, 8'h3C, 8'h3D, 8'h3E, 8'h3F: begin
                            // triangle or quad: per corner a colour (after the first, if
                            // shaded), a vertex and a UV word (if textured)
                            r_color  <= {1'b0, w_head[23:19], w_head[15:11], w_head[7:3]};
                            r_c0     <= w_head[23:0];
                            r_semi   <= w_head[25];
                            r_raw    <= w_head[24];
                            r_tex    <= w_head[26];
                            r_shaded <= w_head[28];
                            r_state  <= S_PARAM;
                        end
                        8'h40, 8'h41, 8'h42, 8'h43, 8'h44, 8'h45, 8'h46, 8'h47,
                        8'h48, 8'h49, 8'h4A, 8'h4B, 8'h4C, 8'h4D, 8'h4E, 8'h4F,
                        8'h50, 8'h51, 8'h52, 8'h53, 8'h54, 8'h55, 8'h56, 8'h57,
                        8'h58, 8'h59, 8'h5A, 8'h5B, 8'h5C, 8'h5D, 8'h5E, 8'h5F: begin
                            // line: two vertices (a colour before the second if
                            // shaded); a polyline then takes a vertex at a time
                            r_color    <= {1'b0, w_head[23:19], w_head[15:11], w_head[7:3]};
                            r_c0       <= w_head[23:0];
                            r_semi     <= w_head[25];
                            r_shaded   <= w_head[28];
                            r_polyline <= w_head[27];
                            r_state    <= S_PARAM;
                        end
                        8'h60, 8'h61, 8'h62, 8'h63, 8'h68, 8'h69, 8'h6A, 8'h6B,
                        8'h70, 8'h71, 8'h72, 8'h73, 8'h78, 8'h79, 8'h7A, 8'h7B: begin
                            // flat rectangle: a vertex, and a size if variable
                            r_color <= {1'b0, w_head[23:19], w_head[15:11], w_head[7:3]};
                            r_semi  <= w_head[25];
                            r_state <= S_PARAM;
                        end
                        8'h64, 8'h65, 8'h66, 8'h67, 8'h6C, 8'h6D, 8'h6E, 8'h6F,
                        8'h74, 8'h75, 8'h76, 8'h77, 8'h7C, 8'h7D, 8'h7E, 8'h7F: begin
                            // textured rectangle: a vertex, UV and CLUT, and a size if
                            // variable; the texture page is E1h's
                            r_c0    <= w_head[23:0];
                            r_semi  <= w_head[25];
                            r_raw   <= w_head[24];
                            r_state <= S_PARAM;
                        end
                        8'h01: r_clut_valid <= 1'b0;    // clear the texture cache
                        8'h1F: r_irq        <= 1'b1;
                        8'hE1: r_draw_mode  <= w_head[13:0];
                        8'hE2: r_tex_window <= w_head[19:0];
                        8'hE3: r_area_tl    <= w_head[19:0];
                        8'hE4: r_area_br    <= w_head[19:0];
                        8'hE5: r_offset     <= w_head[21:0];
                        8'hE6: r_mask       <= w_head[1:0];
                        default: ;              // drawing commands: not yet
                    endcase
                end
                S_PARAM: if (w_have) begin
                    r_p[r_pidx] <= w_head;
                    r_pidx <= r_pidx + 4'd1;
                    // a textured polygon takes its CLUT from the first UV word and its
                    // texture page (E1h bits 0-8 and 11) from the second
                    if (r_cmd[7:5] == 3'b001 && r_cmd[2]) begin
                        if (r_pidx == 4'd1) r_clut <= w_head[31:16];
                        if (r_pidx == w_stride + 4'd1) begin
                            r_draw_mode[8:0] <= w_head[24:16];
                            r_draw_mode[11]  <= w_head[27];
                        end
                    end
                    if (r_pidx == ((r_cmd == 8'h80) ? 4'd2 :
                                   (r_cmd[7:5] == 3'b001) ? w_poly_last :
                                   (r_cmd[7:5] == 3'b010) ? (r_cmd[4] ? 4'd2 : 4'd1) :
                                   (r_cmd[7:5] == 3'b011) ? ((r_cmd[4:3] == 2'd0 ? 4'd1 : 4'd0) + 4'(r_cmd[2])) : 4'd1))
                        r_state <= S_SETUP;
                end
                S_SETUP: begin
                    logic [10:0] width;
                    logic [ 9:0] height;
                    r_cx   <= 11'd0;
                    r_cy   <= 10'd0;
                    r_poly <= 1'b0;
                    r_is_line <= 1'b0;
                    if (r_cmd[7:5] == 3'b010) begin
                        r_la    <= r_p[0];
                        r_lb    <= r_cmd[4] ? r_p[2] : r_p[1];
                        r_lca   <= r_c0;
                        r_lcb   <= r_cmd[4] ? r_p[1][23:0] : r_c0;
                        r_state <= S_LINE;
                    end else if (r_cmd[7:5] == 3'b001) begin
                        // a textured polygon loads its CLUT first, if the cache misses
                        r_tri    <= 1'b0;
                        r_cl_idx <= 9'd0;
                        r_state  <= (r_tex && w_clut_load) ? S_CLUT : S_PREP;
                    end else if (r_cmd[7:5] == 3'b011) begin
                        // flat rectangle: vertex + offset, truncated to 11 bits, then
                        // clipped to the drawing area (E3h/E4h, inclusive)
                        logic signed [12:0] x, y, x1, y1, cx0, cy0, cx1, cy1, tlx, tly, brx, bry;
                        logic [10:0] rw;
                        logic [ 9:0] rh;
                        x  = sext11(11'(sext11(r_p[0][10:0]) + sext11(r_offset[10:0])));
                        y  = sext11(11'(sext11(r_p[0][26:16]) + sext11(r_offset[21:11])));
                        case (r_cmd[4:3])
                            2'd0: begin
                                rw = {1'b0, r_cmd[2] ? r_p[2][9:0]   : r_p[1][9:0]};
                                rh = {1'b0, r_cmd[2] ? r_p[2][24:16] : r_p[1][24:16]};
                            end
                            2'd1: begin rw = 11'd1;  rh = 10'd1;  end
                            2'd2: begin rw = 11'd8;  rh = 10'd8;  end
                            default: begin rw = 11'd16; rh = 10'd16; end
                        endcase
                        x1  = x + 13'(rw) - 13'sd1;
                        y1  = y + 13'(rh) - 13'sd1;
                        tlx = {3'b000, r_area_tl[9:0]};
                        tly = {3'b000, r_area_tl[19:10]};
                        brx = {3'b000, r_area_br[9:0]};
                        bry = {3'b000, r_area_br[19:10]};
                        cx0 = (x > tlx)  ? x  : tlx;
                        cy0 = (y > tly)  ? y  : tly;
                        cx1 = (x1 < brx) ? x1 : brx;
                        cy1 = (y1 < bry) ? y1 : bry;
                        width  = 11'(cx1 - cx0 + 13'sd1);
                        height = 10'(cy1 - cy0 + 13'sd1);
                        r_x0   <= cx0[9:0];
                        r_y0   <= cy0[8:0];
                        r_w    <= width;
                        r_left <= 20'(width) * 20'(height);
                        // the first texel: UV + (clipped origin - origin), or minus it when
                        // flipped (E1h bits 12-13), mod 256
                        r_clut <= r_p[1][31:16];
                        r_u0   <= r_draw_mode[12] ? r_p[1][7:0]  - 8'(cx0 - x) : r_p[1][7:0]  + 8'(cx0 - x);
                        r_v0   <= r_draw_mode[13] ? r_p[1][15:8] - 8'(cy0 - y) : r_p[1][15:8] + 8'(cy0 - y);
                        r_cl_idx <= 9'd0;
                        if (rw == 11'd0 || rh == 10'd0 || cx0 > cx1 || cy0 > cy1) r_state <= S_IDLE;
                        else if (!r_cmd[2])  r_state <= S_RECT_R;
                        else if (w_clut_load) r_state <= S_CLUT;
                        else                 r_state <= S_TEX_A;
                    end else if (r_cmd == 8'h02) begin
                        // fill: x to 16 pixels, width rounded up to 16, as DuckStation
                        width  = (11'(r_p[1][9:0]) + 11'd15) & 11'h7F0;
                        height = {1'b0, r_p[1][24:16]};
                        r_x0   <= {r_p[0][9:4], 4'd0};
                        r_y0   <= r_p[0][24:16];
                        r_w    <= width;
                        r_left <= 20'(width) * 20'(height);
                        r_state <= (width == 11'd0 || height == 10'd0) ? S_IDLE : S_FILL;
                    end else begin
                        logic [31:0] size;
                        size   = (r_cmd == 8'h80) ? r_p[2] : r_p[1];
                        width  = 11'((size[15:0] - 16'd1) & 16'h3FF) + 11'd1;
                        height = 10'((size[31:16] - 16'd1) & 16'h1FF) + 10'd1;
                        r_w    <= width;
                        r_left <= 20'(width) * 20'(height);
                        if (r_cmd == 8'h80) begin
                            r_sx0   <= r_p[0][9:0];
                            r_sy0   <= r_p[0][24:16];
                            r_x0    <= r_p[1][9:0];
                            r_y0    <= r_p[1][24:16];
                            r_state <= S_COPY_R;
                        end else begin
                            r_x0    <= r_p[0][9:0];
                            r_y0    <= r_p[0][24:16];
                            r_state <= (r_cmd == 8'hA0) ? S_WRITE_LO : S_READ_A;
                        end
                    end
                end
                S_FILL, S_WRITE_HI, S_COPY_W: begin
                    r_state <= w_row_skip ? (w_skip_last ? S_IDLE : S_FILL) : w_last ? S_IDLE : (r_state == S_FILL)     ? S_FILL :
                                                 (r_state == S_WRITE_HI) ? S_WRITE_LO : S_COPY_R;
                end
                S_WRITE_LO: if (w_have) begin
                    r_hi    <= w_head[31:16];
                    r_state <= w_last ? S_IDLE : S_WRITE_HI;
                end
                S_COPY_R: r_state <= S_COPY_W;
                S_READ_A: r_state <= S_READ_B;
                S_READ_B: begin
                    r_rd_lo <= w_vram_rdat;
                    r_state <= S_READ_C;
                end
                S_READ_C: begin
                    r_gpuread <= {w_vram_rdat, r_rd_lo};
                    r_state   <= S_READ_W;
                end
                S_READ_W: if (w_gpuread) r_state <= (r_left == 20'd0) ? S_IDLE : S_READ_A;
                S_RECT_R: r_state <= !w_row_skip ? S_RECT_W : w_skip_last ? S_IDLE : S_RECT_R;
                S_RECT_W: r_state <= w_last ? (r_is_line ? S_LPIX : r_poly ? S_STEP : S_IDLE)
                                            : (w_need_dst || w_row_end) ? S_RECT_R : S_RECT_W;
                S_CLUT: begin                   // one entry a cycle, written a cycle later
                    r_cl_idx <= r_cl_idx + 9'd1;
                    if (r_cl_idx == w_clut_size) begin
                        r_clut_valid  <= 1'b1;
                        r_clut_cached <= r_clut;
                        r_clut_8bit   <= (r_draw_mode[8:7] == 2'd1);
                        r_state       <= (r_cmd[7:5] == 3'b001) ? S_PREP : S_TEX_A;
                    end
                end
                S_TEX_A: begin
                    r_thold <= 1'b0;
                    r_state <= !w_row_skip ? S_TEX_B : w_skip_last ? S_IDLE : S_TEX_A;
                end
                S_TEX_B: begin
                    r_texw  <= w_tword;
                    r_state <= S_TEX_W;
                end
                S_TEX_W: begin
                    r_thold <= w_tex_same;
                    r_state <= w_last ? (r_poly ? S_STEP : S_IDLE) : w_tex_same ? S_TEX_B : S_TEX_A;
                end
                S_PREP: begin
                    if (w_tri_draw) begin
                        r_tx0 <= w_sx0;  r_ty0 <= w_sy0;
                        r_tx1 <= w_sx1;  r_ty1 <= w_sy1;
                        r_tx2 <= w_sx2;  r_ty2 <= w_sy2;
                        r_right <= w_tri_right;
                        r_row   <= w_sy0;
                        r_tc0 <= w_sc0;  r_tc1 <= w_sc1;  r_tc2 <= w_sc2;
                        r_tl  <= w_tl;
                        r_state <= S_EDGE0;
                    end else if (r_cmd[3] && !r_tri) begin
                        r_tri <= 1'b1;
                    end else begin
                        r_state <= S_IDLE;
                    end
                end
                S_EDGE0: begin                  // long edge v0-v2
                    if (r_ehalf) begin
                        r_lx <= r_tx0;  r_lr <= 9'd0;  r_lq <= w_div_q;  r_lm <= w_div_r;  r_ld <= w_div_d;
                        r_state <= S_EDGE1;
                    end
                end
                S_EDGE1: begin                  // upper short edge v0-v1
                    if (r_ehalf) begin
                        r_ux <= r_tx0;  r_ur <= 9'd0;  r_uq <= w_div_q;  r_um <= w_div_r;  r_ud <= w_div_d;
                        r_state <= S_EDGE2;
                    end
                end
                S_EDGE2: begin                  // lower short edge v1-v2, from row y1
                    if (r_ehalf) begin
                        r_bx <= r_tx1;  r_br <= 9'd0;  r_bq <= w_div_q;  r_bm <= w_div_r;  r_bd <= w_div_d;
                        r_gk <= w_gk_first;
                        r_gi <= 6'd0;
                        r_state <= (r_shaded || r_tex) ? S_GRAD : S_ROW;
                    end
                end
                S_GRAD: begin                   // four, six or ten divisions, 10 cycles each
                    if (r_gi == 6'd0) begin
                        r_gnum <= w_gn[31] ? 32'(-w_gn) : w_gn;
                        r_grem <= 22'd0;
                        r_gneg <= w_gn[31] ^ w_det[31];
                        r_gdet <= w_det[31] ? 22'(-w_det) : w_det[21:0];
                    end else if (r_gi <= 6'd8) begin
                        logic [22:0] trial;
                        logic [21:0] rem;
                        logic [31:0] num;
                        rem = r_grem;
                        num = r_gnum;
                        for (int b = 0; b < 4; b++) begin
                            trial = {rem, num[31]};
                            num   = {num[30:0], trial >= 23'(r_gdet)};
                            rem   = num[0] ? 22'(trial - 23'(r_gdet)) : trial[21:0];
                        end
                        r_grem <= rem;
                        r_gnum <= num;
                    end else begin
                        r_grad[r_gk] <= (r_gneg ? -r_gnum : r_gnum) << 12;
                    end
                    if (r_gi == 6'd9) begin
                        r_gi <= 6'd0;
                        r_gk <= w_gk_next;
                        if (r_gk == w_gk_last) r_state <= S_ROW;
                    end else begin
                        r_gi <= r_gi + 6'd1;
                    end
                end
                S_ROW: begin                    // this row's span, clipped to the drawing area
                    if (w_span_draw && !(r_fs_on && r_row[0] == r_fs_lsb)) begin
                        r_x0    <= w_span_x0[9:0];
                        r_y0    <= r_row[8:0];
                        r_w     <= w_span_w;
                        r_left  <= 20'(w_span_w);
                        r_cx    <= 11'd0;
                        r_cy    <= 10'd0;
                        r_poly  <= 1'b1;
                        r_state <= r_tex ? S_TEX_A : S_RECT_R;
                        for (int c = 0; c < 5; c++) r_acc[c] <= w_span_acc[c];
                    end else begin
                        r_state <= S_STEP;
                    end
                end
                S_STEP: begin                   // next row: step the edges in use
                    r_poly <= 1'b0;
                    {r_lx, r_lr} <= edge_step(r_lx, r_lr, r_lq, r_lm, r_ld);
                    if (r_row < r_ty1) {r_ux, r_ur} <= edge_step(r_ux, r_ur, r_uq, r_um, r_ud);
                    else               {r_bx, r_br} <= edge_step(r_bx, r_br, r_bq, r_bm, r_bd);
                    r_row <= r_row + 13'sd1;
                    if (r_row + 13'sd1 >= r_ty2) begin
                        if (r_cmd[3] && !r_tri) begin
                            r_tri   <= 1'b1;
                            r_state <= S_PREP;
                        end else begin
                            r_state <= S_IDLE;
                        end
                    end else begin
                        r_state <= S_ROW;
                    end
                end
                S_LINE: begin                   // set up a segment
                    logic signed [12:0] x0, y0;
                    logic [23:0] c0;
                    x0 = w_lswap ? w_lbx : w_lax;
                    y0 = w_lswap ? w_lby : w_lay;
                    c0 = w_lswap ? r_lcb : r_lca;
                    r_ldxv <= w_lswap ? w_lax - w_lbx : w_lbx - w_lax;
                    r_ldyv <= w_lswap ? w_lay - w_lby : w_lby - w_lay;
                    r_lc0  <= c0;
                    r_lc1  <= w_lswap ? r_lca : r_lcb;
                    r_lk   <= w_lk;
                    r_lleft <= 11'(w_lk) + 11'd1;
                    r_lcx  <= {x0[10:0], 32'h8000_0000} - 43'd1024;
                    r_lcy  <= {y0[10:0], 32'h8000_0000}
                              - (((w_lswap ? w_lay - w_lby : w_lby - w_lay) < 13'sd0) ? 43'd1024 : 43'd0);
                    r_ldx  <= '0;
                    r_ldy  <= '0;
                    for (int c = 0; c < 3; c++) begin
                        r_lc[c]  <= {c0[8*c +: 8], 24'h800000};
                        r_ldc[c] <= '0;
                    end
                    r_ldi  <= 3'd0;
                    r_lgi  <= 6'd0;
                    if (w_lcull)                r_state <= r_polyline ? S_LNEXT : S_IDLE;
                    else if (w_lk == 10'd0)     r_state <= S_LPIX;
                    else                        r_state <= S_LDIV;
                end
                S_LDIV: begin                   // two or five divisions, 46 cycles each
                    if (r_lgi == 6'd0) begin
                        r_lnum <= w_lmag;
                        r_lrem <= 10'd0;
                        r_lneg <= w_lnegd;
                    end else if (r_lgi <= 6'd44) begin
                        logic [10:0] trial;
                        trial = {r_lrem, r_lnum[43]};
                        if (trial >= 11'(r_lk)) begin
                            r_lrem <= 10'(trial - 11'(r_lk));
                            r_lnum <= {r_lnum[42:0], 1'b1};
                        end else begin
                            r_lrem <= trial[9:0];
                            r_lnum <= {r_lnum[42:0], 1'b0};
                        end
                    end else begin
                        logic [43:0] q;
                        q = r_lneg ? -r_lnum : r_lnum;
                        case (r_ldi)
                            3'd0:    r_ldx <= q[42:0];
                            3'd1:    r_ldy <= q[42:0];
                            default: r_ldc[2'(r_ldi - 3'd2)] <= q[31:0] << 12;
                        endcase
                    end
                    if (r_lgi == 6'd45) begin
                        r_lgi <= 6'd0;
                        r_ldi <= r_ldi + 3'd1;
                        if (w_lend) r_state <= S_LPIX;
                    end else begin
                        r_lgi <= r_lgi + 6'd1;
                    end
                end
                S_LPIX: begin                   // the next pixel: draw it if inside, step
                    if (r_lleft == 11'd0) begin
                        r_state <= r_polyline ? S_LNEXT : S_IDLE;
                    end else begin
                        r_lleft <= r_lleft - 11'd1;
                        r_lcx   <= r_lcx + r_ldx;
                        r_lcy   <= r_lcy + r_ldy;
                        for (int c = 0; c < 3; c++) r_lc[c] <= r_lc[c] + r_ldc[c];
                        if (w_lin && !(r_fs_on && w_lpy[0] == r_fs_lsb)) begin
                            r_x0   <= w_lpx[9:0];
                            r_y0   <= w_lpy[8:0];
                            r_w    <= 11'd1;
                            r_left <= 20'd1;
                            r_cx   <= 11'd0;
                            r_cy   <= 10'd0;
                            r_is_line <= 1'b1;
                            for (int c = 0; c < 3; c++) r_acc[c] <= r_lc[c];
                            r_state <= S_RECT_R;
                        end
                    end
                end
                S_LNEXT: if (w_have) begin      // polyline: a terminator, or the next vertex
                    if (w_lterm) begin
                        r_state <= S_IDLE;
                    end else begin
                        r_la  <= r_lb;
                        r_lca <= r_lcb;
                        if (r_shaded) begin
                            r_lcb   <= w_head[23:0];
                            r_state <= S_LNEXTV;
                        end else begin
                            r_lb    <= w_head;
                            r_state <= S_LINE;
                        end
                    end
                end
                S_LNEXTV: if (w_have) begin
                    r_lb    <= w_head;
                    r_state <= S_LINE;
                end
                default: r_state <= S_IDLE;
            endcase
            // Every pixel written or fetched moves on in raster order
            if (!w_vstall && (w_vram_we || r_state == S_READ_A || r_state == S_READ_B
                              || r_state == S_RECT_W || r_state == S_TEX_W)) begin
                if (w_row_end) begin
                    r_cx <= 11'd0;
                    r_cy <= r_cy + 10'd1;
                end else begin
                    r_cx <= r_cx + 11'(w_step);
                end
                if (r_left != 20'd0) r_left <= r_left - 20'(w_step);
                if ((r_state == S_RECT_W || r_state == S_TEX_W) && r_poly)
                    for (int c = 0; c < 5; c++) r_acc[c] <= r_acc[c] + r_grad[c];
            end
            if (!w_vstall && w_row_skip) begin
                r_cy   <= r_cy + 10'd1;
                r_left <= r_left - 20'(r_w);
            end

            // GP1: display control
            if (w_gp1) begin
                case (w_cmd)
                    8'h00: begin                // reset: not the timing, GPUREAD or 09h
                        r_draw_mode   <= 14'd0;
                        r_tex_window  <= 20'd0;
                        r_area_tl     <= 20'd0;
                        r_area_br     <= 20'd0;
                        r_offset      <= 22'd0;
                        r_mask        <= 2'd0;
                        r_irq         <= 1'b0;
                        r_display_off <= 1'b1;
                        r_dma_dir     <= 2'd0;
                        r_disp_x      <= 10'd0;
                        r_disp_y      <= 10'd0;
                        r_h1          <= 12'h200;
                        r_h2          <= 12'hC00;
                        r_v1          <= 10'h010;
                        r_v2          <= 10'h100;
                        r_mode        <= 8'd0;
                        r_dot_phase   <= 4'd0;
                        r_clut_valid  <= 1'b0;
                        r_rptr        <= 4'd0;
                        r_wptr        <= 4'd0;
                        r_count       <= 5'd0;
                        r_state       <= S_IDLE;
                    end
                    8'h01: begin                // clear the FIFO, stop any command
                        r_clut_valid <= 1'b0;
                        r_rptr  <= 4'd0;
                        r_wptr  <= 4'd0;
                        r_count <= 5'd0;
                        r_state <= S_IDLE;
                    end
                    8'h02: r_irq         <= 1'b0;
                    8'h03: r_display_off <= i_wdat[0];
                    8'h04: r_dma_dir     <= i_wdat[1:0];
                    8'h05: begin
                        r_disp_x <= i_wdat[9:0];
                        r_disp_y <= i_wdat[19:10];
                    end
                    8'h06: begin
                        r_h1 <= i_wdat[11:0];
                        r_h2 <= i_wdat[23:12];
                    end
                    8'h07: begin
                        r_v1 <= i_wdat[9:0];
                        r_v2 <= i_wdat[19:10];
                    end
                    8'h08: begin
                        r_mode      <= i_wdat[7:0];
                        r_dot_phase <= 4'd0;
                    end
                    8'h09: r_vram_2mb <= i_wdat[0];
                    8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15, 8'h16, 8'h17,
                    8'h18, 8'h19, 8'h1A, 8'h1B, 8'h1C, 8'h1D, 8'h1E, 8'h1F: begin
                        case (i_wdat[3:0])      // get GPU info; other indexes keep it
                            4'h2: r_gpuread <= {12'd0, r_tex_window};
                            4'h3: r_gpuread <= {12'd0, r_area_tl};
                            4'h4: r_gpuread <= {12'd0, r_area_br};
                            4'h5: r_gpuread <= {10'd0, r_offset};
                            4'h7: r_gpuread <= 32'd2;
                            4'h8: r_gpuread <= 32'd0;
                            default: ;
                        endcase
                    end
                    default: ;
                endcase
            end
        end
    end

    // Inputs and state the display control does not use yet (drawing, scan-out, DMA)
    wire w_unused = &{1'b0, r_draw_mode[13:12], r_disp_x, r_disp_y[9:1],
                      r_h1, r_h2, r_vram_2mb, r_p[0][31:27], r_p[0][15:11], w_span_x0[12:10],
                      r_p[1][31:27], r_p[1][15:11], r_p[2][31:27], r_p[2][15:11], r_p[3][31:27], r_p[3][15:11],
                      r_p[5][31:24]};

    assign o_hblank    = r_hblank;
    assign o_vblank    = r_vblank;
    assign o_dot       = r_dot;
    assign o_dma_req   = w_dreq;
    assign o_dma_wrdy  = (r_count != 5'd16);
    assign o_dma_rrdy  = !w_fetching;
    assign o_dma_rdat  = r_gpuread;
    assign o_irq       = r_irq;

endmodule : ps1_gpu
`default_nettype wire
