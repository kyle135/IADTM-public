//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_lspc.sv
//  Module:      ng_lspc
//  Description:
//      Neo Geo LSPC: the 68000 registers at $3C0000-$3C000F, the 68 KiB of VRAM behind
//      them, the raster counters, the timer interrupt, the V-blank interrupt and the
//      auto-animation counter (Gate 4), and VRAM read ports for the layers that draw.
//      The slow VRAM read port (ng_fix since Gate 5, shared with ng_sprite since Gate 6)
//      takes a slow VRAM address in A14-A0 (A15 is ignored) and gives the word one clock
//      later; the fast VRAM read port (ng_sprite, Gate 6) takes a fast VRAM address in
//      A10-A0 ($8000 + A10-A0) the same way. They are separate memory ports, so they
//      never delay the 68000.
//
//        A3-A1  Address   Read                     Write
//        0      $3C0000   VRAM word at the address REG_VRAMADDR: the VRAM address
//        1      $3C0002   VRAM word at the address REG_VRAMRW: write the VRAM word,
//                                                  then add the modulo to A14-A0
//        2      $3C0004   REG_VRAMMOD              REG_VRAMMOD
//        3      $3C0006   REG_LSPCMODE (below)     REG_LSPCMODE (below)
//        4      $3C0008   as 0                     REG_TIMERHIGH: timer value 31-16
//        5      $3C000A   as 1                     REG_TIMERLOW: timer value 15-0
//        6      $3C000C   as 2                     REG_IRQACK (ng_irq)
//        7      $3C000E   as 3                     REG_TIMERSTOP: D0
//
//      VRAM: $0000-$7FFF is the 64 KiB slow VRAM; $8000-$FFFF is the 4 KiB fast VRAM,
//      $8000-$87FF mirrored every 2 KiB words. A data write adds the modulo to the
//      address in A14-A0 only, so A15 (slow or fast) never changes. A read gives the
//      word at the current address and does not move it. The LSPC ignores the data
//      strobes; a 68000 byte write drives its byte on both halves, so it writes that
//      byte twice.
//
//      Raster: the pixel clock is i_ce_pix (master / 4). A line is 384 pixels. The
//      line counter runs from $200 - lines to $1FF: $F8-$1FF in the 264-line mode,
//      $C8-$1FF in the 312-line (PAL) mode, which i_pal selects, latched at reset as
//      the LSPC latches its mode pin. The active 224 lines are $110-$1EF. V-blank
//      (68000 level 1) is a pulse at the first pixel of line $1F0. A frame starts at
//      the first pixel of the first line.
//
//      REG_LSPCMODE read: D15-D7 the line counter, D3 the mode (1: 312 lines), D2-D0
//      the auto-animation counter. Write: D15-D8 the auto-animation speed (the counter
//      advances every speed + 1 frames, at line $100; a new speed applies from the
//      next reload of the frame count), D7 timer reload at 0, D6 timer reload once a frame,
//      after pixel 286 of line $1F0, D5 timer reload on a REG_TIMERLOW write, D4 timer
//      interrupt enable, D3 auto-animation off: ng_sprite leaves the tile numbers alone,
//      but the counter goes on, as in MAME 0.242 and in the core made from the chip's die
//      (NeoGeo_MiSTer, autoanim.v).
//
//      Timer: a 32-bit down counter on the pixel clock. A reload copies the timer
//      value into it and starts it; it then reaches 0 after value + 1 pixel clocks,
//      which gives a timer event (68000 level 2, if D4 is set) and, with D7, a reload;
//      without D7 it stops until the next reload. With REG_TIMERSTOP D0 set in the
//      312-line mode, the counter holds during the first 16 and last 16 lines of the
//      frame.
//
//      Reset clears every register and starts the raster at the first pixel of the
//      first line; the timer is stopped and auto-animation at 0.
//
//  Date:        2026-11-24 (fast VRAM read port 2026-12-06)
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_lspc
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce_pix,             // Pixel clock enable, master / 4
    input  wire           i_pal,                // Mode pin: 1 = 312 lines (latched at reset)
    //------------------------------------------//---------------------------------------
    // 68000 registers (ng_cpu_map)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_sel,                // The cycle is in $3C0000-$3C000F
    input  wire           i_wr,                 // Write pulse
    input  wire  [ 3:1]   i_adr,                // A3-A1
    input  wire  [15:0]   i_dat,                // Write data
    output logic [15:0]   o_dat,                // Read data
    //------------------------------------------//---------------------------------------
    // VRAM read ports (ng_fix, ng_sprite)      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [15:0]   i_vr_adr,             // Slow VRAM address (A15 ignored)
    output logic [15:0]   o_vr_dat,             // Slow VRAM word, one clock after the address
    output logic          o_vw_wr,              // Pulse: the 68000 writes slow VRAM (i_dat)
    output logic [14:0]   o_vw_adr,             // ... at this address
    input  wire  [10:0]   i_vf_adr,             // Fast VRAM address ($8000 + this)
    output logic [15:0]   o_vf_dat,             // Fast VRAM word, one clock after the address
    //------------------------------------------//---------------------------------------
    // Interrupts and status                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_irq_vblank,         // Pulse: line $1F0 starts (level 1)
    output logic          o_irq_timer,          // Pulse: a timer event with D4 set (level 2)
    output logic          o_timer_event,        // Pulse: the timer reached 0
    output logic [ 8:0]   o_line,               // Line counter
    output logic [ 8:0]   o_hcnt,               // Pixel in the line, 0-383
    output logic          o_frame_start,        // Pulse: the first pixel of a frame
    output logic          o_pal_mode,           // Latched mode
    output logic [ 2:0]   o_auto_anim,          // Auto-animation counter
    output logic          o_auto_anim_off       // REG_LSPCMODE D3
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [8:0] H_LAST       = 9'd383;     // Last pixel of a line
    localparam logic [8:0] LINE_LAST    = 9'h1FF;     // Last line of a frame
    localparam logic [8:0] LINE_FIRST_N = 9'h0F8;     // First line, 264 lines
    localparam logic [8:0] LINE_FIRST_P = 9'h0C8;     // First line, 312 lines
    localparam logic [8:0] LINE_VBLANK  = 9'h1F0;     // V-blank interrupt line
    localparam logic [8:0] LINE_ANIM    = 9'h100;     // Auto-animation counts here
    // The once-a-frame timer reload (D6). MAME 0.242 gives it as 1,146 master clocks (286.5
    // pixels) into the first vertical-blank line; the NeoGeo Development Wiki, less exactly,
    // as that line's horizontal blank.
    localparam logic [8:0] H_TRELOAD    = 9'd286;
    localparam logic [8:0] STOP_LINES   = 9'd16;      // REG_TIMERSTOP lines at each end
    localparam logic [2:0] R_VRAMADDR   = 3'd0;
    localparam logic [2:0] R_VRAMRW     = 3'd1;
    localparam logic [2:0] R_VRAMMOD    = 3'd2;
    localparam logic [2:0] R_LSPCMODE   = 3'd3;
    localparam logic [2:0] R_TIMERHIGH  = 3'd4;
    localparam logic [2:0] R_TIMERLOW   = 3'd5;
    localparam logic [2:0] R_TIMERSTOP  = 3'd7;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [15:0]  r_vadr;                       // VRAM address
    logic [15:0]  r_vmod;                       // VRAM modulo
    logic [ 7:0]  r_aa_speed;                   // Auto-animation speed
    logic [ 4:0]  r_tmode;                      // REG_LSPCMODE D7-D3
    logic         r_tstop;                      // REG_TIMERSTOP D0
    logic [31:0]  r_tval;                       // Timer value
    logic [31:0]  r_tcnt;                       // Timer counter
    logic         r_trun;                       // Timer running
    logic         r_pal;                        // Latched mode
    logic [ 8:0]  r_hcnt;                       // Pixel in the line
    logic [ 8:0]  r_line;                       // Line counter
    logic [ 7:0]  r_aa_frames;                  // Frames left before the next advance
    logic [ 2:0]  r_aa_cnt;                     // Auto-animation counter
    logic         r_vblank_p;                   // V-blank pulse
    logic         r_frame_p;                    // Frame start pulse
    logic         r_tev_p;                      // Timer event pulse

    // Combinational signals
    logic         c_wr;                         // A register write
    logic         c_line_end;                   // Last pixel of a line, this enable
    logic [ 8:0]  c_first;                      // First line of the mode
    logic [ 8:0]  c_next_line;                  // The line after r_line
    logic         c_line_start;                 // The first pixel of the next line comes
    logic         c_frame_start;                // The first pixel of a frame comes
    logic         c_tstopped;                   // REG_TIMERSTOP holds the counter now
    logic         c_tload;                      // Reload the timer now
    logic         c_tzero;                      // The timer is at 0 on this enable
    logic         c_vram_wr;                    // VRAM data write
    logic [15:0]  c_slow_dat;                   // Slow VRAM read data
    logic [15:0]  c_fast_dat;                   // Fast VRAM read data
    logic [15:0]  c_vram_dat;                   // VRAM word at r_vadr

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_wr          = i_sel && i_wr;
    assign c_vram_wr     = c_wr && (i_adr == R_VRAMRW);
    assign o_vw_wr       = c_vram_wr && !r_vadr[15];
    assign o_vw_adr      = r_vadr[14:0];
    assign c_first       = r_pal ? LINE_FIRST_P : LINE_FIRST_N;
    assign c_line_end    = i_ce_pix && (r_hcnt == H_LAST);
    assign c_next_line   = (r_line == LINE_LAST) ? c_first : r_line + 9'd1;
    assign c_line_start  = c_line_end;
    assign c_frame_start = c_line_end && (r_line == LINE_LAST);
    assign c_tstopped    = r_tstop && r_pal &&
                           ((r_line < c_first + STOP_LINES) || (r_line >= LINE_VBLANK));
    assign c_tload       = (c_wr && (i_adr == R_TIMERLOW) && r_tmode[2]) ||
                           (i_ce_pix && (r_line == LINE_VBLANK) && (r_hcnt == H_TRELOAD) && r_tmode[3]);
    assign c_tzero       = i_ce_pix && r_trun && !c_tstopped && (r_tcnt == 32'd0);
    assign c_vram_dat    = r_vadr[15] ? c_fast_dat : c_slow_dat;

    always_comb begin : READ
        case (i_adr[2:1])
            2'd0, 2'd1: o_dat = c_vram_dat;
            2'd2:       o_dat = r_vmod;
            default:    o_dat = {r_line, 3'd0, r_pal, r_aa_cnt};
        endcase
    end : READ

    assign o_irq_vblank    = r_vblank_p;
    assign o_irq_timer     = r_tev_p && r_tmode[1];
    assign o_timer_event   = r_tev_p;
    assign o_line          = r_line;
    assign o_hcnt          = r_hcnt;
    assign o_frame_start   = r_frame_p;
    assign o_pal_mode      = r_pal;
    assign o_auto_anim     = r_aa_cnt;
    assign o_auto_anim_off = r_tmode[0];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_vadr     <= 16'd0;
            r_vmod     <= 16'd0;
            r_aa_speed <= 8'd0;
            r_tmode    <= 5'd0;
            r_tstop    <= 1'b0;
            r_tval     <= 32'd0;
            r_pal      <= i_pal;
        end
        else if (c_wr) begin
            case (i_adr)
                R_VRAMADDR:  r_vadr <= i_dat;
                R_VRAMRW:    r_vadr <= {r_vadr[15], r_vadr[14:0] + r_vmod[14:0]};
                R_VRAMMOD:   r_vmod <= i_dat;
                R_LSPCMODE: begin
                    r_aa_speed <= i_dat[15:8];
                    r_tmode    <= i_dat[7:3];
                end
                R_TIMERHIGH: r_tval[31:16] <= i_dat;
                R_TIMERLOW:  r_tval[15:0]  <= i_dat;
                R_TIMERSTOP: r_tstop <= i_dat[0];
                default: ;
            endcase
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : RASTER
        if (!i_rst_n) begin
            r_hcnt      <= 9'd0;
            r_line      <= i_pal ? LINE_FIRST_P : LINE_FIRST_N;
            r_vblank_p  <= 1'b0;
            r_frame_p   <= 1'b1;
            r_aa_frames <= 8'd0;
            r_aa_cnt    <= 3'd0;
        end
        else begin
            r_vblank_p <= c_line_start && (c_next_line == LINE_VBLANK);
            r_frame_p  <= c_frame_start;
            if (i_ce_pix)
                r_hcnt <= c_line_end ? 9'd0 : r_hcnt + 9'd1;
            if (c_line_end)
                r_line <= c_next_line;
            // Auto-animation: once a frame, also with D3 set.
            if (c_line_start && (c_next_line == LINE_ANIM)) begin
                if (r_aa_frames == 8'd0) begin
                    r_aa_frames <= r_aa_speed;
                    r_aa_cnt    <= r_aa_cnt + 3'd1;
                end
                else
                    r_aa_frames <= r_aa_frames - 8'd1;
            end
        end
    end : RASTER

    // The timer value written in this same clock counts: a REG_TIMERLOW write with D5
    // loads the new low half.
    always_ff @(posedge i_clk) begin : TIMER
        if (!i_rst_n) begin
            r_tcnt  <= 32'd0;
            r_trun  <= 1'b0;
            r_tev_p <= 1'b0;
        end
        else begin
            r_tev_p <= c_tzero && !c_tload;
            if (c_tload) begin
                r_tcnt <= (c_wr && (i_adr == R_TIMERLOW)) ? {r_tval[31:16], i_dat} : r_tval;
                r_trun <= 1'b1;
            end
            else if (c_tzero) begin
                if (r_tmode[4])
                    r_tcnt <= r_tval;
                else
                    r_trun <= 1'b0;
            end
            else if (i_ce_pix && r_trun && !c_tstopped)
                r_tcnt <= r_tcnt - 32'd1;
        end
    end : TIMER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Port A: the 68000 (write, and the word at the address). Port B: a read port.
    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 16                ), // 16-bit words
        .N                  ( 32768             ), // 64 KiB
        .A                  ( 15                ), // 15-bit word address
        .REGISTERED         ( 1'b1              )) // Block-RAM reads
    u_slow_vram                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [I][1]  Master clock
        .i_arst_n           ( i_rst_n           ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_aadr             ( r_vadr[14:0]      ), // [I][15] 68000 address
        .i_aena             ( 1'b1              ), // [I][1]  Always enabled
        .i_awena            ( c_vram_wr && !r_vadr[15] ), // [I][1] Write pulse
        .i_awstrb           ( 2'b11             ), // [I][2]  Whole words
        .i_awdat            ( i_dat             ), // [I][16] Write data
        .o_ardat            ( c_slow_dat        ), // [O][16] Word at the address
        .i_bclk             ( i_clk             ), // [I][1]  Master clock
        .i_brst_n           ( i_rst_n           ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_badr             ( i_vr_adr[14:0]    ), // [I][15] Read port address
        .i_bena             ( 1'b1              ), // [I][1]  Always enabled
        .i_bwena            ( 1'b0              ), // [I][1]  Read only
        .i_bwstrb           ( 2'b00             ), // [I][2]  Read only
        .i_bwdat            ( 16'h0000          ), // [I][16] Read only
        .o_brdat            ( o_vr_dat          )); // [O][16] Read port data

    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 16                ), // 16-bit words
        .N                  ( 2048              ), // 4 KiB
        .A                  ( 11                ), // 11-bit word address
        .REGISTERED         ( 1'b1              )) // Block-RAM reads
    u_fast_vram                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [I][1]  Master clock
        .i_arst_n           ( i_rst_n           ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_aadr             ( r_vadr[10:0]      ), // [I][11] 68000 address
        .i_aena             ( 1'b1              ), // [I][1]  Always enabled
        .i_awena            ( c_vram_wr && r_vadr[15] ), // [I][1] Write pulse
        .i_awstrb           ( 2'b11             ), // [I][2]  Whole words
        .i_awdat            ( i_dat             ), // [I][16] Write data
        .o_ardat            ( c_fast_dat        ), // [O][16] Word at the address
        .i_bclk             ( i_clk             ), // [I][1]  Master clock
        .i_brst_n           ( i_rst_n           ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_badr             ( i_vf_adr          ), // [I][11] Read port address
        .i_bena             ( 1'b1              ), // [I][1]  Always enabled
        .i_bwena            ( 1'b0              ), // [I][1]  Read only
        .i_bwstrb           ( 2'b00             ), // [I][2]  Read only
        .i_bwdat            ( 16'h0000          ), // [I][16] Read only
        .o_brdat            ( o_vf_dat          )); // [O][16] Read port data

endmodule : ng_lspc
`default_nettype wire
