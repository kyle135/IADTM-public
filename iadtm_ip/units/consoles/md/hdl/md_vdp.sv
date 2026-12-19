//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        md_vdp.sv
//  Module:      md_vdp
//  Description:
//      Mega Drive VDP (315-5313), Gates 4 to 7: the 68000 ports, the 24 registers,
//      the write FIFO and read prefetch, VRAM, CRAM and VSRAM, the raster timing with
//      its access slots, the H-interrupt counter, the V-interrupt (to md_irq and the
//      Z80), the HV counter, and the planes, window, sprites and backdrop drawn to RGB
//      with shadow/highlight, and DMA from the 68000 bus, VRAM fill and VRAM copy.
//      Mode 5 only.
//
//      Ports (A4-A1 within $C00000-$C0001F):
//        $00-$03  data       word or byte; a byte write is taken on both halves
//        $04-$07  control    write: command words; read: status
//        $08-$0F  HV counter read: {V, H}; writes ignored
//        $10-$17  PSG        a write with /LDS goes to o_psg_wr (the SN76489, Gate 8)
//        $18-$1F  unused     reads $FFFF, writes ignored
//
//      Command protocol (as Genesis Plus GX models it): with no first word pending, a
//      control write loads CD1-CD0 = D15-D14 and A13-A0 = D13-D0; if D15-D14 = 10 it
//      also writes register D12-D8 (0-23) with D7-D0, else it leaves a first word
//      pending. The second word loads A16-A14 = D2-D0 and CD5-CD2 = D7-D4. A data-port
//      access or a status read clears the pending flag. Codes (CD3-CD0): 0001 VRAM
//      write, 0011 CRAM write, 0101 VSRAM write, 0000 VRAM read, 1000 CRAM read, 0100
//      VSRAM read, 1100 VRAM 8-bit read. The address steps by register 15 after each
//      data access.
//
//      Writes go into a 4-entry FIFO with their code and address; the 68000 waits
//      (o_ready low) while the FIFO is full. Entries drain in external access slots:
//      a VRAM word takes two slots (the VRAM port is byte-wide), a CRAM or VSRAM word
//      one (an entry with CD2-CD1 = 00 but no valid write code also takes two, and
//      writes nothing). Setting a read address, and every data-port read, schedules a prefetch,
//      done in the first external slot once the FIFO is empty; a data-port read waits
//      for it (and asks for one if none is pending, as out of reset). Memory formats: a VRAM write at an odd address writes the word at the
//      even address with its bytes swapped; a VRAM read ignores A0; CRAM keeps 9 bits
//      a colour (D11-D9, D7-D5, D3-D1) and reads them back in place with the other
//      bits 0; VSRAM keeps 11 bits for each of 40 entries, and a write beyond entry 39
//      is dropped (a read there gives 0); the 8-bit read gives the VRAM byte at A0 ^ 1
//      in D7-D0 with D15-D8 0.
//
//      Status: {001101, FIFO empty, FIFO full, F (V-interrupt pending, from md_irq),
//      sprite overflow, collision, odd frame, V-blank, H-blank, DMA, PAL}. DMA is
//      1 from the command that arms a fill, or starts a copy or a 68000-bus transfer,
//      to its last unit. V-blank also reads 1 while the display is disabled (register 1
//      bit 6). A status read clears the sprite flags at its strobe and shows them as
//      they were until its cycle ends.
//
//      Raster (NTSC, V28): the pixel clock is MCLK/10 in H32 and MCLK/8 in H40, with
//      30 pixels at MCLK/10 during horizontal sync, so every line is 3,420 MCLK. The
//      9-bit H counter runs $000-$127 then $1D2-$1FF (H32, 342 pixels) or $000-$16C
//      then $1C9-$1FF (H40, 420 pixels); the HV counter shows H8-H1. The V counter runs
//      $000-$0EA then $1E5-$1FF (262 lines) and steps when H reaches $10A (H32) or $14A
//      (H40). Active display is lines 0-223, pixels $000-$0FF or $000-$13F. A change of
//      H32/H40 takes effect when H wraps to $000.
//
//        H-blank flag   set at H = $126 (H32) / $166 (H40), cleared at $00A / $00C
//        V-blank flag   set when V steps to $0E0, cleared when it steps to $1FF
//        V-interrupt    at V = $0E0, H = $002: o_vint, and the Z80's /INT for one line
//        H-interrupt    when V steps off a line 0-224, the counter (register 10) is
//                       decremented, or on 0 raises o_hint and reloads; off any other
//                       line it reloads
//        HSYNC          H = $1D9-$1F2 (H32, 26 pixels) / $1CA-$1E9 (H40, 32 pixels)
//        VSYNC          V = $1E5-$1E7
//
//      Interlace (register 12 LSM1-LSM0 = 01 or 11) toggles the odd-frame flag at every
//      frame and changes the V counter's form: mode 1 shows {V7-V1, V8}, mode 2
//      {V6-V0, odd}. Each field stays 262 lines. The HV latch: with register 0 bit 1
//      set, the HV counter port shows the value latched at the last i_hl pulse (the
//      I/O chip's HL, md_io's TH interrupt) or at the write that set the bit.
//
//      Access slots: one every two pixels, at odd H (171 a line in H32, 210 in H40).
//      On an active line (display enabled, V < $0E0) a slot is external at H = 16g + 5
//      for each 2-cell group g of the display width with g mod 4 != 3, and at
//      H = $103/$105/$121/$1E7 (H32) or $143/$145/$1D1 (H40): 16 (H32) or 18 (H40) a
//      line. On other lines every slot is external but the refresh slots, one every 64
//      pixels: H = 16g + 5 with g mod 4 = 3, and $1DF (H32) or $1D1 (H40), which
//      leaves 166 (H32) or 204 (H40). The active slots are at Genesis Plus GX's
//      master-clock times from the V step, except $1D1, 6 MCLK later than its 352. The
//      refresh slot outside the display width is placed by the 64-pixel spacing.
//
//      DMA (Gate 7), as Genesis Plus GX models it. A second command word with CD5 set,
//      while register 1 bit 4 (M1) is set, starts what register 23 bits 7-6 select.
//      Registers 20-19 are the length (0 = 65,536) and registers 22-21 the source; both
//      count as the DMA runs, so they end at 0 and at source + length.
//
//        68000 bus   (0x) words from {register 23 bits 6-0, registers 22-21, 0}; the
//                    source wraps within its 128 KiB. The VDP takes the 68000's bus
//                    (/BR, /BG, /BGACK), reads a word whenever the FIFO has room, and
//                    pushes it with the command's code and address; the bus goes back
//                    once the last word is pushed, with up to 4 words still to drain.
//                    The command's write cycle is held (o_ready) until /BG, so the
//                    68000 runs no further cycle before the transfer.
//        Fill        (10) armed by the command, started by the next data-port write,
//                    which is written as usual. Then, with the FIFO empty, one unit a
//                    slot: to VRAM, the high byte of the last word written, at
//                    address ^ 1; to CRAM or VSRAM, the word in the FIFO's next entry
//                    (the one written four writes ago). Another code writes nothing.
//        Copy        (11) VRAM bytes from source ^ 1 to address ^ 1, two slots each
//                    (read, write). CD4 clear locks the console up; here it copies
//                    nothing and ends.
//
//      The FIFO goes before a fill or a copy, and a read prefetch after them. On blanked
//      lines a 68000-bus transfer to CRAM or VSRAM also loses the slot after each
//      refresh slot: 161 (H32) or 198 (H40) words a line.
//
//      The DMA read port: o_dma_rd is high with o_dma_adr for at least DMA_RD_MCLK
//      clocks, until i_dma_ready at the end of them, then low for at least two.
//
//      Drawing (Gates 5 and 6). From the V step to line y (0-223), before its first
//      pixel, one engine on VRAM port B draws the line's sprites into a sprite line
//      buffer, then its planes into two more, then builds line y + 1's sprite list
//      (for line 0 at the V step to $1FF); at most about 2,100 MCLK of the line's
//      3,420. Sprites go first so that the planes, drawn column by column, stay ahead
//      of the display.
//
//      Planes (Gate 5). Line y is drawn into two line buffers, A (plane A or the
//      window) and B: the engine reads the line's two H scroll words, then for each
//      16-pixel column c = -1 to 15 (H32) / 19 (H40) the name entries and pattern rows
//      of plane B's two tiles, plane A's two, and the window's two where the column is
//      window. Registers and VSRAM are taken at the V step (so a change made in the
//      H-interrupt that comes with it shows from line y + 1, as Genesis Plus GX draws
//      it); VRAM is read as the line is drawn (about 1,500 MCLK at most).
//
//        H scroll    the words at register 13 x $400 + (y & M) x 4 (A) and + 2 (B),
//                    M = $00 / $07 / $F8 / $FF for register 11 bits 1-0 = 00 / 01 /
//                    10 / 11; ten bits. A plane pixel at x comes from plane x - hs.
//        V scroll    VSRAM 0 (A) and 1 (B), or with register 11 bit 2 entries 2c and
//                    2c + 1 for screen column c; the column left of the plane's first
//                    takes VSRAM 38 AND 39 in H40, 0 in H32. Plane line v = (y + vs)
//                    AND the row mask.
//        Plane size  register 16 bits 1-0 = 00 / 01 / 10 / 11: row stride 64 / 128 /
//                    1 / 256 bytes, 32 / 64 / 32 / 128 cells; bits 5-4: row mask $0FF
//                    / $1FF / $2FF / $3FF. A name entry is at base + (((v >> 3) x
//                    stride) AND $1FC0) + 2 x cell. The prohibited settings follow
//                    Genesis Plus GX's tables.
//        Tables      plane A register 2 bits 5-3 x $2000, plane B register 4 bits 2-0
//                    x $2000, window register 3 bits 5-1 x $800 (bit 1 ignored in
//                    H40), 32 (H32) or 64 (H40) cells a row, not scrolled.
//        Name entry  {priority, palette (2), vflip, hflip, tile (11)}; a pattern row
//                    is two words at tile x 32 + row x 4, pixel 0 in D15-D12.
//        Window      the whole line where register 18 says (DOWN = bit 7: y >= WVP x
//                    8, else y < WVP x 8), else the 16-pixel columns c < WHP
//                    (register 17 bit 7 = 0) or c >= WHP (bit 7 = 1). Plane A is not
//                    drawn there. Where plane A starts after a left window and has a
//                    fine H scroll, its partial column takes the next column's name
//                    entry (the console's window bug, as Genesis Plus GX models it).
//
//      Sprites (Gate 6), as Genesis Plus GX models them. The table is at register 5 x
//      $200 (bit 0 ignored in H40); an entry is 8 bytes: {Y (9 bits)}, {width - 1
//      (2), height - 1 (2) in cells, link (7)}, a name entry, {X (9 bits)}, with the
//      screen at 128, 128. The SAT cache keeps each entry's first two words: a VRAM
//      write that falls in the table (by register 5 and register 12's H40 at the time
//      of the write) updates them, and only such a write does, so moving the table
//      keeps the old Y, size and link with the new name and X.
//
//        List        built for line t from the registers at the V step to t - 1: the
//                    links from entry 0, at most 80 entries (H40) / 64 (H32), ending
//                    at link 0 or a link at or past 80 / 64; an entry is on line t if
//                    0 <= t + 128 - Y < height; the first 20 / 16 are kept (name entry
//                    and X read from VRAM) and a further one sets the overflow flag.
//        Draw        the list in order, each sprite's cells left to right (top to
//                    bottom then left to right in VRAM, flips reversing the order and
//                    the pixels); the first opaque pixel at an x keeps it, and a later
//                    opaque one there sets the collision flag (on-screen pixels only).
//        Masking     a sprite at X = 0 hides the rest of the line's list once a sprite
//                    at another X came before it on the line, or if the line before
//                    reached the dot limit.
//        Dot limit   each sprite in the list, drawn or not, adds its width to the
//                    line's count; the one that reaches 40 cells (H40) / 32 (H32) is
//                    cut to fit and ends the line.
//
//      Output: each pixel is composed as it is shown: sprite high, A high, B high,
//      sprite low, A low, B low, then the backdrop (register 7), colour 0
//      transparent; register 0 bit 5 blanks the leftmost 8 pixels to the backdrop
//      (taken at the V step), and a disabled display (register 1 bit 6) shows the
//      backdrop. CRAM, the backdrop register and the display bit are read then, so a
//      write to them shows from the next pixel: software turns the display on from an
//      H-interrupt just before the first line it wants. With
//      shadow/highlight (register 12 bit 3): the planes and backdrop are shadowed
//      unless A or B has its priority bit there (even on a transparent pixel); a sprite
//      pixel that shows in colour 63 shadows the pixel under it and in colour 62
//      highlights it (shadowed to normal, normal to highlighted), colour 14 of palettes
//      0-2 is normal, and any other is normal when high priority or over an
//      unshadowed pixel, else shadowed. o_r/o_g/o_b give c (shadow), 2c (normal) or
//      c + 7 (highlight) for CRAM value c while o_de; 0 elsewhere. o_bd is high with them
//      when no plane or sprite shows (the colour is the backdrop's), and outside o_de.
//
//      Not yet: a register write stopping a fill or copy; Mode 4, PAL and V30, 128 KiB VRAM, the extra line of an interlaced
//      field and interlace mode 2's double-height tiles (drawn as normal), the debug
//      register, the FIFO's bits in reads (they read 0), the palette-select bit
//      (register 0 bit 2), a change of H32/H40 between the V step and the line, and
//      sprite pixels off the screen's edges in the collision flag.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_vdp
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // 68000 port (md_cpu_map's device handshake)
    //------------------------------------------//---------------------------------------
    input  wire           i_sel,                // A cycle in the VDP region (level)
    input  wire           i_rd_wr_n,            // R/W of that cycle
    input  wire           i_rd,                 // Read pulse (one MCLK)
    input  wire           i_wr,                 // Write pulse (one MCLK)
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [ 4:1]   i_adr,                // A4-A1 (A1: the word within a port)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire  [ 1:0]   i_be,                 // Byte enables {even, odd}
    input  wire  [15:0]   i_dat,                // Write data
    output logic [15:0]   o_dat,                // Read data
    output logic          o_ready,              // The cycle can finish
    //------------------------------------------//---------------------------------------
    // 68000 bus master (DMA)                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_ce_68k,             // 68000 bus-state enable
    output logic          o_br_n,               // /BR
    input  wire           i_hold_ok,            // The 68000 will start no new cycle
    input  wire           i_granted,            // The bus is free for the VDP to take
    output logic          o_bgack_n,            // /BGACK
    output logic          o_dma_own,            // The VDP has the bus
    output logic          o_dma_rd,             // A DMA read (level)
    output logic [23:1]   o_dma_adr,            // Its address
    input  wire           i_dma_ready,          // Its word is ready
    input  wire  [15:0]   i_dma_dat,            // Its word
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vint,               // V-interrupt request (pulse)
    output logic          o_hint,               // H-interrupt request (pulse)
    output logic [ 2:0]   o_ie,                 // Enables {IE2 ext, IE1 H, IE0 V}
    input  wire           i_vint_pend,          // md_irq's V flag (status F)
    input  wire           i_hl,                 // HV latch strobe (TH interrupt)
    output logic          o_z80_int_n,          // Z80 /INT
    //------------------------------------------//---------------------------------------
    // PSG                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_psg_wr,             // Write pulse
    output logic [ 7:0]   o_psg_dat,            // Write data
    //------------------------------------------//---------------------------------------
    // Video timing                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // Pixel clock enable
    output logic          o_hsync_n,            // Horizontal sync
    output logic          o_vsync_n,            // Vertical sync
    output logic          o_de,                 // Picture area (lines 0-223, the width)
    output logic          o_h40,                // Line mode: 1 H40, 0 H32
    output logic [ 3:0]   o_r,                  // Pixel colour, valid while o_de
    output logic [ 3:0]   o_g,
    output logic [ 3:0]   o_b,
    output logic          o_bd,                 // The colour is the backdrop's
    //------------------------------------------//---------------------------------------
    // Bench visibility                         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 8:0]   o_hcnt,               // H counter
    output logic [ 8:0]   o_vcnt,               // V counter
    output logic          o_slot,               // An access slot (one MCLK)
    output logic          o_slot_ext            // An external access slot (one MCLK)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [8:0] H32_LAST  = 9'h127;  // H32 jumps from here...
    localparam logic [8:0] H32_JUMP  = 9'h1D2;  // ...to here
    localparam logic [8:0] H40_LAST  = 9'h16C;
    localparam logic [8:0] H40_JUMP  = 9'h1C9;
    localparam logic [8:0] V_LAST    = 9'h0EA;  // NTSC V28 jumps from here...
    localparam logic [8:0] V_JUMP    = 9'h1E5;  // ...to here
    localparam logic [8:0] V_VBLANK  = 9'h0E0;  // First blanked line
    localparam logic [8:0] V_VB_END  = 9'h1FF;  // V-blank ends when V reaches it
    localparam logic [8:0] H_VINT    = 9'h002;  // V-interrupt point
    localparam logic [3:0] FIFO_N    = 4'd4;
    localparam logic [3:0] DMA_RD_MCLK = 4'd8;  // Shortest DMA read
    localparam logic [3:0] C_VRAM_W  = 4'b0001;
    localparam logic [3:0] C_CRAM_W  = 4'b0011;
    localparam logic [3:0] C_VSRAM_W = 4'b0101;
    localparam logic [3:0] C_VRAM_R  = 4'b0000;
    localparam logic [3:0] C_CRAM_R  = 4'b1000;
    localparam logic [3:0] C_VSRAM_R = 4'b0100;
    localparam logic [3:0] C_VRAM_R8 = 4'b1100;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registers
    logic [7:0]   r_reg [0:23];                 // VDP registers 0-23
    /* verilator lint_off UNUSEDSIGNAL */
    logic [5:0]   r_code;                       // CD5-CD0 (CD5 acts as it is written)
    /* verilator lint_on UNUSEDSIGNAL */
    logic [16:0]  r_addr;                       // A16-A0
    logic         r_pend;                       // First command word pending
    // Raster
    logic [3:0]   r_pdiv;                       // MCLK within the pixel
    logic [8:0]   r_h, r_v;                     // H and V counters
    logic         r_h40;                        // Line mode in effect
    logic         r_hb, r_vb, r_odd;            // Status flags
    logic         r_zint;                       // Z80 /INT asserted
    logic [7:0]   r_hcnt;                       // H-interrupt counter
    logic [15:0]  r_hv_latch;                   // Latched HV counter
    logic         c_pdiv10;                     // This pixel takes 10 MCLK
    logic         c_pix;                        // Pixel clock enable
    logic [8:0]   c_h_next, c_v_next;           // Counters after this pixel
    logic         c_vstep;                      // V steps at this pixel
    logic         c_active;                     // An active line (for slots)
    logic         c_slot, c_ext;                // Slot strobe, external
    logic         c_refresh;                    // The slot is a refresh slot
    logic         r_refresh_q;                  // The last slot was
    logic [7:0]   c_vrep;                       // V counter as the HV port shows it
    logic [15:0]  c_hv;                         // Live HV counter
    logic         c_interlace, c_im2;           // Interlace modes
    // FIFO
    logic [3:0]   f_code [0:3];
    logic [16:0]  f_adr  [0:3];
    logic [15:0]  f_dat  [0:3];
    logic [1:0]   r_fwp, r_frp;                 // Write and read pointers
    logic [3:0]   r_fcnt;                       // Entries
    logic         r_fhalf;                      // First slot of a VRAM word done
    logic         c_full, c_empty;
    logic         c_push, c_pop;                // FIFO push and pop this MCLK
    logic [15:0]  c_push_dat;
    logic         c_two;                        // The entry takes two slots
    logic         c_use;                        // A slot for the FIFO, DMA or prefetch
    // DMA
    typedef enum logic [2:0] {D_NONE, D_BUS, D_ARM, D_FILL, D_COPY} dma_t;
    typedef enum logic [2:0] {V_IDLE, V_REQ, V_GAP, V_RD, V_HAVE, V_REL} vbus_t;
    dma_t         r_dma;                        // What is running
    vbus_t        r_vbus;                       // Bus master state
    logic [3:0]   r_vcnt;                       // MCLK of the read
    logic [15:0]  r_vdat;                       // The word read
    logic         c_dpush;                      // ...goes into the FIFO
    logic         c_trig;                       // This write starts a bus transfer
    logic         r_trig_hold;                  // ...and is held until /BG
    logic         c_fill, c_copy_rd, c_copy_wr; // A fill or copy access this slot
    logic         c_step;                       // A DMA unit is done
    logic         c_last;                       // ...the last one
    logic         r_cphase;                     // Copy: the byte is read, write it
    logic         r_copy_q;                     // Copy: the byte arrives next MCLK
    logic [7:0]   r_copy_dat;
    logic [15:0]  c_fill_word;                  // Fill data for CRAM and VSRAM
    logic [7:0]   c_fill_byte;                  // Fill data for VRAM
    // Read prefetch
    logic         r_rd_req;                     // A prefetch is wanted
    logic [15:0]  r_rbuf;                       // Prefetched word
    logic         r_rbuf_ok;                    // r_rbuf holds the next read
    logic         r_fetch_q;                    // VRAM read data arrives next MCLK
    logic [3:0]   r_fetch_code;                 // Code of that read
    logic         r_fetch_a0;                   // A0 of that read
    logic         c_fetch;                      // Prefetch in this slot
    // 68000 cycle
    logic         r_done;                       // The current cycle has been served
    logic         r_wr_pend;                    // A data write waits for FIFO room
    logic [15:0]  r_wp_dat;                     // Its data
    logic         r_rd_pend;                    // A data read waits for the prefetch
    logic [15:0]  r_rdat;                       // Data-port read result
    logic [15:0]  c_wd;                         // Write data, a byte on both halves
    logic         c_p_data, c_p_ctrl, c_p_hv, c_p_psg;
    logic         c_rd_code;                    // r_code is a read code
    logic [15:0]  c_status;
    // Memories
    logic [15:1]  c_vram_adr;
    logic         c_vram_we;
    logic [1:0]   c_vram_be;                    // {even (D15-D8), odd} bytes
    logic [15:0]  c_vram_wdat, w_vram_rdat;
    logic         c_cram_we, c_vsram_we;
    logic [5:0]   c_cv_idx;                     // CRAM or VSRAM entry
    /* verilator lint_off UNUSEDSIGNAL */
    logic [15:0]  c_cv_dat;                     // Its data (the formats leave bits out)
    /* verilator lint_on UNUSEDSIGNAL */
    logic [8:0]   r_cram  [0:63];
    logic [10:0]  r_vsram [0:39];
    logic [3:0]   c_pop_code;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [16:0]  c_pop_adr;                    // A16: 128 KiB VRAM, not modelled
    /* verilator lint_on UNUSEDSIGNAL */
    logic [15:0]  c_pop_dat;
    // Renderer: the line's state, snapshotted at the V step to it
    logic         s_lcb, s_h40, s_vscr, s_wrigt, s_wdown;
    logic [2:0]   s_nta, s_ntb;                 // Plane A and B tables (8 KiB units)
    logic [4:0]   s_ntw;                        // Window table (2 KiB units)
    logic [5:0]   s_hsb;                        // H scroll table (1 KiB units)
    logic [1:0]   s_hscr, s_hsz, s_vsz;         // H scroll mode; plane size
    logic [4:0]   s_whp, s_wvp;                 // Window position
    logic [9:0]   s_vsram [0:39];               // V scroll (bit 10 is not used)
    // Renderer: the tile engine
    typedef enum logic [4:0] {R_IDLE, R_HSA, R_HSB, R_HSW, R_NT, R_P0, R_P1, R_P2,
                              R_PIX, R_SNEXT, R_SP0, R_SP1, R_SP2, R_SPIX, R_PC, R_PA,
                              R_PX, R_PX2} rstate_t;
    rstate_t      r_rs;
    logic         c_rstart;                     // Start drawing line c_v_next
    logic [7:0]   r_ry;                         // The line being drawn
    logic signed [5:0] r_col;                   // 16-pixel column, -1 to 19
    logic [2:0]   r_job;                        // B0, B1, A0, A1, W0, W1
    logic [9:0]   r_hsa, r_hsb;                 // H scroll values
    logic [15:0]  r_ent, r_p0, r_p1;            // Name entry; pattern row
    logic [2:0]   r_pix;                        // Pixel of the tile
    logic signed [10:0] r_xs;                   // Screen x of the tile's pixel 0
    logic [2:0]   r_prow;                       // Pattern row before a flip
    logic         r_jwa;                        // The tile goes to the A buffer
    logic         r_jmask;                      // Its pixels skip the window (plane A)
    logic [15:1]  c_badr;
    logic [15:0]  w_brdat;
    logic         c_lfw;                        // The whole line is window
    logic [4:0]   c_ncol;                       // 16 (H32) or 20 (H40) columns
    logic         c_skip;                       // The job draws nothing
    /* verilator lint_off UNUSEDSIGNAL */
    logic [15:0]  c_jadr;                       // The job's name entry (bytes; A0 is 0)
    /* verilator lint_on UNUSEDSIGNAL */
    logic signed [10:0] c_jxs;
    logic [2:0]   c_jrow;
    logic [6:0]   r_lba [0:319];                // Line buffers: {priority, palette,
    logic [6:0]   r_lbb [0:319];                //  colour}; A holds the window too
    logic         c_lb_we;                      // A pixel write this MCLK
    logic         c_lb_a;                       // ...to the A buffer
    logic [8:0]   c_lb_x;                       // ...at this x
    logic [6:0]   c_lb_dat;
    logic [11:0]  r_rgb;                        // Output colour {R, G, B}
    logic         r_bd;                         // It is the backdrop's
    // Sprites (Gate 6)
    logic         s_ste;                        // Shadow/highlight (register 12 bit 3)
    logic [6:0]   s_sat;                        // Sprite table (register 5)
    logic [8:0]   r_cy  [0:79];                 // SAT cache: Y of each entry
    logic [10:0]  r_csl [0:79];                 //  and {size (4), link (7)}
    logic [15:0]  l_attr [0:19];                // The line's sprite list: name entry,
    logic [8:0]   l_x    [0:19];                //  X,
    logic [4:0]   l_yoff [0:19];                //  line within the sprite,
    logic [3:0]   l_size [0:19];                //  size
    logic [4:0]   r_lcount;                     // Sprites in the list
    logic         r_do_parse;                   // Parse the next line after the planes
    logic [7:0]   r_pt;                         // The line being parsed for
    logic [6:0]   r_plink, r_piter;             // Parse: entry, entries left
    logic [4:0]   r_pcount;                     // Parse: sprites found
    logic [4:0]   r_pyoff;
    logic [3:0]   r_psize;
    logic [15:0]  r_pattr;
    logic         c_pvis, c_pstop;              // Parse: the entry is on the line; last
    logic [6:0]   c_pnext;
    logic [4:0]   c_pyoff;
    logic [3:0]   c_psize;
    logic [4:0]   c_pmax;                       // 16 (H32) or 20 (H40) a line
    logic [4:0]   r_si;                         // Draw: list entry
    logic [5:0]   r_scells;                     // Draw: cells counted on the line
    logic         r_ovr, r_masked, r_carry;     // Masking state; dot limit last line
    logic signed [10:0] r_sx;                   // The sprite's screen x
    logic [15:0]  r_sattr;
    logic [4:0]   r_syoff;
    logic [2:0]   r_swc, r_shc;                 // Width and height in cells
    logic [2:0]   r_sncell, r_sc;               // Cells to draw; this cell
    logic         r_slim;                       // The sprite reaches the dot limit
    logic         c_s_ovr, c_s_msk, c_s_vis, c_s_lim;
    logic [5:0]   c_s_cells;
    logic [2:0]   c_s_wc, c_s_hc, c_s_ncell;
    logic signed [10:0] c_s_x;
    logic [14:0]  c_s_padr;                     // Pattern row of this cell (words)
    logic [6:0]   r_lbs [0:319];                // Sprite line buffer
    logic [319:0] r_socc;                       // ...pixels taken this line
    logic         c_sp_we, c_sp_col;            // A sprite pixel lands; on a taken one
    logic [8:0]   c_sp_x;
    logic [6:0]   c_sp_dat;
    logic         r_sovr, r_scol;               // Status: sprite overflow, collision
    logic [1:0]   r_sflag_rd;                   // Both as a status read found them
    logic         r_sflag_hold;                 // ...shown until that cycle ends

    //-----------------------------------------------------------------------------------
    // Raster
    //-----------------------------------------------------------------------------------
    assign c_pdiv10  = !r_h40 || ((r_h >= 9'h1CA) && (r_h <= 9'h1E7));
    assign c_pix     = (r_pdiv == (c_pdiv10 ? 4'd9 : 4'd7));

    always_comb begin : H_NEXT
        if (!r_h40 && (r_h == H32_LAST))     c_h_next = H32_JUMP;
        else if (r_h40 && (r_h == H40_LAST)) c_h_next = H40_JUMP;
        else                                 c_h_next = r_h + 9'd1;
    end : H_NEXT

    assign c_vstep  = c_pix && (c_h_next == (r_h40 ? 9'h14A : 9'h10A));
    assign c_v_next = (r_v == V_LAST) ? V_JUMP : r_v + 9'd1;

    // Slots: at a pixel that lands on an odd H.
    assign c_active = r_reg[1][6] && (r_v < V_VBLANK);
    assign c_slot   = c_pix && c_h_next[0];

    always_comb begin : SLOT_TYPE
        logic       in_cells;               // Within the display width
        logic       free;                   // The free slot of a 2-cell group
        in_cells  = c_h_next < (r_h40 ? 9'h140 : 9'h100);
        free      = in_cells && (c_h_next[3:0] == 4'h5);
        c_refresh = !c_active && ((free && (c_h_next[5:4] == 2'b11)) ||
                                  (c_h_next == (r_h40 ? 9'h1D1 : 9'h1DF)));
        if (!c_active)
            c_ext = !c_refresh;
        else if (free)
            c_ext = (c_h_next[5:4] != 2'b11);
        else if (r_h40)
            c_ext = (c_h_next == 9'h143) || (c_h_next == 9'h145) || (c_h_next == 9'h1D1);
        else
            c_ext = (c_h_next == 9'h103) || (c_h_next == 9'h105) || (c_h_next == 9'h121) ||
                    (c_h_next == 9'h1E7);
    end : SLOT_TYPE

    assign c_interlace = r_reg[12][1];
    assign c_im2       = r_reg[12][2] && r_reg[12][1];
    always_comb begin : V_REPORT
        if (c_im2)            c_vrep = {r_v[6:0], r_odd};
        else if (c_interlace) c_vrep = {r_v[7:1], r_v[8]};
        else                  c_vrep = r_v[7:0];
    end : V_REPORT
    assign c_hv = {c_vrep, r_h[8:1]};

    always_ff @(posedge i_clk) begin : RASTER
        if (!i_rst_n) begin
            r_pdiv <= 4'd0;
            r_h    <= 9'd0;
            r_v    <= 9'd0;
            r_h40  <= 1'b0;
            r_hb   <= 1'b0;
            r_vb   <= 1'b0;
            r_odd  <= 1'b0;
            r_zint <= 1'b0;
            r_hcnt <= 8'd0;
        end
        else begin
            r_pdiv <= c_pix ? 4'd0 : r_pdiv + 4'd1;
            if (c_pix) begin
                r_h <= c_h_next;
                if (c_h_next == 9'h000) r_h40 <= r_reg[12][0];
                if (c_h_next == (r_h40 ? 9'h166 : 9'h126)) r_hb <= 1'b1;
                if (c_h_next == (r_h40 ? 9'h00C : 9'h00A)) r_hb <= 1'b0;
                if (c_h_next == H_VINT) begin
                    if (r_v == V_VBLANK)        r_zint <= 1'b1;
                    if (r_v == V_VBLANK + 9'd1) r_zint <= 1'b0;
                end
            end
            if (c_vstep) begin
                r_v <= c_v_next;
                if (c_v_next == V_VBLANK) r_vb <= 1'b1;
                if (c_v_next == V_VB_END) r_vb <= 1'b0;
                if (c_v_next == 9'h000)   r_odd <= c_interlace && !r_odd;
                if (r_v <= V_VBLANK)
                    r_hcnt <= (r_hcnt == 8'd0) ? r_reg[10] : r_hcnt - 8'd1;
                else
                    r_hcnt <= r_reg[10];
            end
        end
    end : RASTER

    assign o_vint      = c_pix && (c_h_next == H_VINT) && (r_v == V_VBLANK);
    assign o_hint      = c_vstep && (r_v <= V_VBLANK) && (r_hcnt == 8'd0);
    assign o_ie        = {r_reg[11][3], r_reg[0][4], r_reg[1][5]};
    assign o_z80_int_n = !r_zint;
    assign o_pix_ce    = c_pix;
    assign o_hsync_n   = r_h40 ? !((r_h >= 9'h1CA) && (r_h <= 9'h1E9))
                               : !((r_h >= 9'h1D9) && (r_h <= 9'h1F2));
    assign o_vsync_n   = !((r_v >= 9'h1E5) && (r_v <= 9'h1E7));
    assign o_de        = (r_v < V_VBLANK) && (r_h < (r_h40 ? 9'h140 : 9'h100));
    assign o_h40       = r_h40;
    assign o_hcnt      = r_h;
    assign o_vcnt      = r_v;
    assign o_slot      = c_slot;
    assign o_slot_ext  = c_slot && c_ext;

    //-----------------------------------------------------------------------------------
    // 68000 port decode
    //-----------------------------------------------------------------------------------
    assign c_p_data  = (i_adr[4:2] == 3'b000);
    assign c_p_ctrl  = (i_adr[4:2] == 3'b001);
    assign c_p_hv    = (i_adr[4:3] == 2'b01);
    assign c_p_psg   = (i_adr[4:3] == 2'b10);
    assign c_wd      = (i_be == 2'b10) ? {i_dat[15:8], i_dat[15:8]} :
                       (i_be == 2'b01) ? {i_dat[7:0],  i_dat[7:0] } : i_dat;
    function automatic logic is_read(input logic [3:0] code);
        return (code == C_VRAM_R) || (code == C_CRAM_R) || (code == C_VSRAM_R) ||
               (code == C_VRAM_R8);
    endfunction
    assign c_rd_code = is_read(r_code[3:0]);
    assign c_full    = (r_fcnt == FIFO_N);
    assign c_empty   = (r_fcnt == 4'd0);
    assign c_status  = {6'b001101, c_empty, c_full, i_vint_pend,
                        r_sflag_hold ? r_sflag_rd : {r_sovr, r_scol}, r_odd,
                        r_vb || !r_reg[1][6], r_hb, (r_dma != D_NONE), 1'b0};

    // The write that starts a 68000-bus transfer: a second command word with CD5, M1 set
    // and register 23 bit 7 clear.
    assign c_trig = i_sel && !i_rd_wr_n && c_p_ctrl && r_pend && c_wd[7] && r_reg[1][4] &&
                    !r_reg[23][7];

    always_comb begin : READY
        if (i_sel && c_p_ctrl)
            o_ready = !c_trig && !r_trig_hold;
        else if (!i_sel || !c_p_data)
            o_ready = 1'b1;
        else if (!i_rd_wr_n)
            o_ready = r_done || (!r_wr_pend && !c_full);
        else
            o_ready = r_done;
    end : READY

    always_comb begin : READ_MUX
        if (c_p_data)      o_dat = r_rdat;
        else if (c_p_ctrl) o_dat = c_status;
        else if (c_p_hv)   o_dat = r_reg[0][1] ? r_hv_latch : c_hv;
        else               o_dat = 16'hFFFF;
    end : READ_MUX

    assign o_psg_wr  = i_wr && i_sel && c_p_psg && i_be[0];
    assign o_psg_dat = i_dat[7:0];

    //-----------------------------------------------------------------------------------
    // FIFO and memories
    //-----------------------------------------------------------------------------------
    // A data write pushes at its strobe when there is room, or later from r_wr_pend; a
    // DMA word as soon as there is room (the 68000 is off the bus then).
    assign c_dpush    = (r_vbus == V_HAVE) && !c_full;
    assign c_push     = (i_wr && i_sel && c_p_data && !c_full && !r_wr_pend) ||
                        (r_wr_pend && !c_full) || c_dpush;
    assign c_push_dat = c_dpush ? r_vdat : (r_wr_pend ? r_wp_dat : c_wd);
    assign c_pop_code = f_code[r_frp];
    assign c_pop_adr  = f_adr[r_frp];
    assign c_pop_dat  = f_dat[r_frp];
    assign c_two      = (c_pop_code[2:1] == 2'b00);
    // A 68000-bus transfer to CRAM or VSRAM loses the slot after a refresh slot.
    assign c_use      = c_slot && c_ext && !(r_refresh_q && (r_dma == D_BUS) && !c_two);
    // A FIFO entry is served first, then a fill or copy, then the prefetch. An entry that
    // takes two slots pops at its second.
    assign c_pop      = c_use && !c_empty && (!c_two || r_fhalf);
    assign c_fill     = c_use && c_empty && (r_dma == D_FILL);
    assign c_copy_rd  = c_use && c_empty && (r_dma == D_COPY) && !r_cphase;
    assign c_copy_wr  = c_use && c_empty && (r_dma == D_COPY) &&  r_cphase;
    assign c_fetch    = c_use && c_empty && r_rd_req && (r_dma != D_FILL) && (r_dma != D_COPY);
    assign c_step     = c_dpush || c_fill || c_copy_wr;
    assign c_last     = ({r_reg[20], r_reg[19]} == 16'd1);
    assign c_fill_byte = f_dat[r_fwp - 2'd1][15:8];
    assign c_fill_word = f_dat[r_fwp];

    // A fill or copy byte goes to the address with A0 inverted: the odd byte (D7-D0) for
    // an even address.
    always_comb begin : VRAM_PORT
        c_vram_we   = c_pop && (c_pop_code == C_VRAM_W);
        c_vram_adr  = r_addr[15:1];
        c_vram_be   = 2'b11;
        c_vram_wdat = c_pop_adr[0] ? {c_pop_dat[7:0], c_pop_dat[15:8]} : c_pop_dat;
        if (c_vram_we)
            c_vram_adr = c_pop_adr[15:1];
        else if (c_fill || c_copy_wr) begin
            c_vram_we   = c_fill ? (r_code[3:0] == C_VRAM_W) : r_code[4];
            c_vram_be   = r_addr[0] ? 2'b10 : 2'b01;
            c_vram_wdat = c_fill ? {2{c_fill_byte}} : {2{r_copy_dat}};
        end
        else if (c_copy_rd)
            c_vram_adr = {r_reg[22], r_reg[21][7:1]};
    end : VRAM_PORT

    always_comb begin : CRAM_VSRAM_PORT
        c_cv_idx   = c_fill ? r_addr[6:1] : c_pop_adr[6:1];
        c_cram_we  = (c_pop && (c_pop_code == C_CRAM_W)) || (c_fill && (r_code[3:0] == C_CRAM_W));
        c_vsram_we = ((c_pop && (c_pop_code == C_VSRAM_W)) ||
                      (c_fill && (r_code[3:0] == C_VSRAM_W))) && (c_cv_idx < 6'd40);
        c_cv_dat   = c_fill ? c_fill_word : c_pop_dat;
    end : CRAM_VSRAM_PORT

    // VRAM: 32K words. Port A the ports; port B the renderer's.
    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 16                ), // Words
        .N                  ( 32768             ), // 64 KiB
        .A                  ( 15                ), // A15-A1
        .REGISTERED         ( 1'b1              ), // Block-RAM read
        .IMPLEMENTATION     ( "RTL"             )) // Inferred
    u_vram                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A: ports                           // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [I][1]  Master clock
        .i_arst_n           ( 1'b1              ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_aadr             ( c_vram_adr        ), // [I][15] Word address
        .i_aena             ( 1'b1              ), // [I][1]  Always enabled
        .i_awena            ( c_vram_we         ), // [I][1]  Write
        .i_awstrb           ( c_vram_be         ), // [I][2]  Words, or DMA bytes
        .i_awdat            ( c_vram_wdat       ), // [I][16] Write data
        .o_ardat            ( w_vram_rdat       ), // [O][16] Read data
        //-----------------------------------------//------------------------------------
        // Port B: renderer                        //
        //-----------------------------------------//------------------------------------
        .i_bclk             ( i_clk             ), // [I][1]  Master clock
        .i_brst_n           ( 1'b1              ), // [I][1]  Unused
        .i_badr             ( c_badr            ), // [I][15] Renderer word address
        .i_bena             ( 1'b1              ), // [I][1]  Always enabled
        .i_bwena            ( 1'b0              ), // [I][1]  Read only
        .i_bwstrb           ( 2'b00             ), // [I][2]  Unused
        .i_bwdat            ( 16'h0000          ), // [I][16] Unused
        .o_brdat            ( w_brdat           )); // [O][16] Read data, a cycle later

    always_ff @(posedge i_clk) begin : FIFO
        if (!i_rst_n) begin
            r_fwp   <= 2'd0;
            r_frp   <= 2'd0;
            r_fcnt  <= 4'd0;
            r_fhalf <= 1'b0;
        end
        else begin
            if (c_push) begin
                f_code[r_fwp] <= r_code[3:0];
                f_adr[r_fwp]  <= r_addr;
                f_dat[r_fwp]  <= c_push_dat;
                r_fwp         <= r_fwp + 2'd1;
            end
            if (c_use && !c_empty && c_two && !r_fhalf)
                r_fhalf <= 1'b1;
            if (c_pop) begin
                r_frp   <= r_frp + 2'd1;
                r_fhalf <= 1'b0;
            end
            if (c_cram_we)
                r_cram[c_cv_idx] <= {c_cv_dat[11:9], c_cv_dat[7:5], c_cv_dat[3:1]};
            if (c_vsram_we)
                r_vsram[c_cv_idx] <= c_cv_dat[10:0];
            r_fcnt <= r_fcnt + {3'd0, c_push} - {3'd0, c_pop};
        end
    end : FIFO

    //-----------------------------------------------------------------------------------
    // DMA: the 68000 bus master. It reads only while the FIFO has room for the word, so
    // the reads keep to the rate the slots drain it at.
    //-----------------------------------------------------------------------------------
    assign o_br_n    = (r_vbus != V_REQ);
    assign o_dma_own = (r_vbus != V_IDLE) && (r_vbus != V_REQ);
    assign o_bgack_n = !o_dma_own;
    assign o_dma_rd  = (r_vbus == V_RD);
    assign o_dma_adr = {r_reg[23][6:0], r_reg[22], r_reg[21]};

    always_ff @(posedge i_clk) begin : DMA_BUS
        if (!i_rst_n) begin
            r_vbus <= V_IDLE;
            r_vcnt <= 4'd0;
            r_vdat <= 16'h0000;
        end
        else
            case (r_vbus)
                V_IDLE: if (r_dma == D_BUS) r_vbus <= V_REQ;
                V_REQ:  if (i_ce_68k && i_granted) r_vbus <= V_GAP;
                V_GAP:  begin
                            r_vcnt <= 4'd1;
                            r_vbus <= V_RD;
                        end
                V_RD:   if (r_vcnt != DMA_RD_MCLK)
                            r_vcnt <= r_vcnt + 4'd1;
                        else if (i_dma_ready) begin
                            r_vdat <= i_dma_dat;
                            r_vbus <= V_HAVE;
                        end
                V_HAVE: if (!c_full) r_vbus <= c_last ? V_REL : V_GAP;
                V_REL:  if (i_ce_68k) r_vbus <= V_IDLE;
                default: r_vbus <= V_IDLE;
            endcase
    end : DMA_BUS

    //-----------------------------------------------------------------------------------
    // Registers, command words, prefetch and the 68000 cycle
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PORTS
        logic [15:0] fetched;
        if (!i_rst_n) begin
            for (int i = 0; i < 24; i++) r_reg[i] <= 8'h00;
            r_code       <= 6'd0;
            r_addr       <= 17'd0;
            r_pend       <= 1'b0;
            r_rd_req     <= 1'b0;
            r_rbuf       <= 16'h0000;
            r_rbuf_ok    <= 1'b0;
            r_fetch_q    <= 1'b0;
            r_fetch_code <= 4'd0;
            r_fetch_a0   <= 1'b0;
            r_done       <= 1'b0;
            r_wr_pend    <= 1'b0;
            r_wp_dat     <= 16'h0000;
            r_rd_pend    <= 1'b0;
            r_rdat       <= 16'h0000;
            r_hv_latch   <= 16'h0000;
            r_dma        <= D_NONE;
            r_trig_hold  <= 1'b0;
            r_cphase     <= 1'b0;
            r_copy_q     <= 1'b0;
            r_copy_dat   <= 8'h00;
            r_refresh_q  <= 1'b0;
        end
        else begin
            // The cycle's flags last until the 68000 releases the region.
            if (!i_sel) r_done <= 1'b0;

            if (c_slot) r_refresh_q <= c_refresh;

            // DMA: each unit moves the length and source registers; a copy's byte is
            // read in one slot and written in the next. The first data write after a
            // fill command starts the fill. A command or register write below overrides.
            if (c_step) begin
                {r_reg[20], r_reg[19]} <= {r_reg[20], r_reg[19]} - 16'd1;
                {r_reg[22], r_reg[21]} <= {r_reg[22], r_reg[21]} + 16'd1;
                if (c_last) r_dma <= D_NONE;
            end
            if (c_push && (r_dma == D_ARM)) r_dma <= D_FILL;
            r_copy_q <= c_copy_rd;
            if (c_copy_rd) r_cphase <= 1'b1;
            if (c_copy_wr) r_cphase <= 1'b0;
            if (r_copy_q)  r_copy_dat <= r_reg[21][0] ? w_vram_rdat[15:8] : w_vram_rdat[7:0];
            if (!i_sel || i_hold_ok) r_trig_hold <= 1'b0;

            // The address steps once for each push, and for each prefetch or fill or
            // copy unit (a push can come in the same MCLK as one of those); a command
            // word below overrides it.
            case ({c_push, c_fetch || c_fill || c_copy_wr})
                2'b11:        r_addr <= r_addr + {8'd0, r_reg[15], 1'b0};
                2'b10, 2'b01: r_addr <= r_addr + {9'd0, r_reg[15]};
                default:      ;
            endcase

            // HV latch.
            if (i_hl && r_reg[0][1]) r_hv_latch <= c_hv;

            // Prefetch: CRAM and VSRAM answer at once; VRAM one MCLK later.
            r_fetch_q <= 1'b0;
            if (c_fetch) begin
                r_rd_req     <= 1'b0;
                r_fetch_code <= r_code[3:0];
                r_fetch_a0   <= r_addr[0];
                case (r_code[3:0])
                    C_CRAM_R: begin
                        r_rbuf    <= {4'd0, r_cram[r_addr[6:1]][8:6], 1'b0,
                                      r_cram[r_addr[6:1]][5:3], 1'b0,
                                      r_cram[r_addr[6:1]][2:0], 1'b0};
                        r_rbuf_ok <= 1'b1;
                    end
                    C_VSRAM_R: begin
                        r_rbuf    <= (r_addr[6:1] < 6'd40) ? {5'd0, r_vsram[r_addr[6:1]]} : 16'h0000;
                        r_rbuf_ok <= 1'b1;
                    end
                    default:   r_fetch_q <= 1'b1;
                endcase
            end
            if (r_fetch_q) begin
                fetched = w_vram_rdat;
                if (r_fetch_code == C_VRAM_R8)
                    fetched = {8'h00, r_fetch_a0 ? w_vram_rdat[15:8] : w_vram_rdat[7:0]};
                r_rbuf    <= fetched;
                r_rbuf_ok <= 1'b1;
            end

            // A data read waiting for the prefetch takes it as it lands.
            if (r_rd_pend && r_rbuf_ok) begin
                r_rdat    <= r_rbuf;
                r_rbuf_ok <= 1'b0;
                r_rd_req  <= 1'b1;
                r_rd_pend <= 1'b0;
                r_done    <= 1'b1;
            end

            // A data write waiting for room.
            if (r_wr_pend && !c_full) begin
                r_wr_pend <= 1'b0;
                r_done    <= 1'b1;
            end

            if (i_sel && i_wr) begin
                if (c_p_data) begin
                    r_pend <= 1'b0;
                    if (!c_full)
                        r_done <= 1'b1;
                    else begin
                        r_wr_pend <= 1'b1;
                        r_wp_dat  <= c_wd;
                    end
                end
                else if (c_p_ctrl) begin
                    if (!r_pend) begin
                        r_addr[13:0] <= c_wd[13:0];
                        r_code[1:0]  <= c_wd[15:14];
                        if (c_wd[15:14] == 2'b10) begin
                            if (c_wd[12:8] < 5'd24) r_reg[c_wd[12:8]] <= c_wd[7:0];
                            if ((c_wd[12:8] == 5'd0) && c_wd[1] && !r_reg[0][1])
                                r_hv_latch <= c_hv;
                        end
                        else
                            r_pend <= 1'b1;
                    end
                    else begin
                        r_pend        <= 1'b0;
                        r_addr[16:14] <= c_wd[2:0];
                        r_code[5:2]   <= c_wd[7:4];
                        r_rbuf_ok     <= 1'b0;
                        r_fetch_q     <= 1'b0;       // Drop a prefetch in flight
                        r_rd_req      <= is_read({c_wd[5:4], r_code[1:0]});
                        if (c_wd[7] && r_reg[1][4]) begin
                            r_rd_req <= 1'b0;
                            r_cphase <= 1'b0;
                            case (r_reg[23][7:6])
                                2'b10:   r_dma <= D_ARM;
                                2'b11:   r_dma <= D_COPY;
                                default: begin
                                    r_dma       <= D_BUS;
                                    r_trig_hold <= 1'b1;
                                end
                            endcase
                        end
                    end
                end
            end

            if (i_sel && i_rd) begin
                if (c_p_data) begin
                    r_pend <= 1'b0;
                    if (!c_rd_code) begin
                        r_rdat <= r_rbuf;           // Undefined on the console
                        r_done <= 1'b1;
                    end
                    else if (r_rbuf_ok) begin
                        r_rdat    <= r_rbuf;
                        r_rbuf_ok <= 1'b0;
                        r_rd_req  <= 1'b1;
                        r_done    <= 1'b1;
                    end
                    else begin
                        r_rd_pend <= 1'b1;
                        r_rd_req  <= 1'b1;      // None pending (out of reset): fetch now
                    end
                end
                else if (c_p_ctrl)
                    r_pend <= 1'b0;
            end
        end
    end : PORTS

    //-----------------------------------------------------------------------------------
    // Renderer: planes A and B and the window. Line y is drawn into the line buffers
    // from the V step to y (H = $10A / $14A, before the line's first pixel at H = $000),
    // from register and VSRAM values taken at that step and from VRAM through port B.
    //-----------------------------------------------------------------------------------
    assign c_rstart = c_vstep && (c_v_next < V_VBLANK);
    assign c_ncol   = s_h40 ? 5'd20 : 5'd16;
    assign c_lfw    = s_wdown ? (r_ry >= {s_wvp, 3'b000}) : (r_ry < {s_wvp, 3'b000});

    // A 16-pixel column is window: the whole line, or left / right of WHP.
    function automatic logic win_col(input logic signed [6:0] c);
        if (c_lfw)        return 1'b1;
        else if (s_wrigt) return c >= $signed({2'b00, s_whp});
        else              return c <  $signed({2'b00, s_whp});
    endfunction

    // The job's name entry, first pixel and pattern row.
    always_comb begin : JOB
        logic        pa;                    // Plane A (else B)
        logic        h;                     // Second tile of the column
        logic [9:0]  hs, vs, vl, rm;
        logic [5:0]  idx, cm;
        logic [3:0]  sht;
        logic        left, bug;
        logic [12:0] rowoff;
        logic [15:0] base;
        pa   = (r_job[2:1] == 2'd1);
        h    = r_job[0];
        hs   = pa ? r_hsa : r_hsb;
        // Plane size: row shift (bytes), column mask (2-cell units), row mask (lines).
        case (s_hsz)
            2'b00:   begin sht = 4'd6; cm = 6'h0F; end
            2'b01:   begin sht = 4'd7; cm = 6'h1F; end
            2'b10:   begin sht = 4'd0; cm = 6'h0F; end
            default: begin sht = 4'd8; cm = 6'h3F; end
        endcase
        case (s_vsz)
            2'b00:   rm = 10'h0FF;
            2'b01:   rm = 10'h1FF;
            2'b10:   rm = 10'h2FF;
            default: rm = 10'h3FF;
        endcase
        // The column left of the plane's first (the screen's, or plane A's after a
        // left window) takes the left-column V scroll; at a window edge it also takes
        // the next column's name entry (the window bug).
        left = (r_col == -6'sd1) ||
               (pa && !s_wrigt && (r_col == $signed({1'b0, s_whp}) - 6'sd1));
        bug  = pa && !s_wrigt && (s_whp != 5'd0) &&
               (r_col == $signed({1'b0, s_whp}) - 6'sd1) && (hs[3:0] != 4'd0);
        if (!s_vscr)  vs = pa ? s_vsram[0] : s_vsram[1];
        else if (left) vs = s_h40 ? (s_vsram[38] & s_vsram[39]) : 10'd0;
        else          vs = s_vsram[{r_col[4:0], !pa}];
        vl     = ({2'b00, r_ry} + vs) & rm;
        idx    = (r_col - $signed(hs[9:4]) + {5'd0, bug}) & cm;
        rowoff = 13'(({6'd0, vl[9:3]} << sht) & 13'h1FC0);
        base   = pa ? {s_nta, 13'd0} : {s_ntb, 13'd0};
        if (r_job[2]) begin                 // Window: not scrolled
            base   = s_h40 ? {s_ntw[4:1], 12'd0} : {s_ntw, 11'd0};
            c_jadr = base + (s_h40 ? {4'd0, r_ry[7:3], 7'd0} : {5'd0, r_ry[7:3], 6'd0})
                          + {9'd0, r_col[4:0], h, 1'b0};
            c_jxs  = 11'(r_col * 16) + (h ? 11'sd8 : 11'sd0);
            c_jrow = r_ry[2:0];
        end
        else begin
            c_jadr = base + {3'd0, rowoff} + {8'd0, idx, 2'b00} + {14'd0, h, 1'b0};
            c_jxs  = 11'(r_col * 16) + $signed({7'd0, hs[3:0]}) + (h ? 11'sd8 : 11'sd0);
            c_jrow = vl[2:0];
        end
        // Window jobs draw only window columns; plane A none on a window line.
        if (r_job[2])       c_skip = (r_col < 0) || !win_col(7'(r_col));
        else if (pa)        c_skip = c_lfw;
        else                c_skip = 1'b0;
    end : JOB

    // Port B: the H scroll words, then a name entry and its two pattern words a tile.
    always_comb begin : PORT_B
        /* verilator lint_off UNUSEDSIGNAL */
        logic [15:0] hsadr;                 // A0 is 0
        /* verilator lint_on UNUSEDSIGNAL */
        logic [7:0]  hm;
        logic [2:0]  prow;
        prow = 3'd0;
        case (s_hscr)
            2'b00:   hm = 8'h00;
            2'b01:   hm = 8'h07;
            2'b10:   hm = 8'hF8;
            default: hm = 8'hFF;
        endcase
        hsadr = {s_hsb, 10'd0} + {6'd0, r_ry & hm, 2'b00};
        case (r_rs)
            R_HSA:   c_badr = hsadr[15:1];
            R_HSB:   c_badr = hsadr[15:1] + 15'd1;
            R_NT:    c_badr = c_jadr[15:1];
            R_P0:    begin
                         prow   = w_brdat[12] ? ~r_prow : r_prow;
                         c_badr = {w_brdat[10:0], prow, 1'b0};
                     end
            R_P1:    begin
                         prow   = r_ent[12] ? ~r_prow : r_prow;
                         c_badr = {r_ent[10:0], prow, 1'b1};
                     end
            R_SP0:   c_badr = c_s_padr;
            R_SP1:   c_badr = c_s_padr | 15'd1;
            R_PA:    c_badr = (s_h40 ? {s_sat[6:1], 9'd0} : {s_sat, 8'd0})
                              + {6'd0, r_plink, 2'b10};
            R_PX:    c_badr = (s_h40 ? {s_sat[6:1], 9'd0} : {s_sat, 8'd0})
                              + {6'd0, r_plink, 2'b11};
            default: c_badr = 15'd0;
        endcase
    end : PORT_B

    // A pixel of the tile: hflip picks it from the other end; colour 0 is drawn too
    // (transparent at the compose). Off-screen pixels, and plane A's in the window,
    // are dropped.
    always_comb begin : PIXEL
        logic [2:0]         s;
        logic [31:0]        pat;
        logic signed [10:0] x;
        s        = r_ent[11] ? ~r_pix : r_pix;
        pat      = {r_p0, r_p1};
        x        = r_xs + $signed({8'd0, r_pix});
        c_lb_x   = x[8:0];
        c_lb_a   = r_jwa;
        c_lb_dat = {r_ent[15:13], pat[5'd31 - {s, 2'b00} -: 4]};
        c_lb_we  = (r_rs == R_PIX) && (x >= 0) && (x < (s_h40 ? 11'sd320 : 11'sd256)) &&
                   !(r_jmask && win_col(7'(x >>> 4)));
    end : PIXEL

    //-----------------------------------------------------------------------------------
    // Sprites: the parse for line t walks the SAT cache's links from entry 0 (at most 80
    // entries in H40, 64 in H32, stopping at link 0 or a link past the last) and keeps
    // the first 20 (16) sprites on line t, reading their name entry and X from VRAM; a
    // further one sets the overflow flag. The draw for line y takes the list in order:
    // a sprite at X = 0 masks the rest of the line once a sprite at another X has come,
    // or after a line that reached the dot limit; every sprite counts its width toward
    // 40 (32) cells, the one that reaches it is cut there and ends the line. The first
    // opaque sprite pixel at an x keeps it; a later one there sets the collision flag.
    //-----------------------------------------------------------------------------------
    assign c_pmax = s_h40 ? 5'd20 : 5'd16;

    always_comb begin : PARSE
        logic [9:0] ln, d;
        ln      = {2'b00, r_pt} + 10'd128;
        d       = ln - {1'b0, r_cy[r_plink]};
        c_psize = r_csl[r_plink][10:7];
        c_pnext = r_csl[r_plink][6:0];
        c_pyoff = d[4:0];
        c_pvis  = (ln >= {1'b0, r_cy[r_plink]}) && (d < {5'd0, c_psize[1:0], 3'b000} + 10'd8);
        c_pstop = (c_pnext == 7'd0) || (c_pnext >= (s_h40 ? 7'd80 : 7'd64)) ||
                  (r_piter == 7'd1);
    end : PARSE

    always_comb begin : SPRITE
        logic [8:0] xr;
        logic [5:0] maxc;
        logic [4:0] v;
        logic [2:0] pc;
        logic [10:0] tile;
        xr        = l_x[r_si];
        maxc      = s_h40 ? 6'd40 : 6'd32;
        c_s_wc    = {1'b0, l_size[r_si][3:2]} + 3'd1;
        c_s_hc    = {1'b0, l_size[r_si][1:0]} + 3'd1;
        c_s_ovr   = (xr != 9'd0) || r_ovr;
        c_s_msk   = r_masked || ((xr == 9'd0) && r_ovr);
        c_s_cells = r_scells + {3'd0, c_s_wc};
        c_s_x     = $signed({2'b00, xr}) - 11'sd128;
        c_s_vis   = ((c_s_x + $signed({5'd0, c_s_wc, 3'b000})) > 0) &&
                    (c_s_x < (s_h40 ? 11'sd320 : 11'sd256)) && !c_s_msk;
        c_s_lim   = (c_s_cells >= maxc);
        c_s_ncell = (c_s_cells > maxc) ? c_s_wc - 3'(c_s_cells - maxc) : c_s_wc;
        // The cell's pattern: columns run top to bottom then left to right.
        v         = r_sattr[12] ? ({r_shc[1:0] - 2'd1, 3'b111} - r_syoff) : r_syoff;
        pc        = r_sattr[11] ? (r_swc - 3'd1 - r_sc) : r_sc;
        tile      = r_sattr[10:0] + 11'(pc * r_shc) + {9'd0, v[4:3]};
        c_s_padr  = {tile, v[2:0], 1'b0};
    end : SPRITE

    always_comb begin : SPRITE_PIXEL
        logic [2:0]         sp;
        logic [31:0]        pat;
        logic signed [10:0] x;
        logic [3:0]         nib;
        sp       = r_sattr[11] ? ~r_pix : r_pix;
        pat      = {r_p0, r_p1};
        nib      = pat[5'd31 - {sp, 2'b00} -: 4];
        x        = r_sx + $signed({5'd0, r_sc, 3'b000}) + $signed({8'd0, r_pix});
        c_sp_x   = x[8:0];
        c_sp_dat = {r_sattr[15:13], nib};
        c_sp_we  = 1'b0;
        c_sp_col = 1'b0;
        if ((r_rs == R_SPIX) && (nib != 4'd0) && (x >= 0) &&
            (x < (s_h40 ? 11'sd320 : 11'sd256))) begin
            if (r_socc[c_sp_x]) c_sp_col = 1'b1;
            else                c_sp_we  = 1'b1;
        end
    end : SPRITE_PIXEL

    always_ff @(posedge i_clk) begin : RENDER
        logic adv, snext, pnext, pdone;
        if (!i_rst_n) begin
            r_rs       <= R_IDLE;
            r_ry       <= 8'd0;
            r_col      <= -6'sd1;
            r_job      <= 3'd0;
            r_hsa      <= 10'd0;
            r_hsb      <= 10'd0;
            r_ent      <= 16'h0000;
            r_p0       <= 16'h0000;
            r_p1       <= 16'h0000;
            r_pix      <= 3'd0;
            r_xs       <= 11'sd0;
            r_prow     <= 3'd0;
            r_jwa      <= 1'b0;
            r_jmask    <= 1'b0;
            s_lcb      <= 1'b0;
            s_h40      <= 1'b0;
            s_vscr     <= 1'b0;
            s_wrigt    <= 1'b0;
            s_wdown    <= 1'b0;
            s_nta      <= 3'd0;
            s_ntb      <= 3'd0;
            s_ntw      <= 5'd0;
            s_hsb      <= 6'd0;
            s_hscr     <= 2'd0;
            s_hsz      <= 2'd0;
            s_vsz      <= 2'd0;
            s_whp      <= 5'd0;
            s_wvp      <= 5'd0;
            s_ste      <= 1'b0;
            s_sat      <= 7'd0;
            for (int i = 0; i < 40; i++) s_vsram[i] <= 10'd0;
            r_lcount   <= 5'd0;
            r_do_parse <= 1'b0;
            r_pt       <= 8'd0;
            r_plink    <= 7'd0;
            r_piter    <= 7'd0;
            r_pcount   <= 5'd0;
            r_pyoff    <= 5'd0;
            r_psize    <= 4'd0;
            r_pattr    <= 16'h0000;
            r_si       <= 5'd0;
            r_scells   <= 6'd0;
            r_ovr      <= 1'b0;
            r_masked   <= 1'b0;
            r_carry    <= 1'b0;
            r_sx       <= 11'sd0;
            r_sattr    <= 16'h0000;
            r_syoff    <= 5'd0;
            r_swc      <= 3'd1;
            r_shc      <= 3'd1;
            r_sncell   <= 3'd1;
            r_sc       <= 3'd0;
            r_slim     <= 1'b0;
            r_socc     <= '0;
            r_sovr     <= 1'b0;
            r_scol     <= 1'b0;
            r_sflag_rd <= 2'b00;
            r_sflag_hold <= 1'b0;
        end
        else begin
            // Status flags: a status read clears both at its strobe (a flag set at
            // once stays), and shows them as they were until the cycle ends.
            if (!i_sel) r_sflag_hold <= 1'b0;
            if (i_sel && i_rd && c_p_ctrl) begin
                r_sflag_rd   <= {r_sovr, r_scol};
                r_sflag_hold <= 1'b1;
                r_sovr       <= 1'b0;
                r_scol       <= 1'b0;
            end
            if (c_sp_col) r_scol <= 1'b1;
            if (c_sp_we)  r_socc[c_sp_x] <= 1'b1;

            if (c_vstep && ((c_v_next < V_VBLANK) || (c_v_next == 9'h1FF))) begin
                // Take the line's state: line y draws, and the parse for y + 1 (for
                // line 0 at the V step to $1FF) uses the same values.
                s_lcb   <= r_reg[0][5];
                s_nta   <= r_reg[2][5:3];
                s_ntw   <= r_reg[3][5:1];
                s_ntb   <= r_reg[4][2:0];
                s_sat   <= r_reg[5][6:0];
                s_vscr  <= r_reg[11][2];
                s_hscr  <= r_reg[11][1:0];
                s_h40   <= r_reg[12][0];
                s_ste   <= r_reg[12][3];
                s_hsb   <= r_reg[13][5:0];
                s_hsz   <= r_reg[16][1:0];
                s_vsz   <= r_reg[16][5:4];
                s_wrigt <= r_reg[17][7];
                s_whp   <= r_reg[17][4:0];
                s_wdown <= r_reg[18][7];
                s_wvp   <= r_reg[18][4:0];
                for (int i = 0; i < 40; i++) s_vsram[i] <= r_vsram[i][9:0];
                r_ry       <= c_v_next[7:0];
                r_pt       <= c_v_next[7:0] + 8'd1;
                r_plink    <= 7'd0;
                r_pcount   <= 5'd0;
                r_piter    <= r_reg[12][0] ? 7'd80 : 7'd64;
                if (c_rstart) begin
                    r_do_parse <= (c_v_next < V_VBLANK - 9'd1);
                    r_si       <= 5'd0;
                    r_scells   <= 6'd0;
                    r_ovr      <= r_carry;
                    r_masked   <= 1'b0;
                    r_socc     <= '0;
                    r_rs       <= R_SNEXT;
                end
                else begin
                    r_do_parse <= 1'b0;
                    r_rs       <= R_PC;
                end
            end
            else begin
                adv   = 1'b0;
                snext = 1'b0;
                pnext = 1'b0;
                pdone = 1'b0;
                case (r_rs)
                    // Sprites for this line
                    R_SNEXT: if (r_si == r_lcount) begin
                                 r_carry <= 1'b0;
                                 r_rs    <= R_HSA;
                             end
                             else begin
                                 r_ovr    <= c_s_ovr;
                                 r_masked <= c_s_msk;
                                 r_scells <= c_s_cells;
                                 r_sx     <= c_s_x;
                                 r_sattr  <= l_attr[r_si];
                                 r_syoff  <= l_yoff[r_si];
                                 r_swc    <= c_s_wc;
                                 r_shc    <= c_s_hc;
                                 r_sncell <= c_s_ncell;
                                 r_slim   <= c_s_lim;
                                 r_sc     <= 3'd0;
                                 if (c_s_vis) r_rs <= R_SP0;
                                 else if (c_s_lim) begin
                                     r_carry <= 1'b1;
                                     r_rs    <= R_HSA;
                                 end
                                 else r_si <= r_si + 5'd1;
                             end
                    R_SP0:   r_rs <= R_SP1;
                    R_SP1:   begin r_p0 <= w_brdat; r_rs <= R_SP2; end
                    R_SP2:   begin r_p1 <= w_brdat; r_pix <= 3'd0; r_rs <= R_SPIX; end
                    R_SPIX:  begin
                                 r_pix <= r_pix + 3'd1;
                                 if (r_pix == 3'd7) snext = 1'b1;
                             end
                    // Planes
                    R_HSA:   r_rs <= R_HSB;
                    R_HSB:   begin r_hsa <= w_brdat[9:0]; r_rs <= R_HSW; end
                    R_HSW:   begin
                                 r_hsb <= w_brdat[9:0];
                                 r_col <= -6'sd1;
                                 r_job <= 3'd0;
                                 r_rs  <= R_NT;
                             end
                    R_NT:    if (c_skip) adv = 1'b1;
                             else begin
                                 r_xs    <= c_jxs;
                                 r_prow  <= c_jrow;
                                 r_jwa   <= (r_job[2:1] != 2'd0);
                                 r_jmask <= (r_job[2:1] == 2'd1);
                                 r_rs    <= R_P0;
                             end
                    R_P0:    begin r_ent <= w_brdat; r_rs <= R_P1; end
                    R_P1:    begin r_p0  <= w_brdat; r_rs <= R_P2; end
                    R_P2:    begin r_p1  <= w_brdat; r_pix <= 3'd0; r_rs <= R_PIX; end
                    R_PIX:   begin
                                 r_pix <= r_pix + 3'd1;
                                 if (r_pix == 3'd7) adv = 1'b1;
                             end
                    // Parse for the next line
                    R_PC:    if (c_pvis) begin
                                 if (r_pcount == c_pmax) begin
                                     r_sovr <= 1'b1;
                                     pdone  = 1'b1;
                                 end
                                 else begin
                                     r_pyoff <= c_pyoff;
                                     r_psize <= c_psize;
                                     r_rs    <= R_PA;
                                 end
                             end
                             else pnext = 1'b1;
                    R_PA:    r_rs <= R_PX;
                    R_PX:    begin r_pattr <= w_brdat; r_rs <= R_PX2; end
                    R_PX2:   begin
                                 l_attr[r_pcount] <= r_pattr;
                                 l_x[r_pcount]    <= w_brdat[8:0];
                                 l_yoff[r_pcount] <= r_pyoff;
                                 l_size[r_pcount] <= r_psize;
                                 r_pcount         <= r_pcount + 5'd1;
                                 pnext            = 1'b1;
                             end
                    default: ;
                endcase
                // Next cell, or the sprite's end.
                if (snext) begin
                    if (r_sc != r_sncell - 3'd1) begin
                        r_sc <= r_sc + 3'd1;
                        r_rs <= R_SP0;
                    end
                    else if (r_slim) begin
                        r_carry <= 1'b1;
                        r_rs    <= R_HSA;
                    end
                    else begin
                        r_si <= r_si + 5'd1;
                        r_rs <= R_SNEXT;
                    end
                end
                // Next plane job, then the parse (or the end).
                if (adv) begin
                    if (r_job != 3'd5) begin
                        r_job <= r_job + 3'd1;
                        r_rs  <= R_NT;
                    end
                    else if (r_col == $signed({1'b0, c_ncol}) - 6'sd1)
                        r_rs  <= r_do_parse ? R_PC : R_IDLE;
                    else begin
                        r_job <= 3'd0;
                        r_col <= r_col + 6'sd1;
                        r_rs  <= R_NT;
                    end
                end
                // Next SAT entry, or the list is complete.
                if (pnext) begin
                    if (c_pstop) pdone = 1'b1;
                    else begin
                        r_plink <= c_pnext;
                        r_piter <= r_piter - 7'd1;
                        r_rs    <= R_PC;
                    end
                end
                if (pdone) begin
                    r_lcount <= (r_rs == R_PX2) ? r_pcount + 5'd1 : r_pcount;
                    r_rs     <= R_IDLE;
                end
            end
        end
    end : RENDER

    // The SAT cache: a VRAM write within the table (register 5, register 12's H40 at
    // the time) to an entry's first two words updates the entry's Y or size and link.
    always_ff @(posedge i_clk) begin : SAT_CACHE
        logic [15:1] a;                     // The word written (A0 is 0)
        logic [6:0]  idx;
        logic        hit;
        if (!i_rst_n) begin
            for (int i = 0; i < 80; i++) begin
                r_cy[i]  <= 9'd0;
                r_csl[i] <= 11'd0;
            end
        end
        else if (c_vram_we) begin
            a   = c_vram_adr;
            hit = r_reg[12][0] ? (a[15:10] == r_reg[5][6:1]) : (a[15:9] == r_reg[5][6:0]);
            idx = r_reg[12][0] ? a[9:3] : {1'b0, a[8:3]};
            if (hit && (idx < 7'd80)) begin
                if ((a[2:1] == 2'd0) && c_vram_be[1]) r_cy[idx][8]    <= c_vram_wdat[8];
                if ((a[2:1] == 2'd0) && c_vram_be[0]) r_cy[idx][7:0]  <= c_vram_wdat[7:0];
                if ((a[2:1] == 2'd1) && c_vram_be[1]) r_csl[idx][10:7] <= c_vram_wdat[11:8];
                if ((a[2:1] == 2'd1) && c_vram_be[0]) r_csl[idx][6:0] <= c_vram_wdat[6:0];
            end
        end
    end : SAT_CACHE

    always_ff @(posedge i_clk) begin : SPRITE_BUFFER
        if (c_sp_we) r_lbs[c_sp_x] <= c_sp_dat;
    end : SPRITE_BUFFER

    always_ff @(posedge i_clk) begin : LINE_BUFFERS
        if (c_lb_we) begin
            if (c_lb_a) r_lba[c_lb_x] <= c_lb_dat;
            else        r_lbb[c_lb_x] <= c_lb_dat;
        end
    end : LINE_BUFFERS

    //-----------------------------------------------------------------------------------
    // Output: each pixel is composed as it is shown: sprite high, A high, B high, sprite
    // low, A low, B low, then the backdrop (colour 0 transparent), and looked up in CRAM
    // then, so a CRAM write shows from the next pixel. With shadow/highlight (register
    // 12 bit 3) the planes and backdrop are shadowed unless A or B has priority there;
    // a shown sprite pixel in colour 63 shadows what is under it, in colour 62
    // highlights it (shadowed to normal, normal to highlighted), in colour 14 of
    // palettes 0-2 is normal, and otherwise is normal if high priority or over an
    // unshadowed pixel, else shadowed. Levels: shadow c, normal 2c, highlight c + 7. A
    // disabled display, and the leftmost 8 pixels with register 0 bit 5, show the
    // backdrop at normal level. The colour holds pixel H while the H counter is at H;
    // outside the picture it is 0. o_bd is high when the colour is the backdrop's, at any
    // level, and outside the picture: the 32X's picture shows through there.
    //-----------------------------------------------------------------------------------
    function automatic logic [3:0] level(input logic [2:0] c, input logic [1:0] l);
        case (l)
            2'd0:    return {1'b0, c};
            2'd2:    return {1'b0, c} + 4'd7;
            default: return {c, 1'b0};
        endcase
    endfunction

    always_ff @(posedge i_clk) begin : OUTPUT
        logic [6:0] a, b, sp;
        logic [5:0] ci, bci;
        logic [8:0] c;
        logic       bhi, sop, swin, bnorm, bbd, bd;
        logic [1:0] lvl;                    // 0 shadow, 1 normal, 2 highlight
        if (!i_rst_n) begin
            r_rgb <= 12'h000;
            r_bd  <= 1'b1;
        end
        else if (c_pix) begin
            a   = r_lba[c_h_next];
            b   = r_lbb[c_h_next];
            sp  = r_lbs[c_h_next];
            sop = r_socc[c_h_next];
            bhi = 1'b0;
            bbd = 1'b0;
            if (a[3:0] != 4'd0 && a[6])      begin bci = a[5:0]; bhi = 1'b1; end
            else if (b[3:0] != 4'd0 && b[6]) begin bci = b[5:0]; bhi = 1'b1; end
            else if (a[3:0] != 4'd0)         bci = a[5:0];
            else if (b[3:0] != 4'd0)         bci = b[5:0];
            else                       begin bci = r_reg[7][5:0]; bbd = 1'b1; end
            swin  = sop && (sp[6] || !bhi);
            bnorm = a[6] || b[6];
            ci    = swin ? sp[5:0] : bci;
            bd    = !swin && bbd;
            lvl   = 2'd1;
            if (s_ste) begin
                if (!swin)                                 lvl = bnorm ? 2'd1 : 2'd0;
                else if (sp[5:0] == 6'd63)    begin ci = bci; bd = bbd; lvl = 2'd0; end
                else if (sp[5:0] == 6'd62)    begin ci = bci; bd = bbd; lvl = bnorm ? 2'd2 : 2'd1; end
                else if (sp[3:0] == 4'd14)                 lvl = 2'd1;
                else                                       lvl = (sp[6] || bnorm) ? 2'd1 : 2'd0;
            end
            if (!r_reg[1][6] || (s_lcb && (c_h_next < 9'd8))) begin
                ci  = r_reg[7][5:0];
                bd  = 1'b1;
                lvl = 2'd1;
            end
            c = r_cram[ci];
            if ((r_v < V_VBLANK) && (c_h_next < (r_h40 ? 9'h140 : 9'h100)))
            begin
                r_rgb <= {level(c[2:0], lvl), level(c[5:3], lvl), level(c[8:6], lvl)};
                r_bd  <= bd;
            end
            else begin
                r_rgb <= 12'h000;
                r_bd  <= 1'b1;
            end
        end
    end : OUTPUT

    assign o_r = r_rgb[11:8];
    assign o_g = r_rgb[7:4];
    assign o_b = r_rgb[3:0];
    assign o_bd = r_bd;

endmodule : md_vdp
`default_nettype wire
