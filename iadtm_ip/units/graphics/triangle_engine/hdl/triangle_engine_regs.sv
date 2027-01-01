//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_regs.sv
//  Module:      triangle_engine_regs
//  Description:
//      The triangle engine's registers (specification, section 7), the queue of triangles, and the two
//      sets: which one is shown, and whether the other may be written. The raster's line number is
//      turned into the engine's lines here: with CTRL bit 1 it draws one for two of the screen.
//
//      FREE: the program writes corners and triangles. COMMIT ends that; when the last triangle has been
//      worked out the set is READY, and i_frame_go shows it and makes the other one FREE. What is written
//      to a set that isn't FREE is ignored and raises MISUSE.
//
//      A write to TRI_B waits while the queue is full. The bank below gets the access only when it can be
//      taken, and tells of it a clock later, with the data kept until then.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_regs
(   //------------------------------------------//---------------------------------------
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
    input  wire  [15:0]    i_paddr,             // Byte address
    input  wire  [31:0]    i_pwdata,            // Write data
    input  wire  [3:0]     i_pstrb,             // Write byte strobes; only corners look at them
    output logic           o_pready,            // 0 while TRI_B or RUN waits
    output logic [31:0]    o_prdata,            // Read data
    output logic           o_pslverr,           // No register there
    output logic           o_irq,               // An enabled interrupt is pending
    //------------------------------------------//---------------------------------------
    // Raster                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_frame_go,          // The picture has ended
    input  wire            i_line_go,           // Show i_line, draw the next
    input  wire  signed [10:0] i_line,          // From -2
    output logic           o_new,               // The engine's next line: the buffers change places
    output logic           o_draw_go,           // With o_new: there is a line to draw
    output logic [8:0]     o_draw_line,         // Its number
    output logic           o_show_go,           // A line is to be shown, from its first dot
    output logic           o_double,            // Each dot twice, each line twice
    output logic [9:0]     o_last,              // The last dot of a line
    //------------------------------------------//---------------------------------------
    // Corners and triangles                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_corner_wr,         // Write a corner, a clock after the access
    output logic           o_space_wr,          // or one in space
    output logic           o_matrix_wr,         // or a matrix
    output logic [12:0]    o_corner_adr,        // {corner, word}; in space 11:0, of a matrix 7:0
    output logic [31:0]    o_corner_dat,        // Data
    output logic [3:0]     o_corner_strb,       // Byte strobes
    output logic           o_tri_valid,         // A triangle waits, or corners to be turned
    output logic           o_tri_run,           // It is the latter
    input  wire            i_tri_ready,         // It is taken
    output logic [31:0]    o_tri_a,             // TRI_A
    output logic [31:0]    o_tri_b,             // TRI_B, or RUN
    input  wire            i_geo_busy,          // Corners or a triangle are in the geometry unit
    input  wire            i_queued,            // Triangles wait for setup
    input  wire            i_setup_busy,        // One is being worked out
    input  wire  [10:0]    i_kept,              // So many of this set are kept
    input  wire            i_over,              // Pulse: one too many
    //------------------------------------------//---------------------------------------
    // Geometry unit                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]    o_focal,             // FOCAL
    output logic [31:0]    o_middle,            // MIDDLE
    output logic [15:0]    o_nearest,           // NEAREST
    output logic           o_double_set,        // CTRL bit 1 as it was written last
    output logic           o_cut_take,          // Pulse: CUT_B has been read
    input  wire  [6:0]     i_cuts,              // Triangles on the list
    input  wire  [31:0]    i_cut_a,             // The first one's TRI_A
    input  wire  [31:0]    i_cut_b,             // and TRI_B
    input  wire            i_cut_over,          // Pulse: the list was full
    input  wire  [10:0]    i_outside,           // Triangles that can't be seen
    input  wire  [10:0]    i_cut,               // Triangles that had to be cut
    //------------------------------------------//---------------------------------------
    // Sets                                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_swap,              // With i_frame_go: the other set is shown now
    output logic           o_front,             // The set that is shown
    output logic           o_enable,            // CTRL bit 0 in this picture
    //------------------------------------------//---------------------------------------
    // The fog of the set that is shown         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]    o_fog_color,         // FOG_COLOR: {the most, R, G, B}
    output logic [15:0]    o_fog_from,          // FOG_FROM
    output logic [15:0]    o_fog_step,          // FOG_STEP
    //------------------------------------------//---------------------------------------
    // Backdrop                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_back_wr,           // Write
    output logic [8:0]     o_back_adr,          // Line
    output logic [23:0]    o_back_dat,          // {R, G, B}
    //------------------------------------------//---------------------------------------
    // Textures                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_table_wr,          // Write a texture
    output logic [5:0]     o_table_num,         // Which
    output logic [31:0]    o_table_dat,         // TEX_DAT
    output logic           o_color_wr,          // Write a colour of the palette
    output logic [7:0]     o_color_adr,         // Which
    output logic [23:0]    o_color_dat,         // {R, G, B}
    //------------------------------------------//---------------------------------------
    // What happened                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_drawn,             // Pulse: the drawing of a line has ended
    input  wire            i_late,              // With i_drawn: it wasn't finished
    input  wire  [15:0]    i_clocks,            // With i_drawn: clocks it took
    input  wire            i_fetch,             // Pulse: a row is fetched for a texture
    input  wire  [2:0]     i_passed,            // Hidden dots that were passed over
    input  wire            i_bus_error          // Pulse: a read was answered with an error
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int NREG = 32;                   // Words from 0x20 to 0x9C
    localparam int NIRQ = 7;

    // Places in the bank: (offset - 0x20) / 4
    localparam int CTRL      = 0;
    localparam int STATE     = 1;
    localparam int COMMIT    = 2;
    localparam int TRI_A     = 4;
    localparam int TRI_B     = 5;
    localparam int TEX_NUM   = 8;
    localparam int TEX_DAT   = 9;
    localparam int PAL_ADR   = 10;
    localparam int PAL_DAT   = 11;
    localparam int BACK_ADR  = 12;
    localparam int BACK_DAT  = 13;
    localparam int STAT_SET  = 16;
    localparam int STAT_LINE = 17;
    localparam int STAT_LATE = 18;
    localparam int STAT_READS = 19;
    localparam int FOCAL     = 20;
    localparam int MIDDLE    = 21;
    localparam int NEAREST   = 22;
    localparam int RUN       = 23;
    localparam int CUT_STAT  = 24;
    localparam int CUT_A     = 25;
    localparam int CUT_B     = 26;
    localparam int STAT_GEO  = 27;
    localparam int STAT_PASSED = 28;
    localparam int FOG_COLOR = 29;
    localparam int FOG_FROM  = 30;
    localparam int FOG_STEP  = 31;

    localparam logic [11:0] ADR_TRI_B = 12'h034;
    localparam logic [11:0] ADR_RUN   = 12'h07C;
    localparam logic [11:0] ADR_CUT_B = 12'h088;
    localparam logic [31:0] ID  = 32'h5445_0002;                // "TE", version 2: with the geometry unit
    localparam logic [31:0] CAP = {16'd2048, 16'd1024};

    typedef logic [NREG-1:0][31:0] bank_t;
    function automatic bank_t wmask();
        bank_t m = '0;
        m[CTRL]    = 32'h0000_0003;
        m[FOCAL]   = 32'hFFFF_FFFF;
        m[MIDDLE]  = 32'hFFFF_FFFF;
        m[NEAREST] = 32'h0000_FFFF;
        m[FOG_COLOR] = 32'hFFFF_FFFF;
        m[FOG_FROM]  = 32'h0000_FFFF;
        m[FOG_STEP]  = 32'h0000_FFFF;
        return m;
    endfunction
    localparam bank_t WMASK = wmask();

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_free;                 // The set not shown may be written
    logic               r_commit;               // It is complete
    logic               r_ready;                // and worked out
    logic               r_front;                // The set shown
    logic               r_enable;               // CTRL, taken over at i_frame_go
    logic               r_double;
    logic [31:0]        r_wdat;                 // The last access's data
    logic [31:0]        r_tri_a;                // TRI_A
    logic [12:0]        r_wadr;                 // and its address
    logic [3:0]         r_wstrb;                // and its strobes
    logic               r_corner_wr;            // It was a write to a corner
    logic               r_space_wr;             // to one in space
    logic               r_matrix_wr;            // to a matrix
    logic [64:0]        r_queue [0:15];         // Triangles and corners that wait: {corners, TRI_A, TRI_B or RUN}
    logic [3:0]         r_put;                  // The next place
    logic [3:0]         r_take;                 // The oldest
    logic [4:0]         r_wait;                 // How many
    logic [10:0]        r_handed;               // Triangles handed over in this set
    logic [8:0]         r_back_adr;             // BACK_ADR
    logic [5:0]         r_tex_num;              // TEX_NUM
    logic [7:0]         r_pal_adr;              // PAL_ADR
    logic               r_misuse;               // A corner was written while not FREE
    logic [8:0]         r_draw_line;            // The line being drawn
    logic [15:0]        r_slowest;              // This picture's counts so far
    logic [8:0]         r_busiest;
    logic [15:0]        r_lates;
    logic [31:0]        r_reads;
    logic [31:0]        r_passed;
    logic [31:0]        r_stat_passed;
    logic [31:0]        r_stat_reads;           // The last picture's
    logic [31:0]        r_stat_line;
    logic [15:0]        r_stat_late;

    // Combinational signals
    bank_t              c_hw;                   // What the bank reads and doesn't keep
    logic               c_corner;               // The access is to the corners' window
    logic               c_space;                // to the one of corners in space
    logic               c_matrix;               // to the matrices
    logic               c_window;               // to one of the three
    logic               c_window_wr;            // which is written
    logic               c_high;                 // or to nothing
    logic               c_waits;                // What it writes goes to the queue
    logic               c_stall;                // It has to wait
    logic               c_sel;                  // It is for the bank
    logic signed [10:0] c_line;                 // The engine's line that i_line belongs to
    logic signed [10:0] c_draw;                 // The one after
    logic signed [10:0] c_height;
    logic               c_even;                 // The first of its two on the screen
    logic               c_seen;                 // It is one of the picture's
    logic               c_push_tri;             // A triangle comes
    logic               c_push;                 // It or corners to be turned
    logic               c_pop;                  // One is taken
    logic               c_done;                 // The set becomes READY
    logic [NIRQ-1:0]    c_event;                // Interrupt events

    // Wire / connectivity signals
    bank_t              w_reg;                  // The bank's registers
    wire  [NREG-1:0]    w_wr;                   // One of them was written
    wire  [31:0]        w_prdata;
    wire                w_pslverr;
    wire                w_pready;
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused     = &{1'b0, w_reg, w_wr, w_pready};

    // The bus. Above the bank's 4 KB there are only the three windows, all to be written only
    assign c_corner     = i_paddr[15];
    assign c_space      = (i_paddr[15:14] == 2'b01);
    assign c_matrix     = (i_paddr[15:10] == 6'b000100);
    assign c_window     = c_corner || c_space || c_matrix;
    assign c_high       = !c_window && (i_paddr[14:12] != 3'd0);
    assign c_waits      = ({i_paddr[11:2], 2'b00} == ADR_TRI_B) || ({i_paddr[11:2], 2'b00} == ADR_RUN);
    assign c_stall      = i_psel && i_pwrite && !c_window && !c_high && r_free && (r_wait >= 5'd15) && c_waits;
    assign c_sel        = i_psel && !c_window && !c_high && !c_stall;
    assign o_pready     = !c_stall;
    assign o_prdata     = (c_window || c_high) ? '0 : w_prdata;
    assign o_pslverr    = w_pslverr || (i_psel && i_penable && c_high);
    assign c_window_wr  = i_psel && i_penable && i_pwrite && c_window;
    assign o_corner_adr  = r_wadr;
    assign o_corner_dat  = r_wdat;
    assign o_corner_strb = r_wstrb;
    assign o_corner_wr   = r_corner_wr;
    assign o_space_wr    = r_space_wr;
    assign o_matrix_wr   = r_matrix_wr;
    assign o_cut_take    = c_sel && i_penable && !i_pwrite && ({i_paddr[11:2], 2'b00} == ADR_CUT_B);
    assign o_focal       = w_reg[FOCAL];
    assign o_middle      = w_reg[MIDDLE];
    assign o_nearest     = w_reg[NEAREST][15:0];
    assign o_double_set  = w_reg[CTRL][1];

    // The queue
    assign c_push_tri   = w_wr[TRI_B] && r_free;
    assign c_push       = c_push_tri || (w_wr[RUN] && r_free);
    assign c_pop        = o_tri_valid && i_tri_ready;
    assign o_tri_valid  = (r_wait != 5'd0);
    assign {o_tri_run, o_tri_a, o_tri_b} = r_queue[r_take];

    // The sets
    assign c_done       = r_commit && !r_ready && (r_wait == 5'd0) && !i_geo_busy && !i_queued && !i_setup_busy;
    assign o_swap       = i_frame_go && r_ready;
    assign o_front      = r_front;
    assign o_enable     = r_enable;

    // The lines. i_line is -2 or more
    assign o_double     = r_double;
    assign o_last       = r_double ? 10'd319 : 10'd639;
    assign c_height     = r_double ? 11'sd240 : 11'sd480;
    assign c_line       = r_double ? (i_line >>> 1) : i_line;
    assign c_draw       = c_line + 11'sd1;
    assign c_even       = !r_double || !i_line[0];
    assign c_seen       = (c_line >= 0) && (c_line < c_height);
    assign o_new        = i_line_go && c_even;
    assign o_draw_go    = o_new && (c_draw >= 0) && (c_draw < c_height);
    assign o_draw_line  = c_draw[8:0];
    assign o_show_go    = i_line_go && c_seen;

    // The backdrop
    assign o_back_wr    = w_wr[BACK_DAT];
    assign o_back_adr   = r_back_adr;
    assign o_back_dat   = r_wdat[23:0];

    // Textures and palette
    assign o_table_wr   = w_wr[TEX_DAT];
    assign o_table_num  = r_tex_num;
    assign o_table_dat  = r_wdat;
    assign o_color_wr   = w_wr[PAL_DAT];
    assign o_color_adr  = r_pal_adr;
    assign o_color_dat  = r_wdat[23:0];

    // Interrupts, bit 0 first: READY, FREE, LATE, OVER, BUS_ERR, MISUSE, CUT_OVER
    assign c_event      = {i_cut_over, r_misuse || (!r_free && (w_wr[TRI_A] || w_wr[TRI_B] || w_wr[RUN] || w_wr[COMMIT])), i_bus_error, i_over,
                           i_drawn && i_late, o_swap, c_done};

    always_comb begin : HARDWARE_WORDS
        c_hw            = '0;
        c_hw[STATE]     = {28'd0, i_geo_busy || (r_wait != 5'd0), i_setup_busy || i_queued || i_geo_busy || (r_wait != 5'd0), r_ready, r_free};
        c_hw[TRI_A]     = r_tri_a;
        c_hw[BACK_ADR]  = 32'(r_back_adr);
        c_hw[TEX_NUM]   = 32'(r_tex_num);
        c_hw[PAL_ADR]   = 32'(r_pal_adr);
        c_hw[STAT_READS] = r_stat_reads;
        c_hw[STAT_PASSED] = r_stat_passed;
        c_hw[STAT_SET]  = {5'd0, i_kept, 5'd0, r_handed};
        c_hw[STAT_LINE] = r_stat_line;
        c_hw[STAT_LATE] = 32'(r_stat_late);
        c_hw[CUT_STAT]  = 32'(i_cuts);
        c_hw[CUT_A]     = i_cut_a;
        c_hw[CUT_B]     = i_cut_b;
        c_hw[STAT_GEO]  = {5'd0, i_outside, 5'd0, i_cut};
    end : HARDWARE_WORDS

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SETS
        if (!i_rst_n) begin
            r_free   <= 1'b1;
            r_commit <= 1'b0;
            r_ready  <= 1'b0;
            r_front  <= 1'b0;
            r_handed <= '0;
            r_enable <= 1'b0;
            r_double <= 1'b0;
            o_fog_color <= '0;
            o_fog_from  <= '0;
            o_fog_step  <= '0;
        end
        else begin
            if (w_wr[COMMIT] && r_free) begin
                r_free   <= 1'b0;
                r_commit <= 1'b1;
            end
            if (c_done) r_ready <= 1'b1;
            if (c_push_tri && (r_handed != '1)) r_handed <= r_handed + 11'd1;
            if (i_frame_go) begin
                r_enable <= w_reg[CTRL][0];
                r_double <= w_reg[CTRL][1];
            end
            if (o_swap) begin
                r_free   <= 1'b1;
                r_commit <= 1'b0;
                r_ready  <= 1'b0;
                r_front  <= !r_front;
                r_handed <= '0;
                o_fog_color <= w_reg[FOG_COLOR];
                o_fog_from  <= w_reg[FOG_FROM][15:0];
                o_fog_step  <= w_reg[FOG_STEP][15:0];
            end
        end
    end : SETS

    // The bank's o_wr comes a clock after the access, so the data is kept that long
    always_ff @(posedge i_clk) begin : WRITES
        r_wdat  <= i_pwdata;
        r_wadr  <= i_paddr[14:2];
        r_wstrb <= i_pstrb;
        if (c_push) r_queue[r_put] <= {!c_push_tri, r_tri_a, r_wdat};
        if (!i_rst_n) begin
            r_tri_a    <= '0;
            r_back_adr <= '0;
            r_tex_num  <= '0;
            r_pal_adr  <= '0;
            r_misuse   <= 1'b0;
            r_corner_wr <= 1'b0;
            r_space_wr  <= 1'b0;
            r_matrix_wr <= 1'b0;
            r_put      <= '0;
            r_take     <= '0;
            r_wait     <= '0;
        end
        else begin
            r_misuse    <= c_window_wr && !r_free;
            r_corner_wr <= c_window_wr && c_corner && r_free;
            r_space_wr  <= c_window_wr && c_space && r_free;
            r_matrix_wr <= c_window_wr && c_matrix && r_free;
            if (w_wr[TRI_A] && r_free) r_tri_a <= r_wdat;
            if (w_wr[BACK_ADR]) r_back_adr <= r_wdat[8:0];
            else if (o_back_wr) r_back_adr <= r_back_adr + 9'd1;
            if (w_wr[TEX_NUM]) r_tex_num <= r_wdat[5:0];
            else if (o_table_wr) r_tex_num <= r_tex_num + 6'd1;
            if (w_wr[PAL_ADR]) r_pal_adr <= r_wdat[7:0];
            else if (o_color_wr) r_pal_adr <= r_pal_adr + 8'd1;
            if (c_push) r_put  <= r_put + 4'd1;
            if (c_pop)  r_take <= r_take + 4'd1;
            r_wait <= r_wait + 5'(c_push) - 5'(c_pop);
        end
    end : WRITES

    // When a line is cut short, i_drawn comes with the next one's o_draw_go or with i_frame_go
    always_ff @(posedge i_clk) begin : COUNTS
        if (!i_rst_n) begin
            r_draw_line <= '0;
            r_slowest   <= '0;
            r_busiest   <= '0;
            r_lates     <= '0;
            r_stat_line <= '0;
            r_stat_late <= '0;
            r_reads      <= '0;
            r_stat_reads <= '0;
            r_passed      <= '0;
            r_stat_passed <= '0;
        end
        else begin
            if (o_draw_go) r_draw_line <= o_draw_line;
            if (i_drawn && (i_clocks > r_slowest)) begin
                r_slowest <= i_clocks;
                r_busiest <= r_draw_line;
            end
            if (i_drawn && i_late) r_lates <= r_lates + 16'd1;
            r_reads <= r_reads + 32'(i_fetch);
            r_passed <= r_passed + 32'(i_passed);
            if (i_frame_go) begin
                r_reads      <= '0;
                r_passed      <= '0;
                r_stat_passed <= r_passed + 32'(i_passed);
                r_stat_reads <= r_reads + 32'(i_fetch);
                r_stat_line <= (i_drawn && (i_clocks > r_slowest)) ? {7'd0, r_draw_line, i_clocks} : {7'd0, r_busiest, r_slowest};
                r_stat_late <= r_lates + 16'(i_drawn && i_late);
                r_slowest   <= '0;
                r_busiest   <= '0;
                r_lates     <= '0;
            end
        end
    end : COUNTS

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
        .WMASK              ( WMASK             )) // Software-owned bits
    u_apb_register_bank                            //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Reset active-low
        .i_psel             ( c_sel             ), // [I][1]    APB
        .i_penable          ( i_penable         ), // [I][1]
        .i_pwrite           ( i_pwrite          ), // [I][1]
        .i_paddr            ( i_paddr[11:0]     ), // [I][12]
        .i_pwdata           ( i_pwdata          ), // [I][32]
        .i_pstrb            ( i_pstrb           ), // [I][4]
        .o_pready           ( w_pready          ), // [O][1]    Always 1
        .o_prdata           ( w_prdata          ), // [O][32]
        .o_pslverr          ( w_pslverr         ), // [O][1]
        .o_reg              ( w_reg             ), // [O][NREG*32] Software-owned bits
        .o_wr               ( w_wr              ), // [O][NREG] Written, one clock later
        .i_hw               ( c_hw              ), // [I][NREG*32] Hardware-owned bits
        .i_irq_event        ( c_event           ), // [I][NIRQ] Interrupt events
        .o_irq              ( o_irq             )); // [O][1]   Interrupt

endmodule : triangle_engine_regs
`default_nettype wire
