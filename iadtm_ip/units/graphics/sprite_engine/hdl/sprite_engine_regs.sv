//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_regs.sv
//  Module:      sprite_engine_regs
//  Description:
//      The sprite engine's registers, interrupts and palette writes (specification,
//      section 8), on apb_register_bank. What software writes to CTRL and SCREEN is taken
//      over here at i_frame_go. The raster's line number is turned into the lines the
//      engine works on, i_line to show, i_line + 1 to draw and i_line + 2 to find, and
//      STAT_LIST, STAT_LINE, STAT_LOST and COLLISION are gathered over the frame and shown
//      with the FRAME interrupt, and COLL comes with it when COLLISION isn't 0.
//
//      PAL_ADR counts on by itself, so the bank only decodes it; it is kept here.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_regs
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          MAX_SPRITES  = 256,  // Sprites a frame
    parameter int          LINE_SPRITES = 128,  // Sprites a line
    parameter int          LINE_WIDTH   = 640,  // Dots a line, at most
    parameter int          CACHE_KB     = 16    // Texture cache
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // APB4 slave                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_psel,              // Select
    input  wire            i_penable,           // Access phase
    input  wire            i_pwrite,            // Write
    input  wire  [11:0]    i_paddr,             // Byte address
    input  wire  [31:0]    i_pwdata,            // Write data
    input  wire  [3:0]     i_pstrb,             // Write byte strobes
    output logic           o_pready,            // Always ready
    output logic [31:0]    o_prdata,            // Read data
    output logic           o_pslverr,           // No register there
    output logic           o_irq,               // An enabled interrupt is pending
    //------------------------------------------//---------------------------------------
    // Raster                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_frame_go,          // The picture has ended
    input  wire            i_line_go,           // Show i_line, draw the next, find the one after
    input  wire  signed [10:0] i_line,          // From -2
    output logic           o_draw_go,           // A line of the picture is to be drawn
    output logic [9:0]     o_draw_line,         // Its number
    output logic           o_find_go,           // A line's sprites are to be found
    output logic [9:0]     o_find_line,         // Its number
    output logic           o_show_go,           // i_line is one of the picture, to be shown
    //------------------------------------------//---------------------------------------
    // Settings                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_enable,            // CTRL bit 0 as written, for the list loader
    output logic [31:6]    o_list_adr,          // LIST_ADR as written, for the list loader
    output logic [31:0]    o_frame,             // FRAME
    output logic [10:0]    o_width,             // Dots a line in this frame, 1 to LINE_WIDTH
    output logic           o_double,            // CTRL bit 1 in this frame: each line twice
    output logic [23:0]    o_backdrop,          // BACKDROP as written, for the next line drawn
    output logic [159:0]   o_windows,           // WINn_MIN and WINn_MAX as well, {Y, X}
    //------------------------------------------//---------------------------------------
    // Palette writes                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_pal_wr,            // Write
    output logic [9:0]     o_pal_adr,           // Entry
    output logic [29:0]    o_pal_dat,           // {ADD, ALPHA, R, G, B}
    output logic [3:0]     o_pal_strb,          // Byte strobes
    //------------------------------------------//---------------------------------------
    // Line table writes                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_wave_wr,           // Write
    output logic [9:0]     o_wave_adr,          // Line
    output logic [10:0]    o_wave_dat,          // Shift to the right, signed
    output logic [1:0]     o_wave_strb,         // Byte strobes
    //------------------------------------------//---------------------------------------
    // What happened (one-clock pulses)         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_list_done,         // The list has been loaded, or loading stopped
    input  wire            i_list_err,          // With i_list_done: LIST_ERR
    input  wire            i_bus_err,           // A read was answered with an error
    input  wire  [15:0]    i_loaded,            // Sprites in the table
    input  wire            i_found,             // The search for a line has ended
    input  wire  [15:0]    i_kept,              // With i_found: sprites kept
    input  wire            i_over,              // With i_found: there were more
    input  wire            i_find_late,         // With i_found: the next line came before its end
    input  wire            i_drawn,             // The drawing of a line has ended
    input  wire            i_draw_late,         // With i_drawn: it wasn't finished
    input  wire  [15:0]    i_clocks,            // With i_drawn: clocks it took
    input  wire  [9:0]     i_pairs              // Groups that meet in a dot, COLLISION's bits
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int NREG = 23;                   // Words from 0x20 to 0x78
    localparam int NIRQ = 8;

    // Places in the bank: (offset - 0x20) / 4
    localparam int CTRL      = 0;
    localparam int LIST_ADR  = 1;
    localparam int SCREEN    = 2;
    localparam int BACKDROP  = 3;
    localparam int LINE_IRQ  = 4;
    localparam int COLLISION = 5;
    localparam int FRAME     = 6;
    localparam int WINDOWS   = 8;               // Eight words
    localparam int STAT_LIST = 16;
    localparam int STAT_LINE = 17;
    localparam int STAT_LOST = 18;
    localparam int PAL_ADR   = 19;
    localparam int PAL_DAT   = 20;
    localparam int WAVE_ADR  = 21;
    localparam int WAVE_DAT  = 22;

    localparam logic [31:0] ID     = 32'h5345_0002;          // "SE", version 2
    localparam logic [31:0] CAP    = {8'(CACHE_KB), 8'(MAX_SPRITES / 8), 8'(LINE_SPRITES / 8),
                                      8'(LINE_WIDTH / 8)};
    localparam logic [31:0] PLACE  = 32'h03FF_03FF;          // Y in 25:16, X in 9:0
    localparam logic [31:0] VGA    = {16'd479, 16'd639};     // SCREEN after reset

    typedef logic [NREG-1:0][31:0] bank_t;

    // Bits that software owns, and their values after reset
    function automatic bank_t wmask();
        bank_t m = '0;
        m[CTRL]     = 32'h0000_0003;
        m[LIST_ADR] = 32'hFFFF_FFC0;
        m[SCREEN]   = PLACE;
        m[BACKDROP] = 32'h00FF_FFFF;
        m[LINE_IRQ] = 32'h0000_03FF;
        for (int i = 0; i < 8; i++) m[WINDOWS + i] = PLACE;
        return m;
    endfunction
    function automatic bank_t reset_values();
        bank_t m = '0;
        m[SCREEN] = VGA;
        return m;
    endfunction
    localparam bank_t WMASK = wmask();
    localparam bank_t RESET = reset_values();

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [10:0]        r_width;                // Taken over at i_frame_go
    logic [10:0]        r_height;
    logic               r_double;
    logic [31:0]        r_frame;                // FRAME
    logic [9:0]         r_pal_adr;              // PAL_ADR
    logic [9:0]         r_wave_adr;             // WAVE_ADR
    logic [31:0]        r_wdat;                 // The last access's write data
    logic [3:0]         r_strb;                 // Its strobes
    logic [15:0]        r_most;                 // This frame's counts so far
    logic [15:0]        r_overs;
    logic [15:0]        r_lates;
    logic [15:0]        r_slowest;
    logic [9:0]         r_busiest;              // And the line that took so many clocks
    logic [9:0]         r_draw_line;            // The line being drawn
    logic               r_draw_end;             // It is the frame's last
    logic               r_draw_counted;         // Its search was late already
    logic [9:0]         r_pairs;                // Groups that have met
    logic [31:0]        r_stat_list;            // The last frame's
    logic [31:0]        r_stat_line;
    logic [31:0]        r_stat_lost;
    logic [9:0]         r_collision;

    // Combinational signals
    bank_t              c_hw;                   // What the bank reads and doesn't keep
    logic [10:0]        c_new_width;            // SCREEN's, before LINE_WIDTH
    logic signed [11:0] c_draw;                 // i_line + 1
    logic signed [11:0] c_find;                 // i_line + 2
    logic signed [11:0] c_height;
    logic               c_line_irq;             // LINE_IRQ's line begins to be shown
    logic [NIRQ-1:0]    c_event;                // Interrupt events
    logic [15:0]        c_most;                 // The counts with this clock's
    logic [15:0]        c_overs;
    logic [15:0]        c_lates;
    logic               c_slower;
    logic [15:0]        c_slowest;
    logic [9:0]         c_busiest;
    logic [9:0]         c_pairs;
    logic               c_frame_end;            // The frame's last line has been drawn

    // Wire / connectivity signals
    bank_t              w_reg;                  // The bank's registers
    wire  [NREG-1:0]    w_wr;                   // One of them was written
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Each register has bits that software doesn't own, and most tell nobody that they were written
    assign w_unused    = &{1'b0, w_reg, w_wr, r_wdat[31:30]};

    assign o_enable    = w_reg[CTRL][0];
    assign o_list_adr  = w_reg[LIST_ADR][31:6];
    assign o_frame     = r_frame;
    assign o_width     = r_width;
    assign o_double    = r_double;
    assign o_backdrop  = w_reg[BACKDROP][23:0];
    assign c_new_width = {1'b0, w_reg[SCREEN][9:0]} + 11'd1;

    // The lines in work. i_line is -2 or more, so c_find is never negative
    assign c_draw      = 12'(i_line) + 12'sd1;
    assign c_find      = 12'(i_line) + 12'sd2;
    assign c_height    = {1'b0, r_height};
    assign o_draw_go   = i_line_go && (c_draw >= 0) && (c_draw < c_height);
    assign o_draw_line = c_draw[9:0];
    assign o_find_go   = i_line_go && (c_find < c_height);
    assign o_find_line = c_find[9:0];
    assign o_show_go   = i_line_go && (i_line >= 0) && (12'(i_line) < c_height);
    assign c_line_irq  = o_show_go && (i_line[9:0] == w_reg[LINE_IRQ][9:0]);

    // Interrupts, bit 0 first: LIST, LINE, FRAME, OVER, LATE, COLL, LIST_ERR, BUS_ERR
    assign c_event     = {i_bus_err, i_list_err, c_frame_end && (c_pairs != 10'd0), i_find_late || i_draw_late,
                          i_found && i_over, c_frame_end, c_line_irq, i_list_done};

    // The frame's counts, this clock's included
    assign c_most      = (i_found && (i_kept > r_most)) ? i_kept : r_most;
    assign c_overs     = r_overs + 16'(i_found && i_over);
    assign c_lates     = r_lates + 16'(i_find_late) + 16'(i_draw_late && !r_draw_counted);
    assign c_slower    = i_drawn && (i_clocks > r_slowest);
    assign c_slowest   = c_slower ? i_clocks : r_slowest;
    assign c_busiest   = c_slower ? r_draw_line : r_busiest;
    assign c_pairs     = r_pairs | i_pairs;
    assign c_frame_end = i_drawn && r_draw_end;

    // The palette
    assign o_pal_wr    = w_wr[PAL_DAT];
    assign o_pal_adr   = r_pal_adr;
    assign o_pal_dat   = r_wdat[29:0];
    assign o_pal_strb  = r_strb;

    // The line table
    assign o_wave_wr   = w_wr[WAVE_DAT];
    assign o_wave_adr  = r_wave_adr;
    assign o_wave_dat  = r_wdat[10:0];
    assign o_wave_strb = r_strb[1:0];

    always_comb begin : WINDOW_WORDS
        for (int i = 0; i < 8; i++) o_windows[20*i +: 20] = {w_reg[WINDOWS + i][25:16], w_reg[WINDOWS + i][9:0]};
    end : WINDOW_WORDS

    always_comb begin : HARDWARE_WORDS
        c_hw            = '0;
        c_hw[COLLISION] = 32'(r_collision);
        c_hw[FRAME]     = r_frame;
        c_hw[STAT_LIST] = r_stat_list;
        c_hw[STAT_LINE] = r_stat_line;
        c_hw[STAT_LOST] = r_stat_lost;
        c_hw[PAL_ADR]   = 32'(r_pal_adr);
        c_hw[WAVE_ADR]  = 32'(r_wave_adr);
    end : HARDWARE_WORDS

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : TAKEN_OVER
        if (!i_rst_n) begin
            r_width  <= (LINE_WIDTH < 640) ? 11'(LINE_WIDTH) : 11'd640;
            r_height <= 11'd480;
            r_double <= 1'b0;
            r_frame  <= '0;
        end
        else if (i_frame_go) begin
            r_width  <= (c_new_width > 11'(LINE_WIDTH)) ? 11'(LINE_WIDTH) : c_new_width;
            r_height <= {1'b0, w_reg[SCREEN][25:16]} + 11'd1;
            r_double <= w_reg[CTRL][1];
            r_frame  <= r_frame + 32'd1;
        end
    end : TAKEN_OVER

    // The bank's o_wr comes a clock after the access, so the data is kept that long
    always_ff @(posedge i_clk) begin : TABLE_ADDRESSES
        if (!i_rst_n) begin
            r_wdat     <= '0;
            r_strb     <= '0;
            r_pal_adr  <= '0;
            r_wave_adr <= '0;
        end
        else begin
            r_wdat <= i_pwdata;
            r_strb <= i_pstrb;
            if (w_wr[PAL_ADR]) begin
                if (r_strb[0]) r_pal_adr[7:0] <= r_wdat[7:0];
                if (r_strb[1]) r_pal_adr[9:8] <= r_wdat[9:8];
            end
            else if (w_wr[PAL_DAT]) r_pal_adr <= r_pal_adr + 10'd1;
            if (w_wr[WAVE_ADR]) begin
                if (r_strb[0]) r_wave_adr[7:0] <= r_wdat[7:0];
                if (r_strb[1]) r_wave_adr[9:8] <= r_wdat[9:8];
            end
            else if (w_wr[WAVE_DAT]) r_wave_adr <= r_wave_adr + 10'd1;
        end
    end : TABLE_ADDRESSES

    always_ff @(posedge i_clk) begin : COUNTS
        if (!i_rst_n) begin
            r_most      <= '0;
            r_overs     <= '0;
            r_lates     <= '0;
            r_slowest   <= '0;
            r_busiest   <= '0;
            r_pairs     <= '0;
            r_stat_list <= '0;
            r_stat_line <= '0;
            r_stat_lost <= '0;
            r_collision <= '0;
        end
        else begin
            r_most    <= i_frame_go ? '0 : c_most;
            r_overs   <= i_frame_go ? '0 : c_overs;
            r_lates   <= i_frame_go ? '0 : c_lates;
            r_slowest <= i_frame_go ? '0 : c_slowest;
            r_busiest <= i_frame_go ? '0 : c_busiest;
            r_pairs   <= i_frame_go ? '0 : c_pairs;
            if (c_frame_end) begin
                r_stat_list <= {c_most, i_loaded};
                r_stat_line <= {6'd0, c_busiest, c_slowest};
                r_stat_lost <= {c_overs, c_lates};
                r_collision <= c_pairs;
            end
        end
    end : COUNTS

    // The line being drawn. When one is cut short, i_drawn comes with the next one's o_draw_go
    always_ff @(posedge i_clk) begin : DRAWN_LINE
        if (!i_rst_n) begin
            r_draw_line    <= '0;
            r_draw_end     <= 1'b0;
            r_draw_counted <= 1'b0;
        end
        else if (o_draw_go) begin
            r_draw_line    <= c_draw[9:0];
            r_draw_end     <= (c_find == c_height);
            r_draw_counted <= i_find_late;
        end
    end : DRAWN_LINE

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    apb_register_bank
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( 12                ), // PADDR width
        .NREG               ( NREG              ), // Registers from 0x20
        .NIRQ               ( NIRQ              ), // Interrupt events
        .ID                 ( ID                ), // Read at 0x00
        .CAP                ( CAP               ), // Read at 0x04
        .RESET              ( RESET             ), // Reset values
        .WMASK              ( WMASK             )) // Software-owned bits
    u_apb_register_bank                            //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_psel             ( i_psel            ), // [I][1]    APB
        .i_penable          ( i_penable         ), // [I][1]
        .i_pwrite           ( i_pwrite          ), // [I][1]
        .i_paddr            ( i_paddr           ), // [I][12]
        .i_pwdata           ( i_pwdata          ), // [I][32]
        .i_pstrb            ( i_pstrb           ), // [I][4]
        .o_pready           ( o_pready          ), // [O][1]
        .o_prdata           ( o_prdata          ), // [O][32]
        .o_pslverr          ( o_pslverr         ), // [O][1]
        .o_reg              ( w_reg             ), // [O][NREG*32] Software-owned bits
        .o_wr               ( w_wr              ), // [O][NREG] Written, one clock later
        .i_hw               ( c_hw              ), // [I][NREG*32] Hardware-owned bits
        .i_irq_event        ( c_event           ), // [I][NIRQ] Interrupt events
        .o_irq              ( o_irq             )); // [O][1]   Interrupt

endmodule : sprite_engine_regs
`default_nettype wire
