//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_tb.sv
//  Module:      sprite_engine_tb
//  Description:
//      The sprite engine's RTL against its reference model (hvl/c_model, over DPI). Both
//      get the same register writes, memory and raster. Compared are every dot shown, every
//      register read, the interrupts, the table after each list and the list of every line; and
//      for collisions which groups meet on each line, and the groups in each dot of its buffer.
//      Lists are random: straight, woven and wild ones with links, calls, skips, origins and
//      animation, lists that never end or are too long, reads with errors, and lists that
//      aren't loaded in time.
//
//      Two frames in three have likely things in them, sprites with textures of every format
//      or of one colour, half of them scaled, turned or slanted, half of them smooth, with soft
//      edges or with EDGE, and some of them repeating; half of them have an ALPHA under 16, a
//      third ADD, and so have texels and palette entries of their own; a quarter has MESH and a
//      quarter is cut off by a window, which software may move in the middle of the picture; and from
//      half of them to one in sixty are in a collision group. With them are sprites
//      with nothing but clear texels. Textures are random
//      bits; some change between frames, and some can't be read. The display takes dots at its own pace, and at
//      times stops, so that a line is lost. Some lines are cut short: the next one is made to
//      begin at a dot chosen beforehand, and the model is told which. Some frames end early.
//      How long each line takes is held against what the specification's section 10 makes of
//      its sprites, with their reads when memory always takes the same time.
//
//      The other frames have anything in their descriptors, and are compared in the same way.
//
//      With BG_IN a background comes in behind all of this, from a source with a pace of its own that at
//      times stops, so that a line is lost. Its dots have any colour, and any priority or one near that of
//      the frame's sprites. Without BG_IN the source offers its dots all the same, and none may be taken.
//
//      By hand: the clocks, searches and drawing cut short, loading stopped in each clock there
//      is, every format turned by eight angles over each side of the screen, sharp, smooth and
//      with EDGE, smooth sprites at full size against the same ones sharp, layers of every ALPHA
//      with and without ADD on top of each other, each window of every shape that matters, inside
//      and outside, with and without MESH, and moved for each line, boxes and textures that touch
//      or just don't, and every PRI against every priority of a background, by a rule of the bench's
//      own, texels that drive
//      each other out of the cache, steps and places at the ends of their range, and the
//      upright scenes of sprite_engine_budget.py. +BUDGET=<file> runs that script's turned,
//      scaled and smooth scenes in place of all this, and holds each line's clocks against the
//      script's (make budget_check). The AXI memory takes up to eight reads and answers each after 20 to
//      60 clocks, holds back at random and is away at times; or it is slower, or always as
//      fast. +SEED=<n> and +FRAMES=<n> give other and more frames.
//
//      Any sprite may have WAVE, and any a MIX; the line table is filled anew for one frame in three,
//      mostly with a few dots to either side, and software writes to it in the middle of the picture.
//      By hand, and by rules of the bench's own, come a texture that each line moves anywhere on and off the
//      screen, and every MIX.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_tb
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          MAX_SPRITES  = 256,  // As in the RTL
    parameter int          LINE_SPRITES = 128,
    parameter int          LINE_WIDTH   = 640,
    parameter int          CACHE_KB     = 16,
    parameter int          DOT_FIFO     = 64,
    parameter int          POOL         = 65536,    // Bytes of textures
    parameter bit          BG_IN        = 1'b0, // As in the RTL: a background comes in
    parameter int          FRAMES       = 150   // Random frames, without +FRAMES
);
    import sprite_engine_model_pkg::*;

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int SW = $clog2(MAX_SPRITES);
    localparam int LW = $clog2(LINE_SPRITES);

    localparam int unsigned IRQ_STATUS = 'h08;
    localparam int unsigned IRQ_ENABLE = 'h0C;
    localparam int unsigned IRQ_RAW    = 'h10;
    localparam int unsigned CTRL       = 'h20;
    localparam int unsigned LIST_ADR   = 'h24;
    localparam int unsigned SCREEN     = 'h28;
    localparam int unsigned BACKDROP   = 'h2C;
    localparam int unsigned LINE_IRQ   = 'h30;
    localparam int unsigned COLLISION  = 'h34;
    localparam int unsigned WINDOWS    = 'h40;          // Two words each, up to 0x5F
    localparam int unsigned STAT_LIST  = 'h60;
    localparam int unsigned STAT_LINE  = 'h64;
    localparam int unsigned STAT_LOST  = 'h68;
    localparam int unsigned PAL_ADR    = 'h6C;
    localparam int unsigned PAL_DAT    = 'h70;
    localparam int unsigned WAVE_ADR   = 'h74;
    localparam int unsigned WAVE_DAT   = 'h78;

    localparam int unsigned I_LIST     = 'h01;          // Interrupts
    localparam int unsigned I_LINE     = 'h02;
    localparam int unsigned I_FRAME    = 'h04;
    localparam int unsigned I_OVER     = 'h08;
    localparam int unsigned I_LATE     = 'h10;
    localparam int unsigned I_COLL     = 'h20;
    localparam int unsigned I_LIST_ERR = 'h40;
    localparam int unsigned I_BUS_ERR  = 'h80;

    // Textures: a quarter of a gigabyte that starts with POOL bytes of them, and as much again
    // that is never written, so that textures there are clear. No list is ever in either
    localparam int unsigned TEXTURES   = 'h4000_0000;
    localparam int unsigned CLEAR      = 'h5000_0000;

    localparam int CACHE_LINES = 32 * CACHE_KB;
    localparam int READS       = 8;             // On their way, or waiting for their dots
    localparam int NEVER = 1 << 30;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // verilator tracing_off
    // (Verilator 5.020 writes C++ that does not compile for a traced chandle)
    chandle      model;
    // verilator tracing_on
    int          checks;
    int          failed;
    int unsigned seed;

    // The design's ports
    bit                 clk;
    logic               rst_n;
    logic               psel;
    logic               penable;
    logic               pwrite;
    logic [11:0]        paddr;
    logic [31:0]        pwdata;
    logic [3:0]         pstrb;
    wire                pready;
    wire  [31:0]        prdata;
    wire                pslverr;
    wire                irq;
    wire  [31:0]        araddr;
    wire  [3:0]         arlen;
    wire  [2:0]         arsize;
    wire  [1:0]         arburst;
    wire                arvalid;
    logic               arready;
    logic [63:0]        rdata;
    logic [1:0]         rresp;
    logic               rlast;
    logic               rvalid;
    wire                rready;
    logic               frame_go;
    logic               line_go;
    logic signed [10:0] line_no;
    logic               bg_on;
    bit                 next_bg_on;             // From the next frame_go on
    int                 behind_kind;            // What behind() makes. 0: anything, 1: BACKDROP, 2: hand_back
    logic               bg_valid;
    wire                bg_ready;
    logic [23:0]        bg_rgb;
    logic [2:0]         bg_pri;
    wire                pix_valid;
    logic               pix_ready;
    wire  [23:0]        pix_rgb;
    wire                pix_last;

    // Used above the tasks they belong to, and Questa wants them declared first
    int          next_dots;                     // How many dots of it come
    bit          for_tex;                       // The oldest is for a texture
    int unsigned behind_dots [0:LINE_WIDTH-1];  // The line buffer that is shown next, in the model
    int unsigned first;                         // LIST_ADR
    bit          begun;                         // The raster is at line -2 already
    bit          was_loaded;
    int          was_given;
    int          ends;                          // Lists that have ended since the last frame_go
    int          first_reads;                   // Descriptors of the first of them

    // What the bench sees inside the design
    int unsigned        clocks;                 // Since the start
    int unsigned        delivered;              // Descriptors read whole since frame_go
    bit                 loaded;                 // The list has ended since frame_go
    int                 reads_done;             // ... after so many descriptors
    int unsigned        found_at;               // Clock at which the last search ended
    bit                 found;                  // One has since line_go
    int                 idle;                   // Clocks since the raster last moved
    logic [31:0]        pal [0:1023];           // The palette, from the design's writes

    // Memory
    bit [31:0]          mem [int unsigned];     // By word address
    int unsigned        bad_first;              // Lines of 32 bytes that give an error
    int unsigned        bad_last;
    bit                 bad_tex [int unsigned]; // The same, in textures
    int                 speed;                  // 0: as fast as can be, 1: 20 to 60, 2: slow,
                                                // 3: always `delay`, and never holding back
    int                 delay;                  // Clocks to a read's first beat

    // The frame
    int                 height;                 // Its lines
    int                 width;                  // Its dots a line
    int                 times;                  // How often each is shown
    bit                 drawable;               // The model draws it as well
    bit                 tame;                   // Its descriptors have likely things in them
    int                 spare;                  // A palette bank that isn't on screen
    bit                 in_lines;               // The picture is being drawn
    logic [2:0]         main_pri;               // The PRI that most of its sprites have
    int                 crowd;                  // One sprite in so many is in a group
    bit                 lost_known;             // STAT_LOST is of such a frame
    bit                 stats_move;             // Its last line is being drawn

    // What the frames had in them
    int                 n_drawable, n_shown, n_dots, n_cut, n_whole, n_unshown, n_short, n_double, n_timed;
    int                 n_frames, n_sprites, n_lines, n_entries, n_over, n_list_err, n_bus_err;
    int                 n_full, n_endless, n_stopped, n_again, n_off, n_reads, n_writes;
    int                 n_tex_reads, n_tex_bad, n_clocked, n_format [0:4], n_blocks;
    int                 n_smooth, n_smooth_lines, n_smooth_dots, n_split, n_edge, n_apart, n_equal;
    int                 n_see, n_add, n_layers;
    int                 n_group, n_box, n_met, n_apart_, n_flags, n_pair [0:9], n_touch;
    int                 n_mesh, n_inside, n_outside, n_hidden, n_ruled;
    int                 n_wave, n_mixes, n_waved_lines;
    int                 n_bg_off;               // Frames with the background off
    int                 n_back, n_behind, n_starved, n_mixed;
    int                 n_affine, n_wrap, n_turned_lines, n_turned_dots, n_turned_tex;

    //-----------------------------------------------------------------------------------
    // Random numbers, the same in every simulator
    //-----------------------------------------------------------------------------------
    int unsigned rnd_state;
    function automatic int unsigned rnd();
        rnd_state ^= rnd_state << 13;
        rnd_state ^= rnd_state >> 17;
        rnd_state ^= rnd_state << 5;
        return rnd_state;
    endfunction
    function automatic int between(input int low, input int high);
        return low + int'((rnd() >> 4) % (high - low + 1));
    endfunction
    function automatic bit one_in(input int n);
        return between(1, n) == 1;
    endfunction
    // The memory has its own, for it runs beside the test
    int unsigned mem_state;
    // And so has the background, so that without one everything else is as it was
    int unsigned back_state;
    function automatic int unsigned back_rnd();
        back_state ^= back_state << 13;
        back_state ^= back_state >> 17;
        back_state ^= back_state << 5;
        return back_state >> 3;
    endfunction
    function automatic int mem_between(input int low, input int high);
        mem_state ^= mem_state << 13;
        mem_state ^= mem_state >> 17;
        mem_state ^= mem_state << 5;
        return low + int'((mem_state >> 4) % (high - low + 1));
    endfunction

    //-----------------------------------------------------------------------------------
    // Checks
    //-----------------------------------------------------------------------------------
    function automatic void check(input int unsigned got, input int unsigned want,
                                  input string what);
        checks++;
        if (got !== want) begin
            failed++;
            if (failed <= 40)
                $display("[FAIL] frame %0d, clock %0d, %s: got %08x, want %08x",
                         n_frames, clocks, what, got, want);
        end
    endfunction

    // What holds in every clock: only its failures are counted
    function automatic void must(input bit ok, input string what);
        if (!ok) check(0, 1, what);
    endfunction

    //-----------------------------------------------------------------------------------
    // Clock, and what goes on inside
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk = ~clk;

    // The test drives everything a moment after a clock edge, with plain assignments: some
    // versions of Verilator turn an initial block's <= into =
    task automatic tick();
        @(posedge clk);
        #1ns;
    endtask

    always @(posedge clk) begin : WATCH
        clocks <= clocks + 1;
        if (frame_go) begin
            loaded    <= 1'b0;
            delivered <= 0;
        end
        else if (rvalid && rready && rlast && !for_tex) delivered <= delivered + 1;
        if (u_dut.w_list_done) begin
            // With frame_go in the same clock it is the frame before's
            if (!frame_go) loaded <= 1'b1;
            reads_done <= int'(u_dut.u_sprite_engine_list.r_reads);
            check(32'(on_way > 0 && !for_tex), 0, "a read is on its way when LIST comes");
        end
        if (line_go) found <= 1'b0;
        if (u_dut.w_found) begin
            found    <= !line_go;
            found_at <= clocks;
        end
        if (u_dut.w_pal_wr)
            for (int b = 0; b < 4; b++)
                if (u_dut.w_pal_strb[b]) pal[u_dut.w_pal_adr][8*b +: 8] <= 8'({2'b0, u_dut.w_pal_dat} >> 8*b);
        // A list takes at most 4 x MAX_SPRITES reads, and no read takes this long
        idle <= (frame_go || line_go || !rst_n) ? 0 : idle + 1;
        if (idle > 4 * MAX_SPRITES * 1000) begin
            $display("SIMULATION FAIL: a list that never ends to load, in frame %0d", n_frames);
            $finish;
        end
    end : WATCH

    //-----------------------------------------------------------------------------------
    // The background's source, for a design with BG_IN: a line's dots from the first one, each when it
    // likes. When a line or a frame begins it drops what is left and starts anew. A dot that stands
    // waits to be taken; while none does there is anything on its wires. Without BG_IN it offers
    // dots all the same, and the design must not take one
    //-----------------------------------------------------------------------------------
    typedef logic [26:0] back_t [0:LINE_WIDTH-1];   // {priority, R, G, B}
    back_t       next_back;                     // Behind the line that the next line_go shows,
    back_t       next_again;                    // and behind it when it is shown a second time
    int          next_bg_stop;                  // The source gives this many and no more
    back_t       given_back;
    back_t       given_again;
    int          given;                         // Dots taken from it so far
    int          given_width;
    int          given_dots;                    // The line has so many
    int          bg_stop;
    int          bg_pace;                       // As the display's; 3: only when it is asked for a dot
    int unsigned bg_state;

    function automatic void source();           // In each clock, before the display
        automatic bit stands_ = bg_valid && !bg_ready && !line_go && !frame_go;
        automatic int n;
        if (bg_ready) must(BG_IN, "a background is taken without BG_IN");
        if (bg_valid && bg_ready) given++;
        must(given <= given_dots, "a dot of the background too many");
        if (BG_IN && bg_on) must(given >= taken && given <= taken + 4, "dots of the background and dots shown");
        if (!bg_on) must(!bg_ready, "a dot of a background that is off is taken");
        if (frame_go) bg_on <= next_bg_on;
        if (line_go || frame_go) begin
            given       = 0;
            given_width = width;
            given_dots  = line_go ? next_dots : 0;
            given_back  = next_back;
            given_again = next_again;
            bg_stop     = next_bg_stop;
        end
        bg_state ^= bg_state << 13;
        bg_state ^= bg_state >> 17;
        bg_state ^= bg_state << 5;
        if (!stands_) begin
            bg_valid <= (given < bg_stop) &&
                        ((bg_pace == 0) || (bg_pace == 1 && bg_state[9:8] != 0) ||
                         (bg_pace == 2 && bg_state[9:8] == 0) || (bg_pace == 3 && bg_ready));
            n = given % given_width;            // Past the line's end it goes on, and isn't asked
            {bg_pri, bg_rgb} <= (given / given_width == 0) ? given_back[n] : given_again[n];
        end
    endfunction
    // What isn't valid isn't there
    wire [23:0] w_bg_rgb = bg_valid ? bg_rgb : 24'(bg_state);
    wire [2:0]  w_bg_pri = bg_valid ? bg_pri : 3'(bg_state >> 24);

    //-----------------------------------------------------------------------------------
    // The display: takes the dots, each at its own pace, and holds them against the model's
    //-----------------------------------------------------------------------------------
    typedef logic [23:0] line_t [0:LINE_WIDTH-1];
    line_t       next_rgb;                      // The line that the next line_go shows
    int          next_stop;                     // The display takes this many and no more
    line_t       shown_rgb;                     // The line being shown
    int          shown_line;
    int          shown_width;
    int          shown_dots;
    int          shown_stop;
    bit          shown_known;                   // Its colours can be compared
    int          taken;                         // Dots taken so far
    int          pace;                          // 0: every clock, 1: as it likes, 2: one in four,
                                                // 3: only when it has seen that a dot is there
    int unsigned pace_state;
    bit          was_there;                     // A dot stood and wasn't taken
    logic [24:0] was_dot;
    int          may_wipe;                      // Clocks for which a buffer may be wiped
    logic [23:0] seen_rgb [0:63][0:63];         // The upper left corner of the design's picture
    logic [23:0] seen_again [0:63][0:63];       // The same when its lines are shown a second time,
    bit          again_differs;                 // for they may have another background then
    int          since_line;                    // Clocks since line_go
    int          first_dot;                     // At this one the line's first dot was there
    int          last_dot;                      // and at this one its last was taken

    always @(posedge clk) begin : DISPLAY
        if (!rst_n) begin
            taken      = 0;
            shown_dots = 0;
            was_there  = 1'b0;
            may_wipe   = NEVER;
            given      = 0;
            given_dots = 0;
            given_width = 1;
            bg_stop    = NEVER;
            bg_valid   <= 1'b0;
            bg_on      <= 1'b1;
            bg_state   = seed * 32'hD6E8_FEB9 + 32'd1;
        end
        else begin
            source();
            since_line++;
            if (pix_valid && first_dot == 0) first_dot = since_line;
            must(!u_dut.w_hold || may_wipe > 0, "a wipe that isn't needed, or too long a one");
            if (may_wipe > 0) may_wipe--;
            if (was_there) begin
                must(pix_valid, "a dot was taken back");
                must({pix_last, pix_rgb} == was_dot, "a dot changed while it waited");
            end
            if (pix_valid && pix_ready) begin
                must(taken < shown_dots, "a dot too many");
                if (taken < shown_dots) begin
                    automatic int x = taken % shown_width;
                    if (shown_line >= 0 && shown_line < 64 && x < 64 && taken >= shown_width)
                        seen_again[shown_line][x] = pix_rgb;
                    if (shown_known && !(again_differs && taken >= shown_width)) begin
                        check({pix_rgb}, {shown_rgb[x]}, $sformatf("dot %0d", x));
                        n_dots++;
                        if (shown_line < 64 && x < 64) seen_rgb[shown_line][x] = pix_rgb;
                    end
                    must(pix_last == (x == shown_width - 1), "the line's last dot");
                end
                taken++;
                last_dot = since_line;
            end
            was_there = pix_valid && !pix_ready;
            was_dot   = {pix_last, pix_rgb};
            if (line_go || frame_go) begin
                // The line before is over, whatever of it hasn't been taken. Only then is there
                // something to wipe, or when a frame begins
                if (frame_go || taken < shown_dots) may_wipe = width;
                if (taken < shown_dots) n_unshown++;
                else if (shown_dots > 0) n_shown++;
                was_there   = 1'b0;
                taken       = 0;
                since_line  = 0;
                first_dot   = 0;
                shown_rgb   = next_rgb;
                shown_line  = int'(line_no);
                shown_width = width;
                shown_dots  = line_go ? next_dots : 0;
                shown_stop  = next_stop;
                shown_known = drawable;
            end
        end
        pace_state ^= pace_state << 13;
        pace_state ^= pace_state >> 17;
        pace_state ^= pace_state << 5;
        pix_ready <= (taken < shown_stop) &&
                     ((pace == 0) || (pace == 1 && pace_state[9:8] != 0) || (pace == 2 && pace_state[9:8] == 0) ||
                      (pace == 3 && pix_valid));
    end : DISPLAY

    // All of the line has been taken, or as much as the display wants
    function automatic bit all_shown();
        automatic int n = taken + int'(pix_valid && pix_ready);
        return n >= shown_dots || n >= shown_stop || (BG_IN && bg_on && n >= bg_stop);
    endfunction

    //-----------------------------------------------------------------------------------
    // The drawing: how far it is, and how long it takes
    //-----------------------------------------------------------------------------------
    int          draw_line;                     // The line that the next line_go draws, or -1
    int          drawing;                       // The one being drawn
    bit          drawing_last;                  // It is the frame's last
    int          written;                       // Dots of it that have been through
    bit          writing;                       // One is written in this clock
    bit          drawn;                         // The line has been drawn
    int          since;                         // Clocks since line_go, this one included
    bit          held;                          // The drawing had to wait for a wipe
    int          settled_line;                  // Its number, when its flags are to be looked at,
    int          settled_width;                 // and its dots: the test may be at the next frame's
    int unsigned slowest;                       // This frame's busiest line
    int unsigned busiest;
    int unsigned stat_line;                     // What STAT_LINE has to be
    int          next_expected;                 // Clocks for the next line; 0: not known
    bit          next_reading;                  // It has to read textures
    int          expected;                      // The same for this one
    bit          reading;
    logic [3:0]  next_flags [0:LINE_WIDTH-1];   // The groups in each dot of the next line drawn,
    logic [9:0]  next_pairs;                    // and which of them meet in it
    bit          next_known;                    // The model has drawn it too
    logic [3:0]  want_flags [0:LINE_WIDTH-1];   // The same for this one
    logic [3:0]  settled_flags [0:LINE_WIDTH-1];
    logic [9:0]  want_pairs;
    bit          want_known;
    logic [9:0]  got_pairs;                     // What the design has given out so far
    bit          settled;                       // Its last dot was written in the clock before,
    bit          settled_side;                  // into this buffer
    logic [3:0]  seen_flags [0:63][0:63];       // The upper left corner of the design's flags
    logic [9:0]  seen_pairs [0:63];             // And its first lines' pairs

    always @(posedge clk) begin : DRAWING
        if (!rst_n) begin
            drawing   = -1;
            drawn     = 1'b1;
            writing   = 1'b0;
            stat_line = 0;
            settled   = 1'b0;
        end
        else begin
            // The line's flags as they are in its buffer, before the first of them is cleared. A line
            // without sprites is over before its buffer has been wiped, if it had to be
            if (settled && !u_dut.u_sprite_engine_line.r_wipe[settled_side]) begin
                for (int x = 0; x < settled_width; x++) begin
                    automatic logic [3:0] flags;
                    flags = settled_side ? u_dut.u_sprite_engine_line.gen_buffer[1].u_buffer.mem[x][40:37]
                                         : u_dut.u_sprite_engine_line.gen_buffer[0].u_buffer.mem[x][40:37];
                    check(32'(flags), 32'(settled_flags[x]), $sformatf("groups in dot %0d of line %0d", x, settled_line));
                    if (settled_line < 64 && x < 64) seen_flags[settled_line][x] = flags;
                    n_flags++;
                end
                settled = 1'b0;
            end
            got_pairs |= u_dut.w_pairs;
            if (u_dut.w_drawn) begin
                if (want_known) begin
                    check(32'(got_pairs), 32'(want_pairs), $sformatf("groups that meet on line %0d", drawing));
                    if (drawing < 64) seen_pairs[drawing] = got_pairs;
                    if (got_pairs != 0) n_met++; else n_apart_++;
                    for (int i = 0; i < 10; i++) n_pair[i] += int'(got_pairs[i]);
                    settled      = !frame_go;
                    settled_side = u_dut.u_sprite_engine_line.r_side;
                    settled_line = drawing;
                    settled_width = width;
                    settled_flags = want_flags; // For the next line may begin in this very clock
                end
                must(drawing >= 0 && !drawn, "a line has been drawn that isn't there");
                drawn = 1'b1;
                check(32'(u_dut.w_clocks), since, "clocks counted");
                if (!u_dut.w_draw_late && !held && expected > 0) begin
                    check(since, expected, $sformatf("clocks for line %0d", drawing));
                    if (reading) n_clocked++; else n_timed++;
                end
                if (since > slowest) begin
                    slowest = since;
                    busiest = drawing;
                end
                if (drawing_last) stat_line = busiest << 16 | slowest;
            end
            if (u_dut.w_hold || u_dut.w_clearing) held = 1'b1;
            if (line_go || frame_go) begin
                must(frame_go || drawn, "a line went by without having been drawn");
                drawing = line_go ? draw_line : -1;
                drawing_last = (drawing == height - 1);
                drawn   = (drawing < 0);
                expected = next_expected;
                reading  = next_reading;
                want_flags = next_flags;
                want_pairs = next_pairs;
                want_known = next_known && line_go && draw_line >= 0;
                got_pairs  = '0;
                written = 0;
                writing = 1'b0;
                since   = 0;
                held    = 1'b0;
                if (frame_go) slowest = 0;
                if (frame_go) busiest = 0;
            end
            else begin
                written += int'(writing);
                writing = u_dut.u_sprite_engine_line.r_dot_valid[3];    // In the next clock
            end
            if (since < 65_535) since++;        // STAT_LINE's largest
        end
    end : DRAWING

    // A sprite's dots on the screen
    function automatic int left_of(input int sprite, input int line);     // Moved by the line table
        return int'(signed'(16'(sprite_engine_table(model, sprite, 2)))) +
               (sprite_engine_table(model, sprite, 3)[31] ? sprite_engine_shift(model, line) : 0);
    endfunction
    function automatic int dots_of(input int sprite, input int line);
        automatic int x = left_of(sprite, line);
        automatic int e = x + int'(sprite_engine_table(model, sprite, 3) & 1023) + 1;
        return (e < width ? e : width) - (x > 0 ? x : 0);
    endfunction

    // What the cache line of a sprite's dots depends on
    typedef struct {
        int unsigned ctrl;
        int unsigned adr;
        int unsigned row;
        int          x;
        int          y;
        int          w;                         // Of the texture, less one
        int          h;
        longint      a, b, c, d, u0, v0;
    } place_t;
    function automatic longint step_of(input int sprite, input int w);
        return longint'(signed'(22'(sprite_engine_table(model, sprite, w))));
    endfunction
    function automatic place_t place_of(input int sprite, input int line);
        automatic int unsigned xy   = sprite_engine_table(model, sprite, 2);
        automatic int unsigned size = sprite_engine_table(model, sprite, 5);
        place_of.ctrl = sprite_engine_table(model, sprite, 0);
        place_of.adr  = sprite_engine_table(model, sprite, 4);
        place_of.row  = sprite_engine_table(model, sprite, 6) & 'hFFFF;
        place_of.x    = left_of(sprite, line);
        place_of.y    = int'(signed'(16'(xy >> 16)));
        place_of.w    = int'(size & 1023);
        place_of.h    = int'(size >> 16 & 1023);
        place_of.a    = step_of(sprite, 8);
        place_of.b    = step_of(sprite, 9);
        place_of.c    = step_of(sprite, 10);
        place_of.d    = step_of(sprite, 11);
        place_of.u0   = longint'(signed'(sprite_engine_table(model, sprite, 12)));
        place_of.v0   = longint'(signed'(sprite_engine_table(model, sprite, 13)));
    endfunction

    // Whether MESH or its window hides a dot (section 6), with the windows that the model has in
    // the clock in which the line begins
    typedef int unsigned windows_t [0:7];
    function automatic bit hidden(input int unsigned ctrl, input windows_t win, input int x, input int y);
        automatic int unsigned low = win[2*ctrl[23:22]], high = win[2*ctrl[23:22]+1];
        automatic bit in_ = x >= int'(low[9:0]) && x <= int'(high[9:0]) &&
                            y >= int'(low[25:16]) && y <= int'(high[25:16]);
        return (ctrl[15] && (x + y) % 2 != 0) || (ctrl[24] && in_ == ctrl[25]);
    endfunction

    // The lines of the cache that a dot's texels are in, by which of the four kept lines each
    // goes to, or -1: section 10. gives: whether any of its texels is in the texture
    typedef longint four_t [0:3];
    task automatic cache_lines(input place_t s, input int line, input int n, output four_t want, output bit gives);
        automatic longint dx = longint'((s.x < 0 ? -s.x : 0) + n);
        automatic longint dy = longint'(line - s.y);
        automatic longint at [2];               // U and V
        automatic int     size [2];
        automatic longint whole [4];            // Columns, then rows
        automatic bit     in_ [4];
        automatic bit     near_ = 1'b1;         // The nearest texel is in the texture
        automatic bit     smooth = s.ctrl[26], wrap = s.ctrl[12], edge_ = s.ctrl[27] && smooth && !wrap;
        automatic int     bits = 4 << s.ctrl[9:8];
        automatic int     wide = bits > 8 ? 4 : 8, high = 256 / bits / wide;
        want    = '{-1, -1, -1, -1};
        gives   = 1'b0;
        at[0]   = s.u0 + s.a * dx + s.b * dy;
        at[1]   = s.v0 + s.c * dx + s.d * dy;
        size[0] = s.w;
        size[1] = s.h;
        for (int a = 0; a < 2; a++) begin
            automatic longint nearest = at[a] >>> 16;
            if (nearest < 0 || nearest > longint'(size[a])) near_ = 1'b0;
            if (smooth) at[a] -= 'h8000;
            for (int j = 0; j < 2; j++) begin
                automatic longint t = (at[a] >>> 16) + longint'(j);
                in_[2*a+j] = wrap || edge_ || (t >= 0 && t <= longint'(size[a]));
                if (wrap) t &= longint'(size[a]);
                else if (edge_) t = t < 0 ? 0 : t > longint'(size[a]) ? longint'(size[a]) : t;
                whole[2*a+j] = s.ctrl[5+a] ? longint'(size[a]) - t : t;
                if (j == 1 && smooth && at[a][15:8] == 0) in_[2*a+1] = 1'b0;
            end
            if (!smooth) in_[2*a+1] = 1'b0;
        end
        if (edge_ && !near_) return;
        for (int i = 0; i < 4; i++) if (in_[i%2] && in_[2+i/2]) begin
            automatic int tu = int'(whole[i%2]), tv = int'(whole[2+i/2]);
            automatic int rows = s.ctrl[11] ? high : 1;
            automatic longint tex;
            automatic int k;
            gives = 1'b1;
            if (s.ctrl[10:8] > 3'd3) continue;
            tex = line_of(s, bits, wide, high, tu, tv);
            // By the lowest bits of its row and of its line; but where a texture repeats, the
            // right or lower one of two that aren't neighbours goes where the other doesn't
            k = 2 * (tv / rows % 2) + int'(tex & 1);
            if (wrap && i/2 == 1 && apart(int'(at[1] >>> 16), size[1]))
                k = 2 * (1 - int'(whole[2]) / rows % 2) + int'(k[0]);
            if (wrap && i%2 == 1 && apart(int'(at[0] >>> 16), size[0]))
                k = (k & 2) + 1 - int'(line_of(s, bits, wide, high, int'(whole[0]), tv) & 1);
            // By their lowest bits alone these two would have had the same place
            if (want[k ^ 1] >= 0 && want[k ^ 1] != tex && ((want[k ^ 1] ^ tex) & 1) == 0) n_apart++;
            must(want[k] == -1 || want[k] == tex, "the bench: two lines in one place");
            want[k] = tex;
        end
    endtask
    function automatic bit apart(input int texel, input int size);
        return ((texel + 1) & size) != (texel & size) + 1;
    endfunction
    function automatic longint line_of(input place_t s, input int bits, input int wide, input int high,
                                       input int tu, input int tv);
        automatic int unsigned adr;             // It goes round at the end of memory
        if (!s.ctrl[11]) adr = (s.adr & ~32'd7) + 32'(tv) * (s.row & ~32'd7) + 32'(tu * bits / 8);
        else             adr = (s.adr & ~32'd31) + 32'(tv / high) * (s.row & ~32'd31) + 32'(tu / wide * 32);
        return longint'(adr >> 5);
    endfunction

    // Clocks from line_go to a line's last dot, by section 10. Setup takes eight clocks a sprite
    // and is two sprites ahead at most; the walk takes one a dot and one between sprites. Six
    // clocks on, a dot is split into steps, one for each line that isn't among the four kept
    // ones, at least one; two clocks later each goes into the FIFO, eight reads ahead of what
    // leaves it at most. From there a step takes one clock and the gap between two sprites four.
    // A dot that is hidden needs no line but takes its step all the same.
    // `tags` follows the cache's. After a line that was cut short they aren't known, nor is the
    // time of one that reads
    longint      tags [0:CACHE_LINES-1];
    bit          tags_known;
    int          stood_from [0:15];             // When each of the last steps waited to go into the
    int          stood_to   [0:15];             // FIFO, up to the clock in which it went
    int          split_from [0:15];             // And when each of the last dots waited for its own
    int          split_to   [0:15];             // last step
    function automatic bit stands(input int clock);
        stands = 1'b0;
        foreach (stood_to[i]) if (clock >= stood_from[i] && clock < stood_to[i]) stands = 1'b1;
    endfunction
    function automatic bit halts(input int clock);
        halts = stands(clock);
        foreach (split_to[i]) if (clock >= split_from[i] && clock < split_to[i]) halts = 1'b1;
    endfunction
    task automatic line_clocks(input int line, output int clocks_, output bit reads_);
        automatic int n     = sprite_engine_find(model, line, -1);
        automatic int start = 1 - 8;            // Reading of a sprite begins
        automatic int go    = -4;               // The walk takes it
        automatic int gone  = -4;               // It took the one before
        automatic int walk  = -4;               // The last dot walked
        automatic int left  = -4;               // The last step that left the FIFO
        automatic int asked = 0;                // The last read asked for
        automatic int came  = 0;                // Its last beat
        automatic int reads = 0;
        automatic int steps_ = 0, waits = 0, splits = 0;
        automatic bit left_first = 1'b1;        // The next step is its sprite's first
        automatic int leave [] = new [DOT_FIFO];    // When the last so many steps left it
        automatic int kept  [READS];            // And those that had missed
        automatic four_t four = '{-1, -1, -1, -1};  // The lines kept beside the cache
        automatic windows_t win;
        foreach (win[i]) void'(sprite_engine_read(model, WINDOWS + 32'(4 * i), win[i]));
        foreach (stood_to[i]) stood_to[i] = -100;
        foreach (split_to[i]) split_to[i] = -100;
        for (int i = 0; i < n; i++) begin
            automatic int     ready, sprite;
            automatic place_t place;
            start = start + 8 > gone + 1 ? start + 8 : gone + 1;
            ready = (start + 10 > go ? start + 10 : go) + 1;
            gone  = go;
            go    = ready > walk + 1 ? ready : walk + 1;
            walk  = go;
            sprite = sprite_engine_find(model, line, i);
            place  = place_of(sprite, line);
            if (place.x != int'(signed'(16'(sprite_engine_table(model, sprite, 2))))) n_waved_lines++;
            if (place.ctrl[7]) n_turned_lines++;
            if (place.ctrl[26]) n_smooth_lines++;
            for (int d = 0; d < dots_of(sprite, line); d++) begin
                automatic four_t want;
                automatic bit    gives;
                automatic int    look, step, last_;
                if (hidden(place.ctrl, win, (place.x > 0 ? place.x : 0) + d, line)) begin
                    want  = '{-1, -1, -1, -1};
                    gives = 1'b0;
                    n_hidden++;
                end
                else cache_lines(place, line, d, want, gives);
                n_turned_dots  += int'(place.ctrl[7]);
                n_turned_tex   += int'(place.ctrl[7] && gives);
                n_smooth_dots  += int'(place.ctrl[26]);
                // The walk stands still while a dot before waits, and so does this dot in the
                // clocks that it takes to get there
                walk++;
                while (halts(walk)) walk++;
                look = walk;
                for (int clocked = 0; clocked < 6; look++) clocked += int'(!halts(look));
                step  = look;
                last_ = 0;                      // Its last step
                for (int k = 0; k < 4; k++) if (want[k] >= 0 && want[k] != four[k]) last_ = k;
                for (int k = 0; k <= last_; k++) begin
                    automatic bit     fetch = want[k] >= 0 && want[k] != four[k];
                    automatic longint tex   = want[k];
                    automatic bit     miss  = fetch && tags[int'(tex % CACHE_LINES)] != tex;
                    automatic int     at, put, late;
                    if (!fetch && k != last_) continue;
                    while (stands(step)) step++;
                    if (k == last_ && step > look) begin
                        split_from[splits % 16] = look;
                        split_to[splits % 16]   = step;
                        splits++;
                        n_split++;
                    end
                    at = step;
                    for (int clocked = 0; clocked < 2; at++) clocked += int'(!stands(at));
                    step++;
                    put = at;
                    if (steps_ >= DOT_FIFO && leave[steps_ % DOT_FIFO] + 1 > put) put = leave[steps_ % DOT_FIFO] + 1;
                    if (miss && reads >= READS && kept[reads % READS] + 1 > put) put = kept[reads % READS] + 1;
                    if (put > at) begin
                        stood_from[waits % 16] = at;
                        stood_to[waits % 16]   = put;
                        waits++;
                    end
                    late = left + (d == 0 && i > 0 && left_first ? 5 : 1);
                    left_first = 1'b0;
                    if (put + 1 > late) late = put + 1;
                    if (fetch) four[k] = tex;
                    if (miss) begin
                        tags[int'(tex % CACHE_LINES)] = tex;
                        asked = put + 1 > asked + 1 ? put + 1 : asked + 1;
                        came  = (asked + 2 + delay > came + 1 ? asked + 2 + delay : came + 1) + 3;
                        if (came + 1 > late) late = came + 1;
                        kept[reads % READS] = late;
                        reads++;
                    end
                    left = late;
                    leave[steps_ % DOT_FIFO] = left;
                    steps_++;
                end
            end
            left_first = 1'b1;
        end
        clocks_ = n == 0 ? 1 : left + 14;
        if (clocks_ > 65_535) clocks_ = 65_535; // STAT_LINE's largest
        reads_  = reads > 0;
        if (reads_ && speed != 3) clocks_ = 0;
        if (!tags_known) for (int i = 0; i < n && clocks_ != 0; i++)
            if ((sprite_engine_table(model, sprite_engine_find(model, line, i), 0) >> 8 & 7) < 4) clocks_ = 0;
    endtask

    //-----------------------------------------------------------------------------------
    // The memory: answers in order, and counts each read's delay from its own address
    //-----------------------------------------------------------------------------------
    typedef struct {
        int unsigned adr;
        int          beats;
        int unsigned due;                       // Clock of its first beat at the earliest
        int          bad_beat;                  // This beat of four has the error, if there is one
    } burst_t;
    burst_t      bursts [$];                    // Taken and not over, the oldest first
    int          on_way;                        // How many
    int          beat;
    int          away;                          // Clocks for which no address is taken
    bit          was_waiting;                   // ARVALID stood without ARREADY
    int unsigned was_adr;

    function automatic logic [31:0] word(input int unsigned adr);
        return mem.exists(adr >> 2) ? mem[adr >> 2] : 32'd0;
    endfunction

    always @(posedge clk) begin : MEMORY
        if (!rst_n) begin
            arready     <= 1'b0;
            rvalid      <= 1'b0;
            rdata       <= '0;
            rresp       <= '0;
            rlast       <= 1'b0;
            was_waiting <= 1'b0;
            away        <= 0;
            beat        = 0;
            bursts.delete();
        end
        else begin
            // The address channel's rules, and those of section 9
            if (was_waiting) begin
                check(32'(arvalid), 1, "ARVALID was taken back");
                check(araddr, was_adr, "ARADDR changed while it waited");
            end
            was_waiting <= arvalid && !arready;
            was_adr     <= araddr;
            if (rvalid && rready) begin
                rvalid <= 1'b0;
                if (rlast) begin
                    void'(bursts.pop_front());
                    beat = 0;
                end
            end
            if (arvalid && arready) begin
                automatic burst_t b;
                automatic bit     tex = (arlen == 4'd3);
                b.adr   = araddr;
                b.beats = int'(arlen) + 1;
                b.bad_beat = mem_between(0, 3);
                b.due   = clocks + ((speed == 0) ? 1 : (speed == 1) ? mem_between(20, 60) :
                                    (speed == 2) ? mem_between(60, 300) : delay);
                check({araddr[5] && !tex, araddr[4:0], arlen, 1'b0, arsize, 2'b0, arburst},
                      {6'd0, tex ? 4'd3 : 4'd7, 1'b0, 3'd3, 2'b0, 2'b01}, "the burst");
                must(tex ? on_way < READS && (on_way == 0 || for_tex) : on_way == 0,
                     "more reads than may be on their way");
                bursts.push_back(b);
                if (tex) n_tex_reads++;
            end
            if (away > 0) away <= away - 1;
            else if (speed inside {1, 2} && mem_between(1, 200) == 1) away <= mem_between(1, 200);
            arready <= (speed inside {0, 3}) || (away == 0 && mem_between(1, 3) != 1);

            if (bursts.size() > 0 && (!rvalid || rready) && beat < bursts[0].beats) begin
                if ((clocks >= bursts[0].due) && ((speed inside {0, 3}) || mem_between(1, 5) != 1)) begin
                    automatic int unsigned a = bursts[0].adr + 32'(8 * beat);
                    automatic bit bad = ((a >> 5) >= bad_first && (a >> 5) <= bad_last) || bad_tex.exists(a >> 5);
                    rvalid <= 1'b1;
                    rdata  <= {word(a + 4), word(a)};
                    if (beat % 4 != bursts[0].bad_beat && mem_between(0, 1) == 1) bad = 1'b0;
                    rresp  <= bad ? (mem_between(0, 1) == 1 ? 2'b10 : 2'b11) : 2'b00;
                    rlast  <= (beat == bursts[0].beats - 1);
                    beat++;
                end
            end
        end
        on_way  <= bursts.size();
        for_tex <= bursts.size() > 0 && bursts[0].beats == 4;
    end : MEMORY

    // A word of memory for both
    task automatic poke(input int unsigned adr, input int unsigned data);
        mem[adr >> 2] = data;
        sprite_engine_poke(model, adr, data);
    endtask

    //-----------------------------------------------------------------------------------
    // APB, on both
    //-----------------------------------------------------------------------------------
    task automatic apb(input bit wr, input int unsigned adr, input int unsigned data,
                       input int unsigned strobes, output int unsigned got, output bit err);
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = wr;
        paddr   = 12'(adr);
        pwdata  = data;
        pstrb   = wr ? 4'(strobes) : 4'd0;
        tick();
        penable = 1'b1;
        @(negedge clk);
        check(32'(pready), 1, "no wait states");
        got     = prdata;
        err     = pslverr;
        tick();
        psel    = 1'b0;
        penable = 1'b0;
    endtask

    task automatic write(input int unsigned adr, input int unsigned data, input int unsigned strobes = 15);
        int unsigned got;
        bit          err;
        apb(1'b1, adr, data, strobes, got, err);
        check(32'(!err), sprite_engine_write(model, adr, data, strobes), $sformatf("PSLVERR, write %03x", adr));
        n_writes++;
    endtask

    task automatic read(input int unsigned adr);
        int unsigned got, want, mask;
        bit          err;
        int          mapped;
        apb(1'b0, adr, 0, 0, got, err);
        mapped = sprite_engine_read(model, adr, want);
        mask   = '1;
        case (adr & 'hFFC)
            IRQ_STATUS: mask = compared();
            IRQ_RAW:    mask = 0;               // The model has no clocks, so no such moment
            STAT_LINE:  want = stat_line;       // Nor any here
            STAT_LOST:  mask = lost_known ? '1 : 'hFFFF_0000;
            default:    ;
        endcase
        check(32'(!err), mapped, $sformatf("PSLVERR, read %03x", adr));
        check(got & mask, want & mask, $sformatf("read %03x", adr));
        n_reads++;
    endtask

    // Interrupts that both have
    function automatic int unsigned compared();
        return drawable ? 'hFF : 'hFF & ~(I_LATE | I_COLL);
    endfunction

    // The interrupts, and the pin
    task automatic check_status(input string when_);
        int unsigned got, want, enabled, mask;
        bit          err;
        mask = compared();
        void'(sprite_engine_read(model, IRQ_STATUS, want));
        void'(sprite_engine_read(model, IRQ_ENABLE, enabled));
        apb(1'b0, IRQ_STATUS, 0, 0, got, err);
        // When line -2 has stopped the list, the model hasn't had that line yet, and line 0 may
        // have too many sprites
        if (begun) want |= got & I_OVER;
        check(got & mask, want & mask, {"IRQ_STATUS ", when_});
        check(got & ~mask, 0, {"other interrupts ", when_});
        check(32'(irq), 32'((want & enabled & mask) != 0), {"the interrupt pin ", when_});
    endtask

    // An ALPHA: opaque in half of all cases, at times 0
    function automatic logic [4:0] level();
        return one_in(12) ? 5'd0 : one_in(2) ? 5'(between(16, 31)) : 5'(between(1, 15));
    endfunction

    // A palette entry: some are added, and entries differ in how much of what is behind they show
    function automatic int unsigned palette_entry();
        return {2'(rnd()), one_in(4), level(), 24'(rnd())};
    endfunction

    // A shift of the line table: a few dots mostly, at times none, or anything up to the largest
    function automatic int unsigned wave_word();
        automatic int unsigned by = one_in(6) ? 0 : one_in(8) ? between(-LINE_WIDTH - 20, LINE_WIDTH + 20) : between(-12, 12);
        return one_in(20) ? rnd() : (rnd() & ~32'h7FF) | (by & 32'h7FF);
    endfunction

    // A line for LINE_IRQ. The lowest ten bits of lines -2 and -1 are 1022 and 1023
    function automatic int unsigned likely_line();
        return one_in(4) ? between(1021, 1023) : between(0, sprite_engine_height(model));
    endfunction

    // A clip window: most are somewhere on the screen, some of them one dot wide or high, some reach
    // past its edges, some end before they start, and some are anything
    task automatic window(input int n);
        automatic int x0 = between(0, width - 1), y0 = between(0, height - 1);
        automatic int x1 = one_in(8) ? x0 : between(x0, one_in(3) ? 1023 : width - 1);
        automatic int y1 = one_in(8) ? y0 : between(y0, one_in(3) ? 1023 : height - 1);
        if (one_in(4)) x0 = 0;
        if (one_in(3)) y0 = 0;
        if (one_in(12)) x1 = x0 - 1;
        if (one_in(12)) y1 = y0 - 1;
        write(WINDOWS + 32'(8 * n),     one_in(20) ? rnd() : {6'(rnd()), 10'(y0), 6'(rnd()), 10'(x0)});
        write(WINDOWS + 32'(8 * n + 4), one_in(20) ? rnd() : {6'(rnd()), 10'(y1), 6'(rnd()), 10'(x1)});
    endtask

    // Anything software might do. The model is done with a list, a search or a line at once,
    // so while one goes on the interrupts are left alone, and in the last line the counts
    task automatic traffic(input bit working);
        int unsigned adr, data, strobes;
        adr     = one_in(12) ? rnd() & 'hFFF : 4 * between(0, 32) + between(0, 3);
        data    = one_in(3) ? rnd() & 'h03FF_03FF : rnd();
        strobes = one_in(3) ? between(0, 15) : 15;
        if (one_in(4)) adr = PAL_DAT;
        if (one_in(6)) adr = BACKDROP;
        if (one_in(6)) adr = one_in(3) ? WAVE_ADR : WAVE_DAT;
        if (one_in(5)) adr = WINDOWS + 32'(4 * between(0, 7));
        if (one_in(2)) begin
            if (!(working && (adr & 'hFFC) == IRQ_STATUS) &&
                !(stats_move && (adr & 'hFFC) inside {COLLISION, STAT_LIST, STAT_LINE, STAT_LOST})) read(adr);
        end
        else begin
            if ((adr & 'hFFC) == LINE_IRQ) data = likely_line();
            if ((adr & 'hFE0) == WINDOWS && !one_in(6))
                data = {6'(rnd()), 10'(between(0, height)), 6'(rnd()), 10'(between(0, width))};
            if ((adr & 'hFFC) == WAVE_DAT) data = wave_word();
            if ((adr & 'hFFC) == PAL_DAT) begin
                // While it is on screen only a bank that isn't is written, and none when any may be
                if (in_lines) write(PAL_ADR, 32'(16 * spare + between(0, 15)));
                if (in_lines && !tame) adr = PAL_ADR;
                data = palette_entry();
            end
            if (!(working && (adr & 'hFFC) == IRQ_STATUS)) write(adr, data, strobes);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The raster
    //-----------------------------------------------------------------------------------
    task automatic pulse_frame();
        int unsigned control_, screen;
        tick();
        // What this frame has, for the bench's own watching
        void'(sprite_engine_read(model, CTRL, control_));
        void'(sprite_engine_read(model, SCREEN, screen));
        times    = control_[1] ? 2 : 1;
        width    = int'(screen[9:0]) + 1 > LINE_WIDTH ? LINE_WIDTH : int'(screen[9:0]) + 1;
        if (behind_kind == 0) next_bg_on = back_rnd() % 4 != 0;
        if (BG_IN) sprite_engine_background_on(model, int'(next_bg_on));
        n_bg_off += int'(!next_bg_on);
        frame_go = 1'b1;
        tick();
        frame_go = 1'b0;
    endtask

    // What is behind line n, for the design and the model. Anything, with priorities about those of the
    // frame's sprites; or what a test by hand wants there: the backdrop's colour, or a picture
    logic [26:0] hand_back [0:63][0:63];
    logic [26:0] hand_again [0:63][0:63];
    task automatic behind(input int n);
        int unsigned back, colour;
        automatic bit rough = back_rnd() % 4 != 0;
        if (!BG_IN || n < 0 || n >= height) return;
        void'(sprite_engine_read(model, BACKDROP, back));
        colour = back_rnd();
        for (int x = 0; x < width; x++) begin
            automatic int unsigned c = back_rnd();
            if (rough || c % 16 == 0) colour = c >> 2;
            case (behind_kind)
                0:       next_back[x] = {c[20] ? 3'(32'(main_pri) + c[22:21] - 1) : c[23:21],
                                         c[27:24] == 0 ? 24'hFF_FFFF : c[27:24] == 1 ? 24'd0 : colour[23:0]};
                1:       next_back[x] = {3'd0, back[23:0]};
                default: next_back[x] = hand_back[n % 64][x % 64];
            endcase
            next_again[x] = (behind_kind == 2) ? hand_again[n % 64][x % 64] : next_back[x];
            sprite_engine_background(model, x, n, 32'(next_back[x][23:0]), int'(next_back[x][26:24]));
        end
        n_back += width;
    endtask

    task automatic model_line(input int n);
        behind(n);
        sprite_engine_line_go(model, n);
        // A dot that sprites were drawn in and the background hides, or shows through
        if (BG_IN && next_bg_on && drawable && n >= 0 && n < height)
            for (int x = 0; x < width; x++) begin
                automatic int unsigned dot = behind_dots[x];
                if (dot[16] && dot[11:9] < next_back[x][26:24]) n_behind++;
                else if (dot[16] && dot[8:0] != 9'd256) n_mixed++;
            end
        for (int x = 0; x < width; x++) behind_dots[x] = (BG_IN) ? sprite_engine_drawn(model, x, 1) : 0;
    endtask

    // Line n is shown and n + 1 drawn; the model has had its line_go. now: in this very clock
    task automatic pulse_line(input int n, input bit now = 1'b0);
        if (!now) tick();
        next_dots = (n >= 0) ? times * width : 0;
        if (drawable && n >= 0)
            for (int x = 0; x < width; x++) next_rgb[x] = 24'(sprite_engine_shown(model, x));
        draw_line = (n >= -1 && n + 1 < height) ? n + 1 : -1;
        next_known = drawable && draw_line >= 0;
        if (next_known) begin
            next_pairs = 10'(sprite_engine_pairs(model));
            for (int x = 0; x < width; x++) next_flags[x] = 4'(sprite_engine_drawn(model, x, 1) >> 12);
        end
        line_go = 1'b1;
        line_no = 11'(n);
        tick();
        line_go = 1'b0;
        line_no = 11'(rnd());                  // It counts in that clock only
    endtask
    task automatic wait_loaded();
        tick();
        while (!loaded) tick();
        tick();
    endtask

    //-----------------------------------------------------------------------------------
    // Textures
    //-----------------------------------------------------------------------------------
    // Any bits will do for a texture. As ARGB8888 a quarter is clear, a quarter opaque, and some
    // have an alpha next to one of these or to the half, where 255 becomes 256 begins
    function automatic int unsigned texture_word();
        case (between(0, 7))
            0, 1:    return {8'h00, 24'(rnd())};
            2, 3:    return {8'hFF, 24'(rnd())};
            4:       return {one_in(2) ? 8'(between(1, 3)) : one_in(2) ? 8'(between(126, 129)) : 8'hFE, 24'(rnd())};
            default: return rnd();
        endcase
    endfunction

    // Before a frame: some of the texels change, and another bank of the palette is kept for traffic
    task automatic new_textures();
        repeat (between(0, 1000)) poke(TEXTURES + 32'(4 * between(0, POOL / 4 - 1)), texture_word());
        spare = between(0, 63);
    endtask

    // Words 4 to 7, 14 and 15 of a sprite that is drawn. ctrl is its CTRL
    task automatic texture(input int unsigned adr, input int unsigned ctrl, input int unsigned box);
        automatic int bits = 4 << ctrl[9:8];
        automatic int wide = one_in(3) ? between(0, 70) : int'(box[9:0]) + between(0, 9);
        automatic int high = one_in(3) ? between(0, 45) : int'(box[25:16]) + between(0, 9);
        automatic int unsigned tex = TEXTURES + (rnd() % 32'(POOL));
        automatic int unsigned row, bank, step;
        if (wide > 1023 || one_in(40)) wide = 1023;
        if (high > 1023 || one_in(40)) high = 1023;
        if (ctrl[12] && !one_in(5)) begin       // What repeats should be a power of two
            wide = (1 << between(0, one_in(9) ? 10 : 6)) - 1;
            high = (1 << between(0, one_in(9) ? 10 : 6)) - 1;
        end
        // Its own width in bytes, or something else; the bits that don't count are random
        row = 32'((wide + 1) * bits / 8 + 7) & ~32'd7;
        if (ctrl[11]) row = 32'(((wide + 8) / (bits > 8 ? 4 : 8)) * 32);
        if (one_in(3)) row = 32'(between(0, 700));
        row |= rnd() & (ctrl[11] ? 31 : 7);
        if (one_in(30)) row = rnd() & 'hFFFF;
        // Over the end of memory. Lists may be there, and are as good a texture as any
        if (one_in(30)) tex = 32'd0 - 32'(between(8, 2000));
        bank = 32'(between(0, 63));
        while (ctrl[8] ? ((spare - int'(bank)) & 63) < 16 : spare == int'(bank)) bank = 32'(between(0, 63));
        step = one_in(2) ? rnd() & 'hFFF : 32'd0;
        poke(adr + 16, tex);
        poke(adr + 20, {6'(rnd()), 10'(high), 6'(rnd()), 10'(wide)});
        poke(adr + 24, {10'(rnd()), 6'(bank), 16'(row)});
        poke(adr + 56, step);
    endtask

    // Words 8 to 13 of a sprite with AFFINE that is drawn: sizes, turns, slants, any small steps,
    // and the ends of the range. The upper ten bits of a step don't count and are random
    function automatic int unsigned step_word(input longint step);
        return {10'(rnd()), 22'(step)};
    endfunction
    function automatic longint any_step();
        case (between(0, 9))
            0:       return 64'h1F_FFFF;                    // Just under 32
            1:       return -64'h20_0000;                   // -32
            2:       return 0;
            3:       return longint'(between(-1, 1));
            4:       return one_in(2) ? 64'h1_0000 : -64'h1_0000;
            5:       return one_in(2) ? 64'h8000 : -64'h8000;
            6:       return longint'(signed'(22'(rnd())));
            default: return longint'(between(-150000, 150000));
        endcase
    endfunction
    // A place in 16.16 that is `texel`, or just before or behind where one begins
    function automatic longint place_in(input int texel);
        case (between(0, 3))
            0:       return longint'(texel) <<< 16;
            1:       return (longint'(texel) <<< 16) - 1;
            2:       return (longint'(texel) <<< 16) + 'hFFFF;
            default: return (longint'(texel) <<< 16) + longint'(between(0, 'hFFFF));
        endcase
    endfunction
    function automatic int unsigned word_of(input longint value);     // In 32 bits, or as near as can be
        if (value > longint'(2147483647)) return 32'h7FFF_FFFF;        // Signed, unlike 64'h7FFF_FFFF
        if (value < -longint'(2147483647) - 1) return 32'h8000_0000;
        return 32'(value);
    endfunction
    task automatic steps(input int unsigned adr, input longint a, input longint b, input longint c,
                         input longint d, input longint u0, input longint v0);
        poke(adr + 32, step_word(a));
        poke(adr + 36, step_word(b));
        poke(adr + 40, step_word(c));
        poke(adr + 44, step_word(d));
        poke(adr + 48, word_of(u0));
        poke(adr + 52, word_of(v0));
    endtask
    // About the middle of the texture and the box, as in section 5
    task automatic turn(input int unsigned adr, input real degrees, input real across, input real down,
                        input real slant);
        automatic int unsigned box  = word(adr + 12), size = word(adr + 20);
        automatic real         t    = degrees * 3.14159265358979 / 180.0;
        automatic longint a = longint'($rtoi($floor($cos(t) / across * 65536.0 + 0.5)));
        automatic longint b = longint'($rtoi($floor(($sin(t) / across + slant) * 65536.0 + 0.5)));
        automatic longint c = longint'($rtoi($floor(-$sin(t) / down * 65536.0 + 0.5)));
        automatic longint d = longint'($rtoi($floor($cos(t) / down * 65536.0 + 0.5)));
        automatic longint w = longint'(box[9:0]), h = longint'(box[25:16]);
        steps(adr, a, b, c, d, ((longint'(size[9:0]) + 1) <<< 15) - (a * w + b * h) / 2,
              ((longint'(size[25:16]) + 1) <<< 15) - (c * w + d * h) / 2);
    endtask
    task automatic affine(input int unsigned adr);
        automatic int unsigned box = word(adr + 12), size = word(adr + 20);
        automatic int bw = int'(box[9:0]) + 1, bh = int'(box[25:16]) + 1;
        automatic int tw = int'(size[9:0]) + 1, th = int'(size[25:16]) + 1;
        automatic longint a, b, c, d;
        automatic int dx, dy;
        case (between(0, 9))
            0, 1: begin                         // The whole texture onto the box, mirrored at times
                a = longint'((tw <<< 16) / bw);
                d = longint'((th <<< 16) / bh);
                b = one_in(4) ? (longint'(tw) <<< 16) - a / 2 : a / 2;
                c = one_in(4) ? (longint'(th) <<< 16) - d / 2 : d / 2;
                steps(adr, b > a ? -a : a, 0, 0, c > d ? -d : d, b, c);
            end
            2, 3, 4: turn(adr, one_in(3) ? 45.0 * between(0, 7) : real'(between(0, 359)),
                          2.0 ** (real'(between(-24, 24)) / 10.0), 2.0 ** (real'(between(-24, 24)) / 10.0),
                          one_in(3) ? real'(between(-20, 20)) / 10.0 : 0.0);
            default: begin                      // Any steps, so that some dot in the box has a texel
                {a, b, c, d} = {any_step(), any_step(), any_step(), any_step()};
                dx = between(0, bw - 1);
                dy = between(0, bh > 40 ? 40 : bh - 1);
                steps(adr, a, b, c, d,
                      place_in(one_in(3) ? tw * between(0, 1) : between(0, tw - 1)) - a * dx - b * dy,
                      place_in(one_in(3) ? th * between(0, 1) : between(0, th - 1)) - c * dx - d * dy);
            end
        endcase
    endtask

    //-----------------------------------------------------------------------------------
    // The table and the lists
    //-----------------------------------------------------------------------------------
    // The words of the table that drawing needs; the loader has used up the others
    function automatic bit kept_word(input int w);
        return w == 0 || (w >= 2 && w <= 13);
    endfunction

    function automatic void check_table();
        automatic int n = sprite_engine_table_size(model);
        check(32'(u_dut.w_count), n, "sprites in the table");
        for (int s = 0; s < n; s++)
            for (int w = 0; w < 14; w++)
                if (kept_word(w))
                    check(32'(u_dut.u_sprite_engine_find.u_table.mem[8*s + w/2] >> (32 * (w % 2))),
                          sprite_engine_table(model, s, w), $sformatf("sprite %0d, word %0d", s, w));
        n_sprites += n;
        if (n == MAX_SPRITES) n_full++;
    endfunction

    // A line's list, in the design's memory; then some of it through the port that drawing
    // will use, on a second search unit that is given all that the design's own is
    logic          rd_odd;
    logic [LW-1:0] rd_place;
    logic [2:0]    rd_beat;
    wire  [LW:0]   rd_kept;
    wire  [10:0]   rd_shift;
    wire  [63:0]   rd_dat;
    wire  [2:0]    rd_said;
    wire  [LW:0]   rd_said_kept;

    task automatic check_list(input int line);
        int n;
        n = sprite_engine_find(model, line, -1);
        check(32'(found), 1, "the search has ended");
        check(32'(u_dut.u_sprite_engine_find.r_kept[line % 2]), n, $sformatf("sprites on line %0d", line));
        for (int i = 0; i < n; i++)
            check(32'(u_dut.u_sprite_engine_find.u_lists.mem[(line % 2) * (1 << LW) + i]),
                  sprite_engine_find(model, line, i), $sformatf("line %0d, place %0d", line, i));
        n_lines++;
        n_entries += n;
        if (n > 0) begin
            automatic int place = between(0, n - 1);
            automatic int b = between(0, 6);
            rd_odd   = line[0];
            rd_place = LW'(place);
            rd_beat  = 3'(b);
            tick();
            rd_place = LW'(rnd());             // The next read may follow at once
            rd_beat  = 3'(rnd());
            tick();                             // Two clock edges after the address
            for (int w = 2 * b; w < 2 * b + 2; w++)
                if (kept_word(w))
                    check(32'(rd_dat >> (32 * (w % 2))),
                          sprite_engine_table(model, sprite_engine_find(model, line, place), w),
                          "a word through the drawing's port");
            check(32'(rd_kept), n, "the count through the drawing's port");
            check(32'(signed'(rd_shift)), sprite_engine_shift(model, line), "the shift through the drawing's port");
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Lists
    //-----------------------------------------------------------------------------------
    int unsigned pool;                          // Where its descriptors are
    int          slots;                         // How many places there are

    function automatic int unsigned slot(input int n);
        return pool + 32'(64 * n);
    endfunction

    function automatic int unsigned place16();  // An x and a y, mostly on the screen
        automatic int x = between(-80, LINE_WIDTH + 40);
        automatic int y = one_in(3) ? between(0, 7) : between(-40, height + 10);
        if (one_in(8)) x = width - between(0, 3);
        if (one_in(20)) x = one_in(2) ? between(-32768, -32700) : between(32700, 32767);
        if (one_in(20)) y = one_in(2) ? between(-32768, -32700) : between(32700, 32767);
        return {16'(y), 16'(x)};
    endfunction

    // A descriptor of 16 random words, its sizes and places likely ones
    task automatic descriptor(input int unsigned adr, input int unsigned ctrl, input int unsigned link);
        int unsigned box;
        for (int w = 4; w < 16; w++) poke(adr + 32'(4 * w), rnd());
        poke(adr, ctrl);
        poke(adr + 4, (link & ~32'd63) | (rnd() & 63));
        poke(adr + 8, (ctrl & 3) == 1 && !one_in(4) ? {16'(between(-20, 20)), 16'(between(-60, 60))} : place16());
        box = one_in(8) ? rnd() : {6'(rnd()), 10'(between(0, 40)), 6'(rnd()), 10'(between(0, 63))};
        if (tame && one_in(4)) box[9:0] = 10'(between(0, LINE_WIDTH - 1));
        poke(adr + 12, box);
        if (tame) begin
            automatic bit clear_ = ctrl[31];    // control() says so
            if (!clear_ && one_in(2)) poke(adr, ctrl | 32'h8000_0000);
            if (clear_) begin
                // Nothing but clear texels, whatever the animation; the rest is anything. The largest
                // texture and the last of 16 pictures still end before lists may begin
                poke(adr + 16, CLEAR | (rnd() & 'h03FF_FFFF));
                poke(adr + 20, one_in(3) ? {6'(rnd()), 10'(between(0, 45)), 6'(rnd()), 10'(between(0, 70))}
                                         : rnd() | 'h03FF_03FF);
                poke(adr + 28, rnd());
                poke(adr + 56, rnd() & 'h007F_FFFF);
            end
            else begin
                texture(adr, ctrl, box);
                if (ctrl[7]) affine(adr);
                poke(adr + 28, {3'(rnd()), level(),
                                one_in(3) ? 24'h80_8080 : one_in(8) ? 24'd0 : {shade(), shade(), shade()}});
            end
            if ((ctrl & 7) == 0) begin
                if (ctrl[10:8] < 3'd5) n_format[ctrl[10:8]] += int'(!clear_);
                n_blocks += int'(!clear_ && ctrl[11] && !ctrl[10]);
                n_affine += int'(!clear_ && ctrl[7]);
                n_wrap   += int'(!clear_ && ctrl[12]);
                n_smooth += int'(!clear_ && ctrl[26]);
                n_edge   += int'(!clear_ && ctrl[26] && ctrl[27]);
                n_add    += int'(!clear_ && ctrl[14]);
                n_wave   += int'(!clear_ && box[31]);
                n_mixes  += int'(!clear_ && word(adr + 28)[31:29] != 3'd0);
                n_mesh    += int'(!clear_ && ctrl[15]);
                n_inside  += int'(!clear_ && ctrl[24] && !ctrl[25]);
                n_outside += int'(!clear_ && ctrl[24] && ctrl[25]);
                n_group   += int'(!clear_ && ctrl[21:19] inside {[1:4]});
                n_box     += int'(!clear_ && ctrl[21:19] inside {[1:4]} && (word(adr + 28) >> 24 & 31) == 0);
                n_see    += int'(!clear_ && (word(adr + 28) >> 24 & 31) inside {[1:15]});
            end
        end
    endtask

    function automatic logic [7:0] shade();
        case (between(0, 9))
            0:       return 8'd0;
            1:       return 8'(between(63, 65));
            2:       return 8'(between(126, 129));
            default: return 8'(rnd());
        endcase
    endfunction

    // CTRL: random, with the fields that the loader looks at given
    function automatic int unsigned control(input int kind, input bit skip, input int jump);
        automatic int unsigned c = rnd() & ~32'h0000_071F;
        automatic int unsigned format = one_in(tame ? 80 : 300) ? between(5, 7) : between(0, 4);
        if (tame) begin
            automatic bit clear_ = (format < 4) && one_in(6);
            // A quarter has MESH and a quarter a window. Bit 31, which doesn't count, says that the
            // texture is to be clear
            if (!clear_) begin
                c = c & ~32'h8038_0000;
                if (one_in(2)) c &= ~32'h0000_8000;
                if (one_in(2)) c &= ~32'h0100_0000;
                if (!one_in(3)) c &= ~32'h0000_4000;
                // Beneath a dot that something shows through only sprites of its own PRI are drawn
                if (!one_in(4)) c = c & ~32'h0007_0000 | 32'(main_pri) << 16;
                if (!one_in(4)) c &= ~32'h0000_1000;
                if (one_in(crowd))  c |= 32'(between(1, 4)) << 19;
                else if (one_in(4)) c |= 32'(between(5, 7)) << 19;  // In none, like 0
            end
            else c = (c & ~32'h0000_2000) | 32'h8000_0000;      // Index 0 stays clear
        end
        return c | format << 8 | jump << 3 | 32'(skip) << 2 | kind;
    endfunction

    // One after the other, some of them origins or skipped
    task automatic straight_list(input int n);
        for (int i = 0; i < n; i++)
            descriptor(slot(i), control(one_in(10) ? 1 : 0, one_in(8), 0), rnd());
        descriptor(slot(n), control(one_in(12) ? 3 : 2, one_in(4), between(0, 3)), rnd());
    endtask

    // The same in random places, by links, with calls to lists of parts that return
    task automatic woven_list(input int n);
        int places [];
        int parts, at;
        places = new [slots];
        foreach (places[i]) places[i] = i;
        for (int i = slots - 1; i > 0; i--) begin
            automatic int j = between(0, i);
            automatic int t = places[i];
            places[i] = places[j];
            places[j] = t;
        end
        // Lists of parts: up to three, from the end of the places
        parts = slots / 2;
        for (int p = 0; p < 3; p++) begin
            for (int i = 0; i < 4; i++)
                descriptor(slot(places[parts + 4 * p + i]), control(one_in(6) ? 1 : 0, one_in(6), i == 3 ? 3 : 1),
                           slot(places[parts + 4 * p + (i + 1) % 4]));
            // Now and then a call inside a call, whose return address replaces the first
            if (one_in(4))
                descriptor(slot(places[parts + 4 * p + 1]), control(0, 0, 2),
                           slot(places[parts + 4 * between(0, 2)]));
        end
        at = places[0];
        first = slot(at);
        for (int i = 0; i < n && i < parts - 1; i++) begin
            automatic bit call = one_in(5) && at < slots - 1;
            if (call) begin
                // A call returns to the next 64 bytes, so what follows has to be there: a
                // skipped descriptor whose link goes on with the list
                automatic int over = at + 1;
                descriptor(slot(at), control(one_in(3) ? 1 : 0, one_in(5), 2),
                           slot(places[parts + 4 * between(0, 2)]));
                descriptor(slot(over), control(0, 1, 1), slot(places[i + 1]));
            end
            else descriptor(slot(at), control(one_in(10) ? 1 : 0, one_in(8), 1), slot(places[i + 1]));
            at = places[i + 1];
        end
        descriptor(slot(at), control(2, 0, 0), rnd());
    endtask

    // Any descriptor may do anything: many of these never end. In half of them nearly
    // every descriptor is skipped, so that the table isn't full first
    task automatic wild_list();
        automatic bit lazy  = one_in(2);
        automatic bit ends_ = one_in(2);
        for (int i = 0; i < slots; i++)
            descriptor(slot(i), control(ends_ && one_in(60) ? between(2, 3) : one_in(5) ? 1 : 0,
                                        lazy ? !one_in(40) : one_in(3), between(0, 3)),
                       slot(between(0, slots - 1)));
    endtask

    task automatic random_list();
        int n;
        slots = 2 * MAX_SPRITES + 32;
        pool  = {12'(rnd()), 20'd0} + 32'(64 * between(0, 1000));
        if (pool[31:29] == CLEAR[31:29]) pool[31] = 1'b1;
        if (one_in(6)) pool = 32'd0 - 32'(64 * between(1, slots));     // Over the end of memory
        first = pool;
        // A return can lead to a place that the list doesn't use. No other frame's descriptor is there
        if (tame) for (int i = 0; i <= slots; i++) descriptor(slot(i), control(2, 0, 0), rnd());
        n     = one_in(3) ? between(0, 12) : between(0, MAX_SPRITES);
        if (one_in(6)) n = between(MAX_SPRITES - 4, MAX_SPRITES + 24);
        case (between(0, 5))
            0, 1:    straight_list(n);
            2, 3, 4: woven_list(one_in(2) ? n : MAX_SPRITES);
            default: begin
                wild_list();
                first = slot(between(0, slots - 1));
            end
        endcase
        // Half a descriptor that can't be read
        bad_first = '1;
        bad_last  = 0;
        sprite_engine_good_memory(model);
        bad_tex.delete();
        if (one_in(4)) begin
            automatic int unsigned a = slot(between(0, one_in(2) ? slots - 1 : 5)) + 32'(32 * between(0, 1));
            bad_first = a >> 5;
            bad_last  = a >> 5;
            sprite_engine_bad_memory(model, a, 32);
        end
        // And some texels that can't
        if (tame && one_in(4)) begin
            repeat (between(1, 20)) begin
                automatic int unsigned a = TEXTURES + (rnd() % 32'(POOL) & ~32'd31);
                bad_tex[a >> 5] = 1'b1;
                sprite_engine_bad_memory(model, a, 32);
            end
            n_tex_bad++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // A frame
    //-----------------------------------------------------------------------------------
    task automatic settings();
        int unsigned w;
        height = one_in(25) ? between(200, 1024) : between(1, 50);
        w      = one_in(3) ? rnd() : one_in(8) ? between(0, 7) : 32'(LINE_WIDTH - 1);
        write(SCREEN, {6'(rnd()), 10'(height - 1), 6'(rnd()), 10'(w)});
        width  = int'(w & 1023) + 1 > LINE_WIDTH ? LINE_WIDTH : int'(w & 1023) + 1;
        write(CTRL, (rnd() & ~32'd3) | 32'(one_in(4)) << 1 | 32'(!one_in(12)));
        write(LINE_IRQ, likely_line());
        for (int i = 0; i < 4; i++) if (!one_in(4)) window(i);
        write(IRQ_ENABLE, rnd());
        if (one_in(2)) write(BACKDROP, rnd());
        if (one_in(2)) write(IRQ_STATUS, rnd());
        if (one_in(3)) begin
            automatic int from = one_in(2) ? 0 : between(0, height - 1);
            write(WAVE_ADR, 32'(from));
            for (int i = from; i < height; i++) write(WAVE_DAT, wave_word());
        end
        repeat (2) tick();                      // The last word is in the table by then
    endtask

    // A place in a line's drawing for the next line to begin at: after so many dots, counted
    // over all its sprites. The model is told. It has to come late enough for the search, for
    // the buffer to be wiped and for the checks of that line
    task automatic choose_cut(input int line, output int cut, output bit whole);
        int n, total, least, at, s;
        n     = sprite_engine_find(model, line, -1);
        total = 0;
        for (int i = 0; i < n; i++) total += dots_of(sprite_engine_find(model, line, i), line);
        least = (width > MAX_SPRITES ? width : MAX_SPRITES) + 60;
        cut   = 0;
        whole = 1'b0;
        if (total < least) return;
        cut   = one_in(6) ? total : between(least, total);
        whole = (cut == total);
        // Sprite and dot; at times just where one ends
        at = cut;
        for (s = 0; s < n; s++) begin
            automatic int d = dots_of(sprite_engine_find(model, line, s), line);
            if (at < d) break;
            at -= d;
        end
        if (at > 0 && cut - at >= least && one_in(3)) begin
            cut -= at;
            at   = 0;
        end
        sprite_engine_cut(model, line, s, at);
    endtask

    // Nothing that belongs to this line is still going on
    function automatic bit quiet(input int n);
        return (n + 2 >= height || found || u_dut.w_found) && (drawn || u_dut.w_drawn) && all_shown() &&
               since > width + 1 && since > MAX_SPRITES + 4;
    endfunction

    // The lines and the counts; the model has had its frame_go
    task automatic lines();
        int unsigned status, earlier;
        int          stop_after;                // The frame ends early, after this line
        int          cut;                       // Dots of the line drawn after which it is cut, or 0
        bit          whole;                     // They are all of them
        bit          after_cut;                 // The line before was cut
        bit          now;                       // The next line begins in this very clock
        stop_after = (drawable && height > 3 && one_in(12)) ? between(-2, height - 3) : NEVER;
        pace       = between(0, 3);
        bg_pace    = int'(back_rnd() % 4);
        now        = 1'b0;
        cut        = 0;
        in_lines   = 1'b1;
        for (int n = -2; n < height; n++) begin
            automatic int unsigned went;
            after_cut = (cut > 0);
            cut   = 0;
            whole = 1'b0;
            if (drawable && !begun && n >= -1 && n + 1 < height && stop_after == NEVER && one_in(3))
                choose_cut(n + 1, cut, whole);
            void'(sprite_engine_read(model, IRQ_STATUS, earlier));
            model_line(n);
            next_stop = (n >= 0 && one_in(15)) ? between(0, times * width - 1) : NEVER;
            next_bg_stop = (BG_IN && next_bg_on && n >= 0 && back_rnd() % 15 == 0) ? int'(back_rnd() % 32'(times * width)) : NEVER;
            if (next_bg_stop != NEVER) n_starved++;
            next_expected = 0;
            if (drawable && n >= -1 && n + 1 < height) line_clocks(n + 1, next_expected, next_reading);
            if (cut > 0) tags_known = 1'b0;     // How far it got ahead isn't known
            if (after_cut) next_expected = 0;   // Its dots wait for what the last line asked for
            stats_move = (n + 2 == height);
            if (!begun) pulse_line(n, now);     // stopped_frame has given line -2 already
            begun = 1'b0;
            went  = clocks;
            if (n % 4 == 0) for (int i = between(0, 2); i > 0; i--) traffic(1'b1);
            if (cut > 0) begin
                // The model has said LATE already, so the interrupts wait for the next line
                while (!found && n + 2 < height) tick();
                if (n + 2 < height) check_list(n + 2);
                must(written + int'(writing) < cut, "the bench came too late to cut the line");
                while (written + int'(writing) < cut) tick();
                // At a sprite's end the next dot is five clocks away
                if (whole && one_in(2)) repeat (between(1, 3)) tick();
                check(32'(since > width + 1 && since > MAX_SPRITES + 4), 1, "no line is too short");
                now = 1'b1;
                if (whole) n_whole++; else n_cut++;
                continue;
            end
            if (n == stop_after && one_in(2)) begin
                // The frame ends while this line is still being shown and the next one drawn
                while (!found) tick();
                repeat (between(0, 40)) tick();
                // The model has drawn all of that line. If this raised BUS_ERR, the design gets as far
                void'(sprite_engine_read(model, IRQ_STATUS, status));
                if ((status & ~earlier & I_BUS_ERR) != 0) while (!drawn) tick();
                // It may go on for a while, and the memory's pace and the textures are the next frame's from here
                // on, so neither its clocks nor its groups are known any more
                expected   = 0;
                want_known = 1'b0;
                n_short++;
                return;
            end
            now = one_in(2);
            while (!quiet(n)) tick();
            if (now && n + 1 < height && n != stop_after) continue;
            now = 1'b0;
            tick();
            stats_move = 1'b0;
            if (n % 4 == 1) for (int i = between(0, 2); i > 0; i--) traffic(1'b0);
            if (n + 2 < height) begin
                check_list(n + 2);
                check(32'(int'(found_at) - int'(went) <= int'(u_dut.w_count) + 4), 1, "a search's clocks");
            end
            else check(32'(found), 0, "no search past the last line");
            check_status("after a line");
            if (n == stop_after) begin
                n_short++;
                return;
            end
        end
        lost_known = 1'b1;
        read(STAT_LIST);
        read(STAT_LINE);
        read(STAT_LOST);
        read(COLLISION);
        read('h38);
        void'(sprite_engine_read(model, IRQ_STATUS, status));
        if ((status & I_OVER) != 0) n_over++;
        write(IRQ_STATUS, 'hFF);
        check_status("after it was cleared");
    endtask

    // A frame begins, and with it an empty cache
    task automatic cut_lines();
        in_lines   = 1'b0;
        tags_known = 1'b1;
        foreach (tags[i]) tags[i] = -1;
    endtask

    task automatic count_status();
        int unsigned status;
        void'(sprite_engine_read(model, IRQ_STATUS, status));
        if ((status & I_LIST_ERR) != 0) n_list_err++;
        if ((status & I_BUS_ERR) != 0) n_bus_err++;
    endtask

    task automatic random_frame();
        int unsigned control_;
        bit          on;
        case (between(0, 11))
            0, 1:       speed = 0;
            2, 3, 4, 5: speed = 3;
            6:          speed = one_in(2) ? 2 : 1;
            default:    speed = 1;
        endcase
        delay = one_in(4) ? between(1, 60) : one_in(3) ? 25 : one_in(2) ? 30 : 39;
        tame     = !one_in(3);
        in_lines = 1'b0;
        settings();
        if (tame) new_textures();
        main_pri = 3'(rnd());
        case (between(0, 4))
            0, 1:    crowd = 2;
            2:       crowd = 5;
            3:       crowd = 15;                // So that some groups don't meet in all of the frame
            default: crowd = 60;
        endcase
        random_list();
        write(LIST_ADR, first | (rnd() & 63));
        void'(sprite_engine_read(model, CTRL, control_));
        on = control_[0];
        n_drawable  += int'(tame);
        n_double += int'(control_[1]);
        if (on && one_in(5))
            stopped_frame(one_in(3), one_in(4) ? between(0, 60) : between(0, 40 * MAX_SPRITES));
        else begin
            pulse_frame();
            sprite_engine_frame_go(model, -1);
            cut_lines();
            if (on) begin
                while (!loaded) begin
                    if (one_in(3)) traffic(1'b1);
                    else repeat (between(1, 300)) if (!loaded) tick();
                end
                if (reads_done >= 4 * MAX_SPRITES) n_endless++;
            end
            else begin
                n_off++;
                repeat (between(1, 100)) tick();
            end
        end
        repeat (2) tick();
        count_status();
        check_status("after the list");
        check_table();
        lines();
        n_frames++;
    endtask

    // The list isn't loaded when the first line begins, or when the next frame does. The
    // model is told how many descriptors were, and that is held against what memory gave.
    task automatic stopped_frame(input bit again, input int after);
        automatic int limit;
        automatic int given;
        automatic bit by_itself;                // The list's end was there when the pulse came
        pulse_frame();
        repeat (after) if (!loaded) tick();
        if (again) begin
            pulse_frame();
            by_itself = was_loaded || u_dut.w_list_done;
            // The first list's end comes a read later at most, and then the second begins
            limit = -1;
            if (!was_loaded) begin
                given = was_given;
                tick();
                while (ends == 0) tick();
                if (!by_itself) begin
                    limit = first_reads;
                    check(32'(limit == given || limit + 1 == given), 1, "descriptors used before the next frame");
                    n_again++;
                end
            end
            sprite_engine_frame_go(model, limit);
            sprite_engine_frame_go(model, -1);
            cut_lines();
            while (ends < (was_loaded ? 1 : 2)) tick();
        end
        else begin
            pulse_line(-2);
            begun = 1'b1;
            by_itself = was_loaded || u_dut.w_list_done;
            limit = -1;
            if (!by_itself) begin
                given = was_given;
                wait_loaded();
                limit = reads_done;
                check(32'(limit == given || limit + 1 == given), 1, "descriptors used before line -2");
                n_stopped++;
            end
            sprite_engine_frame_go(model, limit);
            cut_lines();
        end
    endtask

    // How things stood in the clock of the last frame_go or line_go
    always @(posedge clk) begin : STANDING
        if (frame_go || line_go) begin
            was_loaded <= loaded || u_dut.w_list_done;
            was_given  <= int'(delivered) + int'(rvalid && rready && rlast && !for_tex);
        end
        if (frame_go) ends <= 0;
        else if (u_dut.w_list_done) begin
            ends <= ends + 1;
            if (ends == 0) first_reads <= int'(u_dut.u_sprite_engine_list.r_reads);
        end
    end : STANDING

    //-----------------------------------------------------------------------------------
    // By hand
    //-----------------------------------------------------------------------------------
    task automatic reset();
        rst_n    = 1'b0;
        pace     = 0;
        psel     = 1'b0;
        penable  = 1'b0;
        pwrite   = 1'b0;
        paddr    = '0;
        pwdata   = '0;
        pstrb    = '0;
        frame_go = 1'b0;
        line_go  = 1'b0;
        line_no  = '0;
        repeat (4) tick();
        rst_n    = 1'b1;
        tick();
        for (int a = 0; a < 'h80; a += 4) read(a);
    endtask

    // The frame's lines by hand from n on, each given time enough
    task automatic other_lines(input int from);
        for (int n = from; n < height; n++) begin
            while (!quiet(n - 1)) tick();
            pulse_line(n);
        end
        repeat (4) tick();
    endtask

    // How many lines weren't finished; then the model takes the same frame, whole, so that
    // FRAME agrees, and the interrupts are cleared
    task automatic lost_lines(input int want, input string what);
        int unsigned status;
        bit          err;
        apb(1'b0, STAT_LOST, 0, 0, status, err);
        check(status, want, what);
        sprite_engine_frame_go(model, -1);
        for (int n = -2; n < height; n++) model_line(n);
        write(IRQ_STATUS, 'hFF);
        shown_known = 1'b0;
        lost_known  = 1'b0;                     // The model's was whole
    endtask

    // Memory that answers after 30 clocks: how long a full table takes. Then a line that
    // every sprite is on, and the next line before its search has ended.
    task automatic clocks_by_hand();
        int unsigned went, status, kept;
        bit          err;
        height    = 40;
        pool      = 'h0010_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        for (int i = 0; i < MAX_SPRITES; i++) begin
            descriptor(slot(i), 'h400, 0);
            // The others are on no line's list, for their dots would take longer than a search
            poke(slot(i) + 8, (i < LINE_SPRITES / 2) ? 32'd0 : {16'd20, 16'd2000});
            poke(slot(i) + 12, 0);
        end
        descriptor(slot(MAX_SPRITES), 2, 0);
        write(SCREEN, {16'd39, 16'd3});
        write(CTRL, 1);
        write(LIST_ADR, pool);
        pulse_frame();
        shown_known = 1'b0;
        went = clocks;
        wait_loaded();
        $display("%0d sprites loaded in %0d clocks, %0d.%0d each, with 30 clocks to a read's first beat",
                 MAX_SPRITES, clocks - went, (clocks - went) / 32'(MAX_SPRITES),
                 (clocks - went) * 10 / 32'(MAX_SPRITES) % 10);
        check(32'(clocks - went <= 32'(48 * (MAX_SPRITES + 1))), 1, "at most 48 clocks a descriptor");
        write(IRQ_STATUS, 'hFF);
        drawable = 1'b0;                           // The model isn't asked
        next_expected = 0;
        pulse_line(-2);
        repeat (LINE_SPRITES / 4) tick();
        pulse_line(-1);
        apb(1'b0, IRQ_STATUS, 0, 0, status, err);
        check(status, I_LATE, "LATE, when a search is cut short");
        kept = 32'(u_dut.u_sprite_engine_find.r_kept[0]);
        check(32'(kept > 0 && kept < 32'(LINE_SPRITES / 2)), 1, "some of the line's sprites were found");
        for (int i = 0; i < int'(kept); i++)
            check(32'(u_dut.u_sprite_engine_find.u_lists.mem[i]), i, "and they are the first ones");
        while (!drawn) tick();
        for (int n = 0; n < height; n++) begin
            while (since < MAX_SPRITES + 4) tick();     // MAX_SPRITES + 5 clocks from line to line
            if (n == 0) check(32'(u_dut.u_sprite_engine_find.r_kept[1]), 0, "nothing of it is on line 1");
            pulse_line(n);
        end
        repeat (4) tick();
        lost_lines(1, "one line not finished, none with too many");
        drawable = 1'b1;
    endtask

    // Boxes over the whole width of eight lines, more than a line has time for
    task automatic late_by_hand();
        int unsigned status;
        bit          err;
        height = 8;
        for (int i = 0; i < LINE_SPRITES; i++) begin
            descriptor(slot(i), 'h400, 0);
            poke(slot(i) + 8, 0);
            poke(slot(i) + 12, {16'd7, 16'(LINE_WIDTH - 1)});
        end
        descriptor(slot(LINE_SPRITES), 2, 0);
        write(SCREEN, {16'd7, 16'(LINE_WIDTH - 1)});
        write(LINE_IRQ, 500);

        // Line 0's search is cut short, and then its drawing: that is one line
        drawable = 1'b0;
        pulse_frame();
        wait_loaded();
        write(IRQ_STATUS, 'hFF);
        pulse_line(-2);
        repeat (LINE_SPRITES / 2 + 1) tick();
        pulse_line(-1);
        apb(1'b0, IRQ_STATUS, 0, 0, status, err);
        check(status, I_LATE, "LATE from the search");
        write(IRQ_STATUS, 'hFF);
        repeat (LINE_WIDTH + 10) tick();
        pulse_line(0);
        apb(1'b0, IRQ_STATUS, 0, 0, status, err);
        check(status, I_LATE, "LATE from the drawing");
        other_lines(1);
        lost_lines(1, "a line that was late twice counts once");

        // Line 0's drawing is cut short, and line 1's search in the same clock: two lines
        pulse_frame();
        wait_loaded();
        write(IRQ_STATUS, 'hFF);
        pulse_line(-2);
        repeat (MAX_SPRITES + LINE_WIDTH) tick();
        pulse_line(-1);
        repeat (LINE_SPRITES / 2 + 1) tick();
        pulse_line(0);
        apb(1'b0, IRQ_STATUS, 0, 0, status, err);
        check(status, I_LATE, "LATE from both");
        other_lines(1);
        lost_lines(2, "two lines late in the same clock");
        drawable = 1'b1;
    endtask

    // A search that ends in the very clock of the next line, or in those about it; one that a new
    // frame stops; and a list that a new frame begins while another is loaded, when that frame has
    // no list, or its line -2 comes before the other has ended. The bench has its own rule for each
    task automatic limits_by_hand();
        int unsigned status, want;
        int          kept;
        bit          err;
        height    = 2;
        pool      = 'h0038_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        pace      = 0;
        drawable  = 1'b0;                       // The model isn't asked
        next_expected = 0;
        next_stop = NEVER;
        next_bg_stop = NEVER;
        write(SCREEN, {16'd1, 16'd3});
        write(CTRL, 1);
        write(LIST_ADR, pool);

        // No sprite on the line: the search goes through the whole table. Then all of them on it
        // with a dot each, and it ends at the first that is too many
        for (int all = 0; all < 2; all++) begin
            automatic int ends_at = ((all != 0) ? LINE_SPRITES : MAX_SPRITES) + 3;
            for (int i = 0; i < MAX_SPRITES; i++) begin
                descriptor(slot(i), 'h400, 0);
                poke(slot(i) + 8, (all != 0) ? 32'd0 : {16'd20, 16'd0});
                poke(slot(i) + 12, 0);
            end
            descriptor(slot(MAX_SPRITES), 2, 0);
            for (int d = ends_at - 4; d <= ends_at + 3; d++) begin
                pulse_frame();
                wait_loaded();
                write(IRQ_STATUS, 'hFF);
                pulse_line(-2);
                repeat (d - 1) tick();
                pulse_line(-1, 1'b1);
                apb(1'b0, IRQ_STATUS, 0, 0, status, err);
                want = (d < ends_at) ? I_LATE : (all != 0) ? I_OVER : 0;
                check(status, want, $sformatf("the next line %0d clocks after a search began", d));
                kept = (all == 0) ? 0 : (d - 3 < LINE_SPRITES) ? d - 3 : LINE_SPRITES;
                check(32'(u_dut.u_sprite_engine_find.r_kept[0]), 32'(kept), "sprites found until then");
                for (int i = 0; i < kept; i++)
                    check(32'(u_dut.u_sprite_engine_find.u_lists.mem[i]), i, "and they are the first ones");
                other_lines(0);
                lost_lines((d < ends_at) ? 1 : (all != 0) ? 'h1_0000 : 0, "late or too many, never both");
            end
        end

        // The same table, and a new frame in each clock about the search's end. What it stops
        // raises nothing, and isn't counted in the frame that follows
        for (int d = LINE_SPRITES - 1; d <= LINE_SPRITES + 6; d++) begin
            pulse_frame();
            wait_loaded();
            write(IRQ_STATUS, 'hFF);
            pulse_line(-2);
            repeat (d - 2) tick();
            pulse_frame();
            sprite_engine_frame_go(model, -1);  // It counts the frames too; lost_lines has the other
            repeat (4) tick();
            apb(1'b0, IRQ_STATUS, 0, 0, status, err);
            check(status & (I_OVER | I_LATE), (d >= LINE_SPRITES + 3) ? I_OVER : 0,
                  $sformatf("a new frame %0d clocks after a search began", d));
            wait_loaded();
            pulse_line(-2);
            other_lines(-1);
            lost_lines('h1_0000, "only the new frame's own line");
        end

        // A list of three sprites is loaded when the next frame begins
        for (int i = 0; i < 3; i++) poke(slot(i) + 8, 0);
        descriptor(slot(3), 2, 0);
        for (int after = 0; after < 100; after++)
            for (int off = 0; off < 2; off++) begin
                write(CTRL, 1);
                pulse_frame();
                if (off != 0) write(CTRL, 0);   // The next frame has no list
                repeat (after) tick();
                pulse_frame();
                sprite_engine_frame_go(model, -1);
                if (off != 0) sprite_engine_frame_go(model, -1);
                if (off == 0) pulse_line(-2);   // Or it has no time for one
                repeat (300) tick();
                check(32'(u_dut.w_count), 0, (off != 0) ? "no list with CTRL bit 0 off"
                                                        : "no list begins after line -2");
                check(32'(u_dut.u_sprite_engine_list.r_state), 0, "and none is being loaded");
                if (off == 0) begin
                    apb(1'b0, IRQ_STATUS, 0, 0, status, err);
                    check(status & I_LIST_ERR, I_LIST_ERR, "LIST_ERR for a list that had no time");
                    other_lines(-1);
                    lost_lines(0, "no line is lost for that");
                end
            end
        write(CTRL, 1);
        pulse_frame();
        wait_loaded();
        check(32'(u_dut.w_count), 3, "the next list is loaded as ever");
        pulse_line(-2);
        other_lines(-1);
        lost_lines(0, "and its lines are drawn");
        drawable = 1'b1;
    endtask

    // The scenes of scripts/sprite_engine_budget.py that are upright, 16 lines of each, with its
    // three memory delays. DRAWING holds every line against line_clocks; this prints the busiest
    int          budget_n;
    int unsigned budget_adr;
    task automatic budget_sprite(input int unsigned ctrl, input int x, input int wide, input int high);
        automatic int unsigned row = 32'(wide * (4 << ctrl[9:8]) / 8);
        for (int w = 0; w < 16; w++) poke(slot(budget_n) + 32'(4 * w), 0);
        poke(slot(budget_n), ctrl);
        poke(slot(budget_n) + 8, 32'(x));
        poke(slot(budget_n) + 12, 32'((high - 1) << 16 | (wide - 1)));
        poke(slot(budget_n) + 16, budget_adr);
        poke(slot(budget_n) + 20, 32'((high - 1) << 16 | (wide - 1)));
        poke(slot(budget_n) + 24, ctrl[11] ? row * (32'd256 / (32'd4 << ctrl[9:8]) / (ctrl[9] ? 4 : 8)) : row);
        poke(slot(budget_n) + 28, 'h1080_8080);
        budget_adr += (row * 32'(high) + 'hFFF & ~32'hFFF) + 32'(32 * between(0, 127));
        budget_n++;
    endtask
    task automatic budget_by_hand();
        pool      = 'h0030_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        pace      = 0;
        begun     = 1'b0;
        height    = 16;
        for (int scene = 0; scene < 8; scene++) begin
            automatic int unsigned took [3];
            budget_n   = 0;
            budget_adr = TEXTURES;
            case (scene)
                0:       repeat (80)  budget_sprite('h100, between(0, 608), 32, 32);
                1:       repeat (96)  budget_sprite('h000, between(0, 624), 16, 16);
                2:       repeat (128) budget_sprite('h000, between(0, 632), 8, 8);
                3, 4:    repeat (64)  budget_sprite(scene == 3 ? 'h100 : 'h200, between(0, 608), 32, 32);
                5:       repeat (32)  budget_sprite('h300, between(0, 608), 32, 32);
                default: repeat (24)  budget_sprite(scene == 6 ? 'h100 : 'h900, between(0, 608), 32, 32);
            endcase
            case (scene)
                3, 4, 5: budget_sprite((scene - 2) << 8, 0, 640, 480);
                6, 7:    repeat (3) budget_sprite(scene == 6 ? 'h100 : 'h900, 0, 640, 480);
                default: ;
            endcase
            descriptor(slot(budget_n), 2, 0);
            write(SCREEN, {16'd15, 16'd639});
            write(CTRL, 1);
            write(LIST_ADR, pool);
            for (int d = 0; d < 3; d++) begin
                delay = (d == 0) ? 25 : (d == 1) ? 30 : 39;
                pulse_frame();
                sprite_engine_frame_go(model, -1);
                cut_lines();
                wait_loaded();
                for (int n = -2; n < height; n++) begin
                    model_line(n);
                    next_expected = 0;
                    if (n >= -1 && n + 1 < height) line_clocks(n + 1, next_expected, next_reading);
                    pulse_line(n);
                    while (!quiet(n)) tick();
                end
                tick();
                took[d] = stat_line & 'hFFFF;
            end
            $display("budget, scene %0d: %0d, %0d and %0d clocks for the busiest line", scene + 1,
                     took[0], took[1], took[2]);
        end
        write(IRQ_STATUS, 'hFF);
        lost_known = 1'b1;
    endtask

    // Frames as close to each other as they may come, on a screen a few dots wide: the first line
    // is drawn before all tags have been cleared, and has to wait. Its texels are in the places
    // that are cleared last, and new in each frame. Every other frame takes its time, so that
    // its tags stay
    task automatic clearing_by_hand();
        automatic int unsigned tex = TEXTURES + 32'(32 * (CACHE_LINES - 2));
        pool      = 'h0038_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 0;
        pace      = 0;
        begun     = 1'b0;
        height    = 2;
        descriptor(slot(0), 'h300, 0);
        poke(slot(0) + 8, 0);
        poke(slot(0) + 12, 'h0001_0003);
        poke(slot(0) + 16, tex);
        poke(slot(0) + 20, 'h0001_0003);
        poke(slot(0) + 24, 32);
        poke(slot(0) + 28, 'h1080_8080);
        poke(slot(0) + 56, 0);
        descriptor(slot(1), 2, 0);
        write(SCREEN, 'h0001_0003);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        for (int f = 0; f < 6; f++) begin
            for (int a = 0; a < 64; a += 4) poke(tex + 32'(a), {8'hFF, 24'(rnd())});
            pulse_frame();
            sprite_engine_frame_go(model, -1);
            cut_lines();
            while (!loaded) tick();
            if (f % 2 == 0) repeat (CACHE_LINES) tick();
            for (int n = -2; n < height; n++) begin
                model_line(n);
                next_expected = 0;
                pulse_line(n);
                while (!quiet(n)) tick();
            end
            tick();
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // Line 0 cut short at each dot there may be, while reads for the dots behind it are on their
    // way or waiting to be asked for. Line 1 needs the same lines of the cache, and the texels
    // are new each time. Sprites lie on top of each other, and most of their texels are clear,
    // so that all of them are seen
    task automatic late_reads_by_hand();
        automatic int layers = (LINE_SPRITES >= 16) ? 16 : 6;
        automatic int least  = (MAX_SPRITES > 32 ? MAX_SPRITES : 32) + 40;
        pool      = 'h0039_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        pace      = 0;
        begun     = 1'b0;
        height    = 4;
        for (int i = 0; i < layers; i++) begin
            descriptor(slot(i), 'hB00, 0);
            // 32 dots on the screen and up to 3 left of it, so that blocks begin at other dots
            poke(slot(i) + 8, 32'(-(-i & 3)) & 'hFFFF);
            poke(slot(i) + 12, 'h0003_001F + 32'(-i & 3));
            poke(slot(i) + 16, TEXTURES + 32'(288 * i));
            poke(slot(i) + 20, 'h0003_0023);
            poke(slot(i) + 24, 32'(288 * layers));
            poke(slot(i) + 28, 'h1080_8080);
            poke(slot(i) + 56, 0);
        end
        for (int a = 0; a < 576 * layers; a += 4) poke(TEXTURES + 32'(a), {one_in(4) ? 8'hFF : 8'h00, 24'(rnd())});
        descriptor(slot(layers), 2, 0);
        write(SCREEN, 'h0003_001F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        for (int round = 0; round < 4; round++) for (int cut = least; cut < 32 * layers + 150; cut++) begin
            automatic bit bad;
            delay = between(10, 70);
            // The fourth time the sprites are smooth and lean, so that their dots take several steps
            if (round == 3 && cut == least)
                for (int i = 0; i < layers; i++) begin
                    poke(slot(i), 'h0400_0B80);
                    steps(slot(i), 'hE000, 'h2000, 'h1800, 'hE000, 'h8000, 'h5000);
                end
            if (cut >= 32 * layers) begin
                // The same with a new frame in place of line 1: its list has to wait for the reads,
                // and what they bring is old, for the textures change
                pulse_frame();
                sprite_engine_frame_go(model, -1);
                while (!loaded) tick();
                for (int n = -2; n < 0; n++) begin
                    model_line(n);
                    next_expected = 0;
                    pulse_line(n);
                    if (n == -2) while (!quiet(n)) tick();
                end
                repeat (cut - 32 * layers) tick();
            end
            // The third time the first dot that isn't drawn has a texel that can't be read
            bad = (round == 2) && (cut < 32 * layers) && ((cut - cut / 32) % 4 == 0) && (cut % 32 != 0);
            if (bad) begin
                automatic int unsigned a = TEXTURES + 32'(288 * (cut / 32) + 8 * (cut % 32 + (-(cut / 32) & 3)));
                delay = between(1, 12);
                bad_tex[a >> 5] = 1'b1;
                sprite_engine_bad_memory(model, a, 32);
            end
            pulse_frame();
            repeat (300)
                poke(TEXTURES + 32'(4 * between(0, 144 * layers - 1)), {one_in(4) ? 8'hFF : 8'h00, 24'(rnd())});
            sprite_engine_frame_go(model, -1);
            cut_lines();
            while (!loaded) tick();
            for (int n = -2; n < height; n++) begin
                automatic bit late = (n == -1) && (cut < 32 * layers);
                automatic int unsigned status, want;
                automatic bit err;
                if (late) sprite_engine_cut(model, 0, cut / 32, cut % 32);
                void'(sprite_engine_read(model, IRQ_STATUS, want));
                model_line(n);
                next_expected = 0;
                pulse_line(n, n == 0 && cut < 32 * layers);
                if (n == 0 && bad) begin
                    // Before any dot of line 1: the dot that didn't count raised nothing
                    apb(1'b0, IRQ_STATUS, 0, 0, status, err);
                    check(status & I_BUS_ERR, want & I_BUS_ERR, "BUS_ERR of the first dot that is late");
                end
                if (late) while (written + int'(writing) < cut) tick();
                else while (!quiet(n)) tick();
            end
            tick();
            write(IRQ_STATUS, 'hFF);
            sprite_engine_good_memory(model);
            bad_tex.delete();
        end
    endtask

    // A frame of what is in the list, with time enough, each dot held against the model
    task automatic whole_frame();
        int unsigned control_;
        check(32'(next_stop == NEVER && next_bg_stop == NEVER), 1, "the display takes every dot of a whole frame");
        pulse_frame();
        sprite_engine_frame_go(model, -1);
        cut_lines();
        void'(sprite_engine_read(model, CTRL, control_));
        while (control_[0] && !loaded) tick();  // Switched off it loads none
        repeat (2) tick();
        for (int n = -2; n < height; n++) begin
            model_line(n);
            next_expected = 0;
            if (n >= -1 && n + 1 < height) line_clocks(n + 1, next_expected, next_reading);
            pulse_line(n);
            while (!quiet(n)) tick();
        end
        tick();
    endtask

    // Every format, in rows and in blocks, at eight angles, over each side of a screen of 64 x 40,
    // over a corner and in the middle; flips and sizes are random, and two of the six repeat. First
    // sharp, then smooth with soft edges, then with EDGE: many texels are clear, so what is behind
    // shows through.
    // All of it is there without memory's help, so what is wrong is the way through the texture
    task automatic turned_by_hand();
        pool      = 'h003A_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 40;
        write(SCREEN, 'h0027_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        descriptor(slot(6), 2, 0);
        for (int way = 0; way < 3; way++) for (int look = 0; look < 9; look++)
        for (int angle = 0; angle < 8; angle++) begin
            automatic int format = look / 2;
            for (int i = 0; i < 6; i++) begin
                automatic int unsigned ctrl = 32'h80 | 32'(format) << 8 | 32'(look % 2) << 11 |
                                              32'(i >= 4) << 12 | 32'(between(0, 3)) << 5 |
                                              32'(way > 0) << 26 | 32'(way > 1) << 27;
                automatic int wide = between(8, 40), high = between(8, 40);
                automatic int tw = i >= 4 ? 8 << (i % 2) : between(5, 30), th = i >= 4 ? 16 : between(5, 30);
                automatic int x = between(-5, 64 - wide + 5), y = between(-5, 40 - high + 5);
                case (i)
                    0:       x = -between(1, wide - 1);
                    1:       x = 64 - between(1, wide - 1);
                    2:       y = -between(1, high - 1);
                    3:       y = 40 - between(1, high - 1);
                    4:       begin x = 64 - between(1, wide - 1); y = -between(1, high - 1); end
                    default: ;
                endcase
                poke(slot(i), ctrl);
                poke(slot(i) + 8, {16'(y), 16'(x)});
                poke(slot(i) + 12, 32'((high - 1) << 16 | (wide - 1)));
                poke(slot(i) + 16, TEXTURES + 32'(1024 * i));
                poke(slot(i) + 20, 32'((th - 1) << 16 | (tw - 1)));
                poke(slot(i) + 24, 32'(between(0, 63)) << 16 | 32'(32 * between(1, 4)));
                poke(slot(i) + 28, {8'h10, 8'(rnd() | 'h40), 8'(rnd() | 'h40), 8'(rnd() | 'h40)});
                poke(slot(i) + 56, 0);
                turn(slot(i), 45.0 * angle + (one_in(3) ? real'(between(-20, 20)) : 0.0),
                     real'(between(5, 25)) / 10.0, real'(between(5, 25)) / 10.0, 0.0);
            end
            whole_frame();
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // Upright sprites at full size, sharp and then smooth, with and without EDGE, in every format, in
    // rows and in blocks: every dot of the design's second and third picture has to be the first's,
    // whatever the model says. Half of them get there with AFFINE, U0 and V0 in the middle of a texel
    task automatic full_size_by_hand();
        logic [23:0] sharp_rgb [0:63][0:63];
        pool      = 'h003D_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 40;
        write(SCREEN, 'h0027_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        descriptor(slot(6), 2, 0);
        for (int look = 0; look < 18; look++) begin
            for (int i = 0; i < 6; i++) begin
                automatic int unsigned ctrl = 32'(look % 9 / 2) << 8 | 32'(look % 9 % 2) << 11 | 32'(i >= 4) << 12 |
                                              32'(between(0, 3)) << 5 | 32'(one_in(2)) << 7;
                automatic int wide = between(8, 40), high = between(8, 40);
                automatic int tw = i >= 4 ? 8 << (i % 2) : between(5, 40), th = i >= 4 ? 16 : between(5, 40);
                poke(slot(i), ctrl);
                poke(slot(i) + 8, {16'(between(-8, 36)), 16'(between(-8, 60))});
                poke(slot(i) + 12, 32'((high - 1) << 16 | (wide - 1)));
                poke(slot(i) + 16, TEXTURES + 32'(1024 * i));
                poke(slot(i) + 20, 32'((th - 1) << 16 | (tw - 1)));
                poke(slot(i) + 24, 32'(between(0, 63)) << 16 | 32'(32 * between(1, 4)));
                poke(slot(i) + 28, {8'h10, 8'(rnd() | 'h40), 8'(rnd() | 'h40), 8'(rnd() | 'h40)});
                poke(slot(i) + 56, 0);
                steps(slot(i), 'h1_0000, 0, 0, 'h1_0000, (longint'(between(-4, 6)) <<< 16) + 'h8000,
                      (longint'(between(-4, 6)) <<< 16) + 'h8000);
            end
            for (int way = 0; way < 3; way++) begin
                for (int i = 0; i < 6; i++)
                    poke(slot(i), word(slot(i)) & ~32'h0C00_0000 | 32'(way > 0) << 26 | 32'(way > 1) << 27);
                whole_frame();
                if (way == 0) sharp_rgb = seen_rgb;
                else for (int y = 0; y < 40; y++) for (int x = 0; x < 64; x++) begin
                    check(32'(seen_rgb[y][x]), 32'(sharp_rgb[y][x]),
                          $sformatf("smooth against sharp, line %0d, dot %0d", y, x));
                    n_equal++;
                end
            end
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // Seven layers that all cover the whole screen, so that each dot goes through as many blends as
    // there are. The top one has every ALPHA in turn, with and without ADD; the others have any. A
    // third of the frames has two PRIs, so that a dot which covers nothing, being added, keeps what
    // is beneath it from being drawn; a third has texels that are nearly clear, whose alpha the filter
    // brings to 0; and the last bright colours, which reach 255 before all layers are through
    task automatic blend_by_hand();
        pool      = 'h0044_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 16;
        write(SCREEN, 'h000F_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        descriptor(slot(7), 2, 0);
        for (int f = 0; f < 192; f++) begin
            automatic int kind = f / 64;
            write(BACKDROP, rnd());
            for (int i = 0; i < 7; i++) begin
                automatic int unsigned ctrl = 'h1080 | 32'(kind == 1 ? 3 : between(0, 4)) << 8 | 32'(one_in(2)) << 11 |
                                              32'(one_in(3)) << 14 | 32'(kind == 0 && one_in(2)) << 16 |
                                              32'(kind == 1 || one_in(2)) << 26;
                automatic logic [4:0] much = level();
                if (i == 0) ctrl = ctrl & ~32'h4000 | 32'(f / 32 % 2) << 14;
                if (i == 0) much = 5'(f);
                poke(slot(i), ctrl);
                poke(slot(i) + 8, 0);
                poke(slot(i) + 12, 'h000F_003F);
                poke(slot(i) + 16, TEXTURES + 32'(1024 * i));
                poke(slot(i) + 20, 'h0007_000F);
                poke(slot(i) + 24, 32'(between(0, 63)) << 16 | 32'd64);
                poke(slot(i) + 28, {3'(rnd()), much, kind == 2 ? 24'hFF_FFFF : one_in(2) ? 24'h80_8080 : 24'(rnd())});
                poke(slot(i) + 56, 0);
                steps(slot(i), longint'(between('h4000, 'h1_0000)), 0, 0, longint'(between('h4000, 'h1_0000)),
                      longint'(between(0, 'hF_FFFF)), longint'(between(0, 'h7_FFFF)));
                if (kind == 1) for (int a = 0; a < 512; a += 4)
                    poke(TEXTURES + 32'(1024 * i + a), {one_in(3) ? 8'd0 : 8'(between(1, 4)), 24'(rnd())});
                else if (f % 16 == 0) for (int a = 0; a < 512; a += 4)
                    poke(TEXTURES + 32'(1024 * i + a), texture_word());
            end
            whole_frame();
            n_layers += 7 * 16 * 64;
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // What is behind the sprites by a rule of the bench's own, whatever the model says; without BG_IN that is
    // BACKDROP. Side by side are seven white boxes, opaque, half see-through or added by a half, or none of
    // them; each has a PRI of its own, and in each frame another of the eight PRIs is missing. On the
    // first 16 lines there is a black opaque box behind them all. Its PRI is that of one of them at most,
    // which it is seen through; behind the others it isn't drawn, whatever the background is. Every
    // priority of the background comes by on eight lines. Lines are shown once, or twice with another
    // background the second time. In the last frames the engine is switched off, so that only what
    // is behind it is seen.
    // Then a line's clocks: with the background and the display ready all the time its first dot is there
    // five clocks after i_line_go, with BG_IN or without, and then comes one a clock
    task automatic background_by_hand();
        pool      = 'h0047_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        begun     = 1'b0;
        height    = 32;
        behind_kind = 2;
        write(SCREEN, 'h001F_003F);
        write(LIST_ADR, pool);
        for (int i = 0; i < 10; i++) begin
            for (int w = 0; w < 16; w++) poke(slot(i) + 32'(4 * w), 0);
            poke(slot(i) + 20, 'h003F_003F);
        end
        for (int f = 0; f < 144; f++) begin
            automatic int unsigned back = back_rnd();
            automatic bit on    = f < 128;
            automatic bit twice = f % 3 == 2;
            automatic int kind  = f / 8 % 4;            // Of the box in front
            automatic int other = f % 7 + f / 8 % 2;    // PRI of the box behind
            pace    = f % 5 == 4 ? 1 : 0;
            bg_pace = f % 4;
            write(BACKDROP, back);
            write(CTRL, 32'(twice) << 1 | 32'(on));
            next_bg_on = f % 7 != 3;
            again_differs = twice && BG_IN && next_bg_on;
            for (int i = 0; i < 8; i++) begin
                poke(slot(i), kind == 0 || i == f % 8 ? 'h404 : 32'h400 | 32'(kind == 3) << 14 | 32'(i) << 16);
                poke(slot(i) + 8, 32'(8 * i));
                poke(slot(i) + 12, 'h001F_0007);
                poke(slot(i) + 28, kind == 1 ? 32'h1080_8080 : 32'h0880_8080);
            end
            poke(slot(8), 32'h400 | 32'(other) << 16);
            poke(slot(8) + 8, 0);
            poke(slot(8) + 12, 'h000F_003F);            // On the first 16 lines only
            poke(slot(8) + 28, 32'h1000_0000);
            descriptor(slot(9), 2, 0);
            foreach (hand_back[y, x]) begin
                hand_back[y][x]  = {3'(y), 24'(back_rnd())};
                hand_again[y][x] = {3'(back_rnd()), 24'(back_rnd())};
            end
            whole_frame();
            for (int y = 0; y < 32; y++) for (int x = 0; x < 64; x++) for (int t = 0; t < (twice ? 2 : 1); t++) begin
                automatic logic [26:0] b = !BG_IN || !next_bg_on ? {3'd0, back[23:0]} : t == 0 ? hand_back[y][x] : hand_again[y][x];
                automatic int  box  = x / 8;
                automatic int  first, c, k;             // PRI of the first box there, C and K
                automatic bit  white = kind != 0 && on && box != f % 8;
                automatic bit  black = y < 16 && on;
                automatic logic [23:0] want;
                first = white ? box : black ? other : -1;
                c = 0;
                k = 0;
                if (white) begin
                    c = kind == 1 ? 255 : 128;          // White, all of it or a half, which is 127.5
                    k = kind == 1 ? 256 : kind == 2 ? 128 : 0;
                end
                if (black && first == other) k = 256;   // Nothing of the background is seen through both
                for (int i = 0; i < 3; i++) begin
                    automatic int v = c + ((int'(b[8*i +: 8]) * (256 - k) + 128) >> 8);
                    want[8*i +: 8] = v > 255 ? 8'hFF : 8'(v);
                end
                if (first < 0 || (BG_IN && first < int'(b[26:24]))) want = b[23:0];
                check(32'(t == 0 ? seen_rgb[y][x] : seen_again[y][x]), 32'(want),
                      $sformatf("behind the sprites, frame %0d of them, line %0d, dot %0d, time %0d", f, y, x, t + 1));
                n_ruled++;
            end
            if (pace == 0 && bg_pace == 0) begin
                check(first_dot, 5, "clocks to a line's first dot");
                check(last_dot, 4 + 64 * times, "clocks to its last");
            end
        end
        again_differs = 1'b0;
        next_bg_on    = 1'b1;
        behind_kind   = 0;
        pace          = 0;
        bg_pace       = 0;
        write(CTRL, 1);
        write(IRQ_STATUS, 'hFF);
    endtask

    // The windows and MESH by a rule of the bench's own, whatever the model says: a white box over the
    // whole screen, which begins above and to the left of it, is seen where the rule says and the
    // backdrop elsewhere. Each window in turn is used, inside and outside, with and without MESH, and
    // the three others hide nothing where it hides all. The first windows have the shapes that matter,
    // the others are anything near the screen's edges.
    // In the last frames the window is another for every line, and is written while the line before
    // is drawn, at any clock of it, or last of all in the clock before the next line begins: it
    // counts from the line after
    task automatic windows_by_hand();
        automatic int unsigned back = 'h123456;
        automatic windows_t    win;
        automatic bit          rule [0:39][0:63];   // Dots that are seen
        pool      = 'h0045_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 40;
        write(SCREEN, 'h0027_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        write(BACKDROP, back);
        for (int w = 0; w < 16; w++) poke(slot(0) + 32'(4 * w), 0);
        poke(slot(0) + 8, {-16'd3, -16'd5});
        poke(slot(0) + 12, 'h0030_0050);
        poke(slot(0) + 20, 'h0030_0050);
        poke(slot(0) + 28, 'h1080_8080);
        descriptor(slot(1), 2, 0);
        for (int f = 0; f < 320; f++) begin
            automatic int  use_  = f % 4;
            automatic int  shape = f / 16;
            automatic bit  moves = f >= 256;
            automatic int  x0 = between(0, 63), y0 = between(0, 39), x1 = between(0, 70), y1 = between(0, 45);
            automatic int unsigned ctrl = 'h0100_0400 | 32'(use_) << 22 | 32'(f / 4 % 2) << 25 | 32'(f / 8 % 2) << 15;
            case (shape)
                0:       {x0, y0, x1, y1} = {32'd0, 32'd0, 32'd63, 32'd39};       // The screen,
                1:       {x0, y0, x1, y1} = {32'd1, 32'd1, 32'd62, 32'd38};       // a border left
                2:       {x0, y0, x1, y1} = {32'd0, 32'd0, 32'd0, 32'd0};         // Single dots
                3:       {x0, y0, x1, y1} = {32'd63, 32'd39, 32'd63, 32'd39};
                4:       {x0, y0, x1, y1} = {32'd17, 32'd0, 32'd17, 32'd1023};    // A column, a row
                5:       {x0, y0, x1, y1} = {32'd0, 32'd21, 32'd1023, 32'd21};
                6:       {x0, y0, x1, y1} = {32'd30, 32'd5, 32'd29, 32'd30};      // Ends before it starts
                7:       {x0, y0, x1, y1} = {32'd10, 32'd20, 32'd50, 32'd19};
                8:       {x0, y0, x1, y1} = {32'd64, 32'd0, 32'd1023, 32'd1023};  // Off the screen
                9:       {x0, y0, x1, y1} = {32'd0, 32'd40, 32'd1023, 32'd1023};
                10:      {x0, y0, x1, y1} = {32'd0, 32'd0, 32'd1023, 32'd1023};
                11:      {x0, y0, x1, y1} = {32'd512, 32'd0, 32'd1023, 32'd1023}; // By the highest bit alone
                12:      {x0, y0, x1, y1} = {32'd0, 32'd512, 32'd1023, 32'd1023};
                13:      {x0, y0, x1, y1} = {32'd0, 32'd0, 32'd512, 32'd512};
                default: ;
            endcase
            poke(slot(0), ctrl);
            for (int i = 0; i < 4; i++) begin
                win[2*i]   = i == use_ ? 32'(y0 << 16 | x0) : ctrl[25] ? '1 : 0;
                win[2*i+1] = i == use_ ? 32'(y1 << 16 | x1) : ctrl[25] ? 0 : '1;
            end
            foreach (win[i]) write(WINDOWS + 32'(4 * i), win[i]);
            if (!moves) begin
                whole_frame();
                foreach (rule[y, x]) rule[y][x] = !hidden(ctrl, win, x, y);
            end
            else begin
                pulse_frame();
                sprite_engine_frame_go(model, -1);
                cut_lines();
                while (!loaded) tick();
                for (int n = -2; n < height; n++) begin
                    automatic bit last_moment = one_in(3);
                    model_line(n);
                    next_expected = 0;
                    if (n >= -1 && n + 1 < height) line_clocks(n + 1, next_expected, next_reading);
                    for (int x = 0; x < 64; x++)
                        if (n >= -1 && n + 1 < height) rule[n+1][x] = !hidden(ctrl, win, x, n + 1);
                    pulse_line(n, 1'b1);
                    if (last_moment) while (!quiet(n)) tick();
                    else repeat (between(0, 80)) tick();
                    // Only the columns or only the rows, or all of it
                    for (int i = 0; i < 2; i++) if (!one_in(4)) begin
                        win[2*use_+i] = 32'(between(i == 0 ? 0 : 20, i == 0 ? 24 : 45) << 16 |
                                            between(i == 0 ? 0 : 20, i == 0 ? 44 : 70));
                        write(WINDOWS + 32'(8 * use_ + 4 * i), win[2*use_+i]);
                    end
                    while (!quiet(n)) tick();
                end
                tick();
            end
            foreach (rule[y, x]) begin
                check(32'(seen_rgb[y][x]), rule[y][x] ? 'hFF_FFFF : back,
                      $sformatf("window %0d, frame %0d of them, line %0d, dot %0d", use_, f, y, x));
                n_ruled++;
            end
        end

        // Texels that can't be read under a window: one that hides exactly their eight dots, and then
        // all but the first or the last of them. BUS_ERR comes only when one of them is drawn
        for (int f = 0; f < 48; f++) begin
            automatic int at = 8 * between(1, 6);
            automatic int more = f % 3;                 // 1: the first is seen, 2: the last
            automatic int unsigned got;
            automatic bit err;
            poke(slot(0), 'h0300_0300 | 32'(f / 3 % 4) << 22 | 32'(f / 12 % 2) << 26);
            poke(slot(0) + 8, 0);
            poke(slot(0) + 12, 'h0000_003F);
            poke(slot(0) + 16, TEXTURES);
            poke(slot(0) + 20, 'h0000_003F);
            poke(slot(0) + 24, 256);
            for (int i = 0; i < 4; i++) begin
                write(WINDOWS + 32'(8 * i), i == f / 3 % 4 ? 32'(at + int'(more == 1)) : '1);
                write(WINDOWS + 32'(8 * i + 4), i == f / 3 % 4 ? 32'(at + 7 - int'(more == 2)) : 0);
            end
            bad_tex[(TEXTURES + 32'(4 * at)) >> 5] = 1'b1;
            sprite_engine_bad_memory(model, TEXTURES + 32'(4 * at), 32);
            write(IRQ_STATUS, 'hFF);
            whole_frame();
            apb(1'b0, IRQ_STATUS, 0, 0, got, err);
            check(got & I_BUS_ERR, more != 0 ? I_BUS_ERR : 0, "BUS_ERR only of a dot that no window hides");
            check_status("after texels that a window hides");
            sprite_engine_good_memory(model);
            bad_tex.delete();
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // The line table by a rule of the bench's own, whatever the model says. In front is a row of texels, each of
    // another colour, that every line moves: anywhere, or so that just its first or last dots are on the
    // screen, or just none. A red box behind it hasn't got WAVE and stays. In half of the frames software
    // goes on writing to the table; a shift counts if it was there when the line's search began
    task automatic waves_by_hand();
        automatic int unsigned back = 'h123456;
        automatic int          table_ [0:39];       // As written
        automatic int          counts [0:39];        // As they count
        pool      = 'h0046_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 40;
        write(SCREEN, 'h0027_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        write(BACKDROP, back);
        for (int w = 0; w < 32; w++) poke(slot(0) + 32'(4 * w), 0);
        for (int i = 0; i < 64; i++) poke(TEXTURES + 32'(4 * i), 'hFF00_0000 | 32'(i + 1) * 'h03_0201);
        poke(slot(0), 'h0000_0300);
        poke(slot(0) + 16, TEXTURES);
        poke(slot(0) + 28, 'h1080_8080);
        poke(slot(1), 'h0000_0400);
        poke(slot(1) + 8, 32'd20);
        poke(slot(1) + 12, 'h0027_0009);
        poke(slot(1) + 20, 'h0027_0009);
        poke(slot(1) + 28, 'h1080_0000);
        descriptor(slot(2), 2, 0);
        for (int f = 0; f < 200; f++) begin
            automatic int wide = one_in(4) ? 1 : between(1, 64);
            automatic int x0   = one_in(6) ? between(-1100, 1100) : between(-70, 70);
            automatic int y0   = between(-3, 0);
            poke(slot(0) + 8, {y0[15:0], x0[15:0]});
            poke(slot(0) + 12, {1'b1, 5'(rnd()), 10'd63, 6'(rnd()), 10'(wide - 1)});
            poke(slot(0) + 20, 32'(63 << 16 | (wide - 1)));
            write(WAVE_ADR, 0);
            foreach (table_[y]) begin
                case (between(0, 5))
                    0:       table_[y] = -wide - x0 + between(0, 1);        // Just off to the left, or not
                    1:       table_[y] = 64 - x0 - between(0, 1);           // To the right
                    2:       table_[y] = one_in(2) ? -1024 : 1023;
                    default: table_[y] = between(-70, 70) - x0;
                endcase
                if (table_[y] < -1024 || table_[y] > 1023) table_[y] = between(-1024, 1023);
                write(WAVE_DAT, {21'(rnd()), 11'(table_[y])});
            end
            if (f % 2 == 0) begin
                whole_frame();
                counts = table_;
            end
            else begin
                pulse_frame();
                sprite_engine_frame_go(model, -1);
                cut_lines();
                while (!loaded) tick();
                for (int n = -2; n < height; n++) begin
                    model_line(n);
                    next_expected = 0;
                    if (n >= -1 && n + 1 < height) line_clocks(n + 1, next_expected, next_reading);
                    if (n + 2 < height) counts[n+2] = table_[n+2];
                    pulse_line(n);
                    repeat (between(0, 60)) tick();
                    // The two lines in work, which it is too late for, and those after them
                    for (int i = 0; i < 2; i++) begin
                        automatic int y = n + between(1, 5);
                        if (y >= 0 && y < height) begin
                            table_[y] = between(-70, 70);
                            write(WAVE_ADR, 32'(y));
                            write(WAVE_DAT, 32'(table_[y]));
                        end
                    end
                    repeat (2) tick();
                    while (!quiet(n)) tick();
                end
                tick();
            end
            for (int y = 0; y < 40; y++) for (int x = 0; x < 64; x++) begin
                automatic int u = x - x0 - counts[y];
                check(32'(seen_rgb[y][x]), u >= 0 && u < wide ? 32'(u + 1) * 'h03_0201 : x >= 20 && x < 30 ? 'hFF_0000 : back,
                      $sformatf("line table, frame %0d of them, line %0d, dot %0d", f, y, x));
                n_ruled++;
            end
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // Every MIX by a rule of the bench's own: so many eighths of the way from an opaque texel's colour to TINT,
    // to the nearest; 7 is TINT itself. Lines are one sprite each, of 64 texels of any colour
    task automatic mixes_by_hand();
        automatic logic [23:0] texel_ [0:63];
        automatic logic [23:0] tint_ [0:15];
        pool      = 'h0047_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 16;
        write(SCREEN, 'h000F_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        for (int w = 0; w < 256; w++) poke(slot(0) + 32'(4 * w), 0);
        descriptor(slot(16), 2, 0);
        for (int f = 0; f < 60; f++) begin
            foreach (texel_[x]) begin
                texel_[x] = one_in(8) ? {24{1'(rnd())}} : 24'(rnd());
                poke(TEXTURES + 32'(4 * x), {8'hFF, texel_[x]});
            end
            for (int y = 0; y < 16; y++) begin
                tint_[y] = one_in(4) ? {24{1'(rnd())}} : 24'(rnd());
                poke(slot(y), 'h0000_0300 | 32'(one_in(2)) << 26);
                poke(slot(y) + 8, 32'(y << 16));
                poke(slot(y) + 12, 'h0000_003F);
                poke(slot(y) + 16, TEXTURES);
                poke(slot(y) + 20, 'h0000_003F);
                poke(slot(y) + 28, {3'(y), 5'd16, tint_[y]});
            end
            whole_frame();
            for (int y = 0; y < 16; y++) for (int x = 0; x < 64; x++) for (int c = 0; c < 3; c++) begin
                automatic int from = int'(texel_[x][8*c +: 8]), to = int'(tint_[y][8*c +: 8]);
                automatic int part = y % 8 == 7 ? 8 : y % 8;
                automatic int want = y % 8 == 0 ? (from * to + 64) / 128 : (from * (8 - part) + to * part + 4) / 8;
                check(32'(seen_rgb[y][x][8*c +: 8]), want > 255 ? 255 : want,
                      $sformatf("MIX %0d, frame %0d of them, dot %0d, channel %0d", y % 8, f, x, c));
                n_ruled++;
            end
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // Which groups touch, by a rule of the bench's own, whatever the model says. First boxes: a pair of
    // groups that shares one dot, two that only lie side by side or one above the other, two that meet
    // off the screen; then up to six boxes, of which some have ALPHA 0, another PRI, ADD, MESH or a
    // window, and at times one of no group hides them all. Then a texture at any size and turn, sharp,
    // smooth, with EDGE or repeating, before or behind an invisible box over the whole screen: a dot
    // of it touches when the texel that it falls in isn't clear, whatever the filter makes of its
    // neighbours. In a fourth of them single texels have the least alpha there is: then the dot is clear,
    // and touches nothing, where less than half of its weight is on that texel. In a third a row of
    // texels can't be read, which is as good as clear and says nothing of its neighbours. COLLISION and COLL come with the frame's end, and a frame that ends early changes
    // neither
    task automatic collisions_by_hand();
        automatic int           pair_bit [0:3][0:3] = '{'{0, 1, 2, 3}, '{1, 4, 5, 6}, '{2, 5, 7, 8}, '{3, 6, 8, 9}};
        automatic windows_t     win;
        automatic int unsigned  old = 0;
        automatic int           n_none = 0, n_all = 0;
        automatic logic [7:0]   alphas [0:7][0:7];
        pool      = 'h0046_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 40;
        write(SCREEN, 'h0027_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        for (int f = 0; f < 400; f++) begin
            automatic int          n = f < 160 ? 2 : between(2, 6);
            automatic bit          picture = f >= 280;
            automatic bit          faint   = picture && f / 32 % 2 == 1;
            automatic logic [3:0]  flags [0:39][0:63];
            automatic logic [9:0]  pairs [0:39];
            automatic logic [9:0]  all_ = '0;
            automatic int unsigned got;
            automatic bit          err;
            automatic int          x0 = 0, y0 = 0, w0 = 1, h0 = 1;
            foreach (flags[y, x]) flags[y][x] = '0;
            foreach (pairs[y]) pairs[y] = '0;
            for (int i = 0; i < 4; i++) begin
                win[2*i]   = 32'(between(0, 30) << 16 | between(0, 50));
                win[2*i+1] = 32'(between(10, 45) << 16 | between(10, 70));
                write(WINDOWS + 32'(8 * i), win[2*i]);
                write(WINDOWS + 32'(8 * i + 4), win[2*i+1]);
            end
            if (picture) n = 2;
            for (int i = 0; i < n; i++) begin
                automatic int unsigned ctrl  = 'h400;
                automatic int          group = between(0, 5);
                automatic int          wide = between(1, 24), high = between(1, 16);
                automatic int          x = between(-4, 63), y = between(-4, 39);
                automatic logic [4:0]  much = 5'd16;
                if (f < 160) begin
                    // Every two groups in both orders, ten times as many as there are ways to touch
                    group = 1 + (i == 0 ? f / 4 : f / 16) % 4;
                    if (i == 0) begin
                        case (f % 4)
                            0:       begin x = one_in(2) ? 0 : 63; y = one_in(2) ? 0 : 39; wide = 1; high = 1; end
                            1:       begin x = between(1, 40); y = between(1, 20); end
                            2:       begin x = between(1, 40); y = between(1, 20); end
                            default: begin x = 50; y = 30; wide = 30; high = 20; end
                        endcase
                        if (f % 4 == 0 && f / 64 % 2 == 1) begin x = between(1, 40); y = between(1, 20); wide = 5; high = 4; end
                        {x0, y0, w0, h0} = {x, y, wide, high};
                    end
                    else case (f % 4)
                        0:       begin x = x0 + w0 - 1; y = y0 + h0 - 1; end    // One dot, a corner of both
                        1:       begin x = x0 + w0; y = y0; end                 // Side by side
                        2:       begin x = x0; y = y0 + h0; end                 // One above the other
                        default: begin x = one_in(2) ? 64 : 0; y = x == 64 ? 30 : 40; wide = 64; end
                    endcase
                end
                else if (!picture) begin
                    if (one_in(4)) much = 5'd0;
                    if (one_in(3)) ctrl |= 32'(between(0, 7)) << 16;
                    if (one_in(4)) ctrl |= 'h4000;
                    if (one_in(4)) ctrl |= 'h8000;
                    if (one_in(4)) ctrl |= 'h0100_0000 | 32'(between(0, 7)) << 23 | 32'(between(0, 1)) << 22;
                    if (i == 0 && one_in(3)) begin
                        // In front of all, opaque and in no group; 5, 6 and 7 aren't any
                        {x, y, wide, high} = {32'd0, 32'd0, 32'd64, 32'd40};
                        group = one_in(2) ? 0 : between(5, 7);
                        ctrl  = 'h400;
                        much  = 5'd16;
                    end
                end
                else if (i == f % 2) begin
                    {x, y, wide, high} = {32'd0, 32'd0, 32'd64, 32'd40};
                    group = 1 + f / 2 % 4;
                    much  = 5'd0;
                end
                else begin
                    ctrl = 'h380 | 32'(between(0, 3)) << 26 | 32'(between(0, 3)) << 5 | 32'(one_in(4)) << 12;
                    {x, y, wide, high} = {between(-5, 20), between(-5, 10), between(20, 60), between(15, 40)};
                    group = 1 + f / 8 % 4;
                    much  = one_in(3) ? 5'd0 : 5'(between(1, 16));
                end
                ctrl |= 32'(group) << 19;
                for (int w = 0; w < 16; w++) poke(slot(i) + 32'(4 * w), 0);
                poke(slot(i), ctrl);
                poke(slot(i) + 8, {16'(y), 16'(x)});
                poke(slot(i) + 12, 32'((high - 1) << 16 | (wide - 1)));
                poke(slot(i) + 20, 32'((high - 1) << 16 | (wide - 1)));
                poke(slot(i) + 28, {3'd0, much, 24'(rnd())});
                if (ctrl[10:8] == 3'd3) begin   // A texel is clear, or has an alpha that never comes to 0
                    poke(slot(i) + 16, TEXTURES);
                    poke(slot(i) + 20, 'h0007_0007);
                    poke(slot(i) + 24, 32);
                    foreach (alphas[v, u]) begin
                        alphas[v][u] = one_in(2) ? 8'd0 : one_in(3) ? 8'(between(2, 4)) : 8'(between(2, 255));
                        if (faint) alphas[v][u] = 8'(u % 2 == 1 && v % 2 == 1 && u < 7 && v < 7);
                        poke(TEXTURES + 32'(32 * v + 4 * u), {alphas[v][u], 24'(rnd())});
                    end
                    turn(slot(i), real'(between(0, 359)), real'(between(8, 60)) / 10.0, real'(between(8, 60)) / 10.0, 0.0);
                    if (one_in(3)) begin
                        automatic int row = between(0, 7);
                        bad_tex[TEXTURES / 32 + 32'(row)] = 1'b1;
                        sprite_engine_bad_memory(model, TEXTURES + 32'(32 * row), 32);
                        for (int u = 0; u < 8; u++) alphas[row][u] = 8'd0;
                    end
                end
                for (int row = y < 0 ? 0 : y; row < y + high && row < 40; row++)
                    for (int col = x < 0 ? 0 : x; col < x + wide && col < 64; col++) begin
                        automatic bit there = group inside {[1:4]} && !hidden(ctrl, win, col, row);
                        if (there && ctrl[10:8] == 3'd3) begin
                            automatic longint u = longint'(signed'(word(slot(i) + 48))) +
                                                  longint'(signed'(22'(word(slot(i) + 32)))) * longint'(col - x) +
                                                  longint'(signed'(22'(word(slot(i) + 36)))) * longint'(row - y);
                            automatic longint v = longint'(signed'(word(slot(i) + 52))) +
                                                  longint'(signed'(22'(word(slot(i) + 40)))) * longint'(col - x) +
                                                  longint'(signed'(22'(word(slot(i) + 44)))) * longint'(row - y);
                            // How far it is from the texel's middle, in 256ths of a texel
                            automatic int fx = int'((u - 64'h8000) >>> 8 & 255), fy = int'((v - 64'h8000) >>> 8 & 255);
                            automatic int weight = (fx < 128 ? 256 - fx : fx) * (fy < 128 ? 256 - fy : fy);
                            u = u >>> 16;
                            v = v >>> 16;
                            if (!ctrl[12] && (u < 0 || u > 7 || v < 0 || v > 7)) there = 1'b0;
                            // A size cast stays signed, and 3'(4) would be -4
                            else there = alphas[unsigned'(3'(ctrl[6] ? 7 - v : v))][unsigned'(3'(ctrl[5] ? 7 - u : u))] != 8'd0 &&
                                         !(faint && ctrl[26] && weight < 32768);
                        end
                        if (there) begin
                            for (int g = 0; g < 4; g++)
                                if (flags[row][col][g]) pairs[row][pair_bit[g][group-1]] = 1'b1;
                            flags[row][col][group-1] = 1'b1;
                            n_touch++;
                        end
                    end
            end
            descriptor(slot(n), 2, 0);
            foreach (pairs[y]) all_ |= pairs[y];
            write(IRQ_STATUS, 'hFF);

            // At times a frame that ends early comes first, some lines into it, with all of them in group 4
            if (one_in(3)) begin
                automatic int until_ = between(0, 37);
                automatic int unsigned ctrls [0:5];
                for (int i = 0; i < n; i++) begin
                    ctrls[i] = word(slot(i));
                    poke(slot(i), ctrls[i] & ~32'h0038_0000 | 32'h0020_0000);
                end
                pulse_frame();
                sprite_engine_frame_go(model, -1);
                cut_lines();
                while (!loaded) tick();
                next_expected = 0;
                for (int l = -2; l < until_; l++) begin
                    model_line(l);
                    pulse_line(l);
                    while (!quiet(l)) tick();
                end
                apb(1'b0, COLLISION, 0, 0, got, err);
                check(got, old, "COLLISION while a frame is drawn");
                apb(1'b0, IRQ_STATUS, 0, 0, got, err);
                check(got & (I_COLL | I_FRAME), 0, "no COLL while a frame is drawn");
                for (int i = 0; i < n; i++) poke(slot(i), ctrls[i]);
            end
            whole_frame();
            foreach (flags[y, x])
                check(32'(seen_flags[y][x]), 32'(flags[y][x]), $sformatf("the bench's own groups, frame %0d of them, line %0d, dot %0d", f, y, x));
            foreach (pairs[y])
                check(32'(seen_pairs[y]), 32'(pairs[y]), $sformatf("the bench's own pairs, frame %0d of them, line %0d", f, y));
            apb(1'b0, COLLISION, 0, 0, got, err);
            check(got, 32'(all_), $sformatf("COLLISION, frame %0d of them", f));
            old = got;
            apb(1'b0, IRQ_STATUS, 0, 0, got, err);
            check(got & I_COLL, all_ != 0 ? I_COLL : 0, "COLL when COLLISION isn't 0");
            if (f < 160) begin
                if (f % 4 == 0) check(32'($countones(all_)), 1, "two boxes that share one dot");
                else            check(32'(all_), 0, "two boxes that don't");
            end
            if (all_ == 0) n_none++;
            else           n_all++;
            sprite_engine_good_memory(model);
            bad_tex.delete();
        end
        check(32'(n_none > 100 && n_all > 100), 1, "frames in which groups touch, and some without");

        // The last line cut short about the first dot in which two groups meet, the 41st of its last
        // sprite: what is written in the clock in which the next line begins counts, what isn't doesn't
        height = 2;
        write(SCREEN, 'h0001_003F);
        for (int i = 0; i < 8; i++) begin
            for (int w = 0; w < 16; w++) poke(slot(i) + 32'(4 * w), 0);
            poke(slot(i), i == 0 ? 'h0008_0400 : i == 7 ? 'h0010_0400 : 'h400);
            poke(slot(i) + 8, i == 0 ? 32'd40 : 32'd0);
            poke(slot(i) + 12, i == 0 ? 'h0001_0000 : 'h0001_003F);
            poke(slot(i) + 20, i == 0 ? 'h0001_0000 : 'h0001_003F);
            poke(slot(i) + 28, 'h1080_8080);
        end
        descriptor(slot(8), 2, 0);
        for (int cut = 34; cut < 48; cut++) begin
            automatic int unsigned got;
            automatic bit          err;
            write(IRQ_STATUS, 'hFF);
            pulse_frame();
            sprite_engine_frame_go(model, -1);
            cut_lines();
            while (!loaded) tick();
            next_expected = 0;
            for (int n = -2; n < height; n++) begin
                if (n == 0) sprite_engine_cut(model, 1, 7, cut);
                model_line(n);
                pulse_line(n, n == 1);
                if (n == 0) while (written + int'(writing) < 1 + 6 * 64 + cut) tick();
                else while (!quiet(n)) tick();
            end
            tick();
            check(32'(seen_pairs[0]), 2, "the line before has them all");
            check(32'(seen_pairs[1]), cut > 40 ? 2 : 0, $sformatf("a line cut short after %0d dots of the second group", cut));
            apb(1'b0, IRQ_STATUS, 0, 0, got, err);
            check(got & (I_COLL | I_LATE), I_COLL | I_LATE, "COLL with a line that is late");
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // Smooth textures that repeat and whose last texel in a row, or last row, would have the same
    // place among the four kept lines as the first: rows of 64 bytes that don't begin with a line,
    // and sizes that aren't a power of two, for which each bit of the size less one is ANDed
    task automatic repeats_by_hand();
        pool      = 'h003E_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 24;
        write(SCREEN, 'h0017_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        descriptor(slot(4), 2, 0);
        for (int f = 0; f < 64; f++) begin
            for (int i = 0; i < 4; i++) begin
                automatic int format = (f / 8 + i) % 4;
                automatic int unsigned ctrl = 'h0400_1080 | 32'(format) << 8 | 32'(between(0, 3)) << 5 |
                                              32'(f % 4 == 3) << 11 | 32'(one_in(2)) << 27;
                poke(slot(i), ctrl);
                poke(slot(i) + 8, {16'(6 * i), 16'(between(-4, 4))});
                poke(slot(i) + 12, 'h0005_003F);
                poke(slot(i) + 16, TEXTURES + 32'(4096 * i) + 32'(8 * between(1, 3)));
                poke(slot(i) + 20, f % 2 == 0 ? {16'd7, 16'((128 >> format) - 1)} :
                                   {6'd0, 10'(between(0, 40)), 6'd0, 10'(between(0, 80))});
                // One in eight is as wide or as high as can be, and its end is on the screen
                if (f % 8 == 2) poke(slot(i) + 20, i % 2 == 0 ? 'h0007_03FF : 'h03FF_0007);
                poke(slot(i) + 24, 32'(between(0, 63)) << 16 | 32'(64 * between(1, 4)));
                poke(slot(i) + 28, 'h1080_8080);
                poke(slot(i) + 56, 0);
                if (f % 8 == 2) steps(slot(i), 'h1_1000, 0, 0, 'h1_1000, 'h3E0_0000 + longint'(between(0, 'hFFFF)),
                                      'h3FD_0000 + longint'(between(0, 'hFFFF)));
                else
                steps(slot(i), longint'(between(30000, 150000)), longint'(between(-9000, 9000)),
                      longint'(between(-20000, 20000)), longint'(between(30000, 90000)),
                      longint'(between(0, 'h7F_FFFF)), longint'(between(0, 'h7F_FFFF)));
            end
            whole_frame();
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // A smooth sprite of one line, with 32 bytes of its texture that can't be read. Every texel that
    // a dot needs may be the one, and BUS_ERR has to come when one is needed and not otherwise:
    // half of the time the dots are in the middle of their texels and need no neighbours. Then
    // the same with a new frame in the clock before the first such dot is written: that raises nothing
    task automatic errors_by_hand();
        automatic int n_with = 0, n_without = 0, n_dropped = 0;
        pool      = 'h003F_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 2;
        descriptor(slot(0), 'h400, 0);
        descriptor(slot(1), 2, 0);
        write(SCREEN, 'h0001_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        for (int f = 0; f < 160; f++) begin
            automatic int unsigned a = TEXTURES + 32'(32 * between(0, 7));
            automatic int unsigned got, want;
            automatic bit          err;
            automatic int          first_bad = -1;
            automatic bit          even = one_in(2);
            poke(slot(0), 'h0400_0B80 | 32'(between(0, 3)) << 5 | 32'(one_in(2)) << 27);
            poke(slot(0) + 8, 32'd0);
            poke(slot(0) + 12, 'h0000_000F);
            poke(slot(0) + 16, TEXTURES);
            poke(slot(0) + 20, 'h0003_000F);
            poke(slot(0) + 24, 128);
            poke(slot(0) + 28, 'h1080_8080);
            poke(slot(0) + 56, 0);
            steps(slot(0), even ? 'h1_0000 : longint'(between('h8000, 'hFFFF)), 0, 0, 'h1_0000,
                  (longint'(between(0, 7)) <<< 16) + (even ? 'h8000 : longint'(between(0, 'hFFFF))),
                  (longint'(between(0, 3)) <<< 16) + (one_in(2) ? 'h8000 : longint'(between(0, 'hFFFF))));
            bad_tex[a >> 5] = 1'b1;
            sprite_engine_bad_memory(model, a, 32);
            whole_frame();
            void'(sprite_engine_read(model, IRQ_STATUS, want));
            apb(1'b0, IRQ_STATUS, 0, 0, got, err);
            check(got & I_BUS_ERR, want & I_BUS_ERR, "BUS_ERR of a smooth sprite");
            write(IRQ_STATUS, 'hFF);
            if ((want & I_BUS_ERR) == 0) n_without++;
            else n_with++;
            for (int d = 15; d >= 0; d--) begin // Which dot is the first?
                automatic four_t lines_;
                automatic bit    gives;
                cache_lines(place_of(0, 0), 0, d, lines_, gives);
                foreach (lines_[k]) if (lines_[k] == longint'(a >> 5)) first_bad = d;
            end
            check(32'(first_bad >= 0), 32'((want & I_BUS_ERR) != 0), "the bench knows which dots have the error");
            if (first_bad > 0) begin
                pulse_frame();
                sprite_engine_frame_go(model, -1);
                cut_lines();
                while (!loaded) tick();
                next_expected = 0;
                pulse_line(-2);
                while (!quiet(-2)) tick();
                pulse_line(-1);
                while (written + int'(writing) < first_bad) tick();
                frame_go = 1'b1;
                tick();
                frame_go = 1'b0;
                sprite_engine_frame_go(model, -1);
                cut_lines();
                while (!loaded) tick();
                apb(1'b0, IRQ_STATUS, 0, 0, got, err);
                check(got & I_BUS_ERR, 0, "BUS_ERR of a dot that a new frame has dropped");
                n_dropped++;
                for (int n = -2; n < height; n++) begin
                    model_line(n);
                    pulse_line(n);
                    while (!quiet(n)) tick();
                end
                tick();
                write(IRQ_STATUS, 'hFF);
            end
            sprite_engine_good_memory(model);
            bad_tex.delete();
        end
        check(32'(n_with > 20 && n_without > 20 && n_dropped > 10), 1, "smooth sprites with errors and without");
    endtask

    // Textures whose rows are as far apart as the cache is large, one row on for every dot or two:
    // each line drives the one just asked for out of its place, and is wanted again soon after
    task automatic conflicts_by_hand();
        pool      = 'h003C_0000;
        bad_first = '1;
        bad_last  = 0;
        pace      = 0;
        begun     = 1'b0;
        height    = 4;
        write(SCREEN, 'h0003_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        descriptor(slot(4), 2, 0);
        for (int f = 0; f < 48; f++) begin
            speed = f % 2 == 0 ? 3 : 1;
            delay = between(1, 40);
            for (int i = 0; i < 4; i++) begin
                poke(slot(i), 'h1080 | 32'(between(0, 3)) << 8 | (f >= 24 ? 'h0400_0000 : 0));
                poke(slot(i) + 8, 32'(between(0, 40)));
                poke(slot(i) + 12, 32'(3 << 16 | between(8, 63)));
                poke(slot(i) + 16, TEXTURES + 32'(32 * between(0, 7)));
                // Or the texture of the sprite before with one bit of its address changed, where there
                // is nothing but zeros: neither the tags nor the four kept lines may take it for that
                if (i % 2 == 1) poke(slot(i) + 16, word(slot(i-1) + 16) ^ (32'h8000_0000 >> (f / 2 % 16)));
                poke(slot(i) + 20, one_in(2) ? 'h0003_000F : 'h0001_0007);
                poke(slot(i) + 24, 32'(between(0, 63)) << 16 | 32'(1024 * CACHE_KB));
                poke(slot(i) + 28, 'h1080_8080);
                poke(slot(i) + 56, 0);
                steps(slot(i), longint'(between(0, 40000)), 0, longint'(between(25000, 80000)), 'h4000,
                      longint'(between(0, 'hFFFFF)), longint'(between(0, 'hFFFFF)));
                if (i % 2 == 1) begin           // And it begins where that one ends
                    for (int w = 8; w < 14; w++) poke(slot(i) + 32'(4 * w), word(slot(i-1) + 32'(4 * w)));
                    poke(slot(i), word(slot(i-1)));
                    poke(slot(i) + 8, word(slot(i-1) + 8));
                    poke(slot(i) + 12, word(slot(i-1) + 12));
                    poke(slot(i) + 20, word(slot(i-1) + 20));
                end
            end
            whole_frame();
        end
        write(IRQ_STATUS, 'hFF);
    endtask

    // Steps at the ends of their range in the largest box there is, whose far corner is on the
    // screen: sums of up to three times 2^31. A dot has a texel where the sum is in the texture,
    // and none where it is off by 2^32, which 32 bits would take for the same
    task automatic ends_by_hand();
        automatic int n_in = 0, n_off_ = 0;
        pool      = 'h003B_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        delay     = 10;
        pace      = 0;
        begun     = 1'b0;
        height    = 34;
        write(SCREEN, 'h0021_003F);
        write(CTRL, 1);
        write(LIST_ADR, pool);
        descriptor(slot(6), 2, 0);
        for (int f = 0; f < 60; f++) begin
            for (int i = 0; i < 6; i++) begin
                automatic int     dx = 960 + between(0, 63), dy = 990 + between(0, 33);
                automatic bit     up = one_in(2), vp = one_in(2), same = one_in(2);
                automatic longint less = longint'(between(0, 40000));
                // With A and B of one sign U0 is out of its reach by 2^32, and what is written
                // is right in its 32 bits only
                automatic longint a = up ? 64'h1F_FFFF - less : -64'h20_0000 + less;
                automatic longint b = (up == same) ? 64'h1F_FFFF : -64'h20_0000;
                automatic longint c = one_in(2) ? 0 : (vp ? 64'h1F_FFFF : -64'h20_0000);
                automatic longint d = (c == 0) ? (one_in(2) ? 64'h100 : (vp ? 64'h1F_FFFF : -64'h20_0000)) :
                                      (vp ? -64'h20_0000 : 64'h1F_FFFF);
                automatic longint u = place_in(between(0, 1023)) - a * dx - b * dy;
                automatic longint v = place_in(between(0, 1023)) - c * dx - d * dy;
                if (u != longint'(signed'(32'(u)))) begin
                    u = longint'(signed'(32'(u)));
                    n_off_++;
                end
                else n_in++;
                poke(slot(i), (one_in(2) ? 'h480 : 'h2180) | (one_in(2) ? 32'(between(1, 3)) << 26 : 0));
                poke(slot(i) + 8, {-16'd990, -16'd960});
                poke(slot(i) + 12, 'h03FF_03FF);
                poke(slot(i) + 16, TEXTURES);
                poke(slot(i) + 20, 'h03FF_03FF);
                poke(slot(i) + 24, 32'(between(0, 63)) << 16 | 32'd8);
                poke(slot(i) + 28, {8'h10, 8'(rnd() | 'h40), 8'(rnd() | 'h40), 8'(rnd() | 'h40)});
                poke(slot(i) + 56, 0);
                if (i % 2 == 0) steps(slot(i), a, b, c, d, u, v);
                else            steps(slot(i), c, d, a, b, v, u);
            end
            whole_frame();
        end
        check(32'(n_in > 60 && n_off_ > 60), 1, "sums that are in the texture, and some off by 2^32");
        write(IRQ_STATUS, 'hFF);
    endtask

    // The scenes that sprite_engine_budget.py has written to a file, each line's clocks held
    // against the script's own, and the script's against line_clocks
    task automatic budget_from_file(input string path);
        automatic int file = $fopen(path, "r");
        automatic int scenes = 0, n_lines_ = 0, wait_, sprites, lines_, got;
        string        name;
        check(32'(file != 0), 1, {"can read ", path});
        pool      = 'h0060_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        pace      = 0;
        begun     = 1'b0;
        while (file != 0 && $fscanf(file, "%s %d %d %d", name, wait_, sprites, lines_) == 4) begin
            automatic int unsigned most = 0, all_ = 0;
            automatic int          want [] = new [lines_];
            for (int i = 0; i < sprites; i++)
                for (int w = 0; w < 14; w++) begin
                    automatic int unsigned data;
                    got = $fscanf(file, "%h", data);
                    check(got, 1, "a word of a sprite");
                    poke(slot(i) + 32'(4 * w), data);
                end
            for (int i = 0; i < lines_; i++) begin
                got = $fscanf(file, "%d", want[i]);
                check(got, 1, "a line's clocks");
            end
            for (int i = 0; i < sprites; i++) begin
                poke(slot(i) + 56, 0);
                poke(slot(i) + 60, 0);
            end
            descriptor(slot(sprites), 2, 0);
            height = lines_;
            delay  = wait_;
            write(SCREEN, 32'((lines_ - 1) << 16) | 32'(LINE_WIDTH - 1));
            write(CTRL, 1);
            write(LIST_ADR, pool);
            pulse_frame();
            sprite_engine_frame_go(model, -1);
            cut_lines();
            wait_loaded();
            for (int n = -2; n < height; n++) begin
                model_line(n);
                next_expected = 0;
                if (n >= -1 && n + 1 < height) begin
                    line_clocks(n + 1, next_expected, next_reading);
                    check(want[n + 1], next_expected, $sformatf("%s, line %0d: the script's clocks", name, n + 1));
                    next_expected = want[n + 1];
                    n_lines_++;
                end
                pulse_line(n);
                while (!quiet(n)) tick();
                if (n >= -1 && n + 1 < height) begin
                    all_ += 32'(u_dut.w_clocks);
                    if (32'(u_dut.w_clocks) > most) most = 32'(u_dut.w_clocks);
                end
            end
            tick();
            $display("%-26s busiest line %5d clocks, mean %5d", name, most, all_ / 32'(lines_));
            write(IRQ_STATUS, 'hFF);
            scenes++;
        end
        if (file != 0) $fclose(file);
        check(32'(scenes > 0), 1, "there are scenes");
        $display("%0d scenes, %0d lines: every line takes the clocks of the script", scenes, n_lines_);
    endtask

    // Loading stopped in each clock there is, by line -2 and by a new frame. Only the first
    // sprite is on the screen, so a search that starts wrongly loses it
    task automatic stops_by_hand();
        height    = 2;
        pool      = 'h0020_0000;
        bad_first = '1;
        bad_last  = 0;
        speed     = 3;
        for (int i = 0; i < 3; i++) begin
            descriptor(slot(i), 'h400, 0);
            poke(slot(i) + 8, (i == 0) ? 32'd0 : {16'd20, 16'd0});
            poke(slot(i) + 12, {16'd1, 16'd0});
        end
        descriptor(slot(3), 2, 0);
        for (int after = 0; after < 190; after++)
            for (int again = 0; again < 2; again++) begin
                write(SCREEN, {16'd1, 16'd39}); // The traffic in lines() may have changed them
                write(CTRL, 1);
                write(LIST_ADR, pool);
                stopped_frame(again != 0, after);
                repeat (2) tick();
                check_status("after a list that was stopped");
                check_table();
                lines();
            end
        check(32'(n_stopped > 150 && n_again > 150), 1, "most of them were stopped");
        next_stop = NEVER;                      // lines() may have left the display a limit,
        next_bg_stop = NEVER;                   // and the background
        bg_pace   = 0;
    endtask

    //-----------------------------------------------------------------------------------
    // The test
    //-----------------------------------------------------------------------------------
    initial begin : TEST
        int    frames;
        string budget;
        bit    only_budget;
        only_budget = ($value$plusargs("BUDGET=%s", budget) != 0);
        seed   = 1;
        frames = FRAMES;
        void'($value$plusargs("SEED=%d", seed));
        void'($value$plusargs("FRAMES=%d", frames));
        rnd_state = seed * 32'h9E37_79B9 + 32'd1;
        mem_state = seed * 32'h85EB_CA6B + 32'd1;
        bad_first = '1;
        speed     = 1;
        delay     = 30;
        in_lines  = 1'b0;
        spare     = 0;
        main_pri  = 3'd0;
        begun     = 1'b0;
        drawable     = 1'b1;
        tame         = 1'b1;
        crowd        = 2;
        lost_known = 1'b1;
        width     = LINE_WIDTH;
        times     = 1;
        next_dots = 0;
        next_expected = 0;
        next_reading = 1'b0;
        next_stop = NEVER;
        next_bg_stop = NEVER;
        bg_pace   = 0;
        behind_kind = 0;
        next_bg_on = 1'b1;
        n_bg_off = 0;
        again_differs = 1'b0;
        foreach (behind_dots[x]) behind_dots[x] = 0;
        draw_line = -1;
        pace_state = seed * 32'hC2B2_AE35 + 32'd1;
        back_state = seed * 32'h27D4_EB2F + 32'd1;
        foreach (pal[i]) pal[i] = 0;
        model = sprite_engine_new(MAX_SPRITES, LINE_SPRITES, LINE_WIDTH, CACHE_KB, int'(BG_IN));
        reset();
        for (int unsigned a = 0; a < 32'(POOL); a += 4) poke(TEXTURES + a, texture_word());
        write(PAL_ADR, 0);
        for (int i = 0; i < 1024; i++) write(PAL_DAT, palette_entry());
        write(WAVE_ADR, 0);
        for (int i = 0; i < 1024; i++) write(WAVE_DAT, wave_word());
        if (only_budget) begin
            budget_from_file(budget);
            frames = 0;
        end
        else begin
            clocks_by_hand();
            late_by_hand();
            limits_by_hand();
            stops_by_hand();
            clearing_by_hand();
            late_reads_by_hand();
            turned_by_hand();
            behind_kind = 1;                    // For these the bench knows what is behind
            full_size_by_hand();
            windows_by_hand();
            waves_by_hand();
            mixes_by_hand();
            behind_kind = 0;
            blend_by_hand();
            background_by_hand();
            collisions_by_hand();
            repeats_by_hand();
            errors_by_hand();
            conflicts_by_hand();
            ends_by_hand();
        end
        if (!only_budget && MAX_SPRITES >= 136 && LINE_SPRITES >= 128 && LINE_WIDTH == 640 && CACHE_KB == 16)
            budget_by_hand();
        repeat (frames) if (failed <= 40) random_frame();
        for (int i = 0; i < 1024; i++) check(pal[i], sprite_engine_palette(model, i), $sformatf("palette %0d", i));

        $display("%0d frames in %0d clocks: %0d sprites loaded, %0d lines with %0d sprites found;",
                 n_frames, clocks, n_sprites, n_lines, n_entries);
        $display("pictures: %0d frames, %0d dots compared; %0d frames with every line twice;",
                 n_drawable, n_dots, n_double);
        $display("textures: %0d IDX4, %0d IDX8, %0d ARGB1555, %0d ARGB8888, %0d in blocks; %0d SOLID;",
                 n_format[0], n_format[1], n_format[2], n_format[3], n_blocks, n_format[4]);
        $display("%0d scaled, turned or slanted, %0d lines and %0d dots of them, %0d with a texel to read; %0d repeat;",
                 n_affine, n_turned_lines, n_turned_dots, n_turned_tex, n_wrap);
        $display("%0d smooth, %0d of them with EDGE, %0d lines and %0d dots of them, %0d with several lines to fetch,",
                 n_smooth, n_edge, n_smooth_lines, n_smooth_dots, n_split);
        $display("%0d texels sent aside where a texture repeats; %0d dots at full size, smooth as sharp;",
                 n_apart, n_equal);
        $display("%0d with an ALPHA of 1 to 15, %0d with ADD; %0d dots of layers over each other;", n_see, n_add, n_layers);
        $display("%0d with WAVE, moved on %0d of their lines; %0d with a MIX;", n_wave, n_waved_lines, n_mixes);
        $display("%0d with MESH, %0d inside a window and %0d outside; %0d dots hidden; %0d dots by the bench's own rule;",
                 n_mesh, n_inside, n_outside, n_hidden, n_ruled);
        $display("%0d in a group, %0d of them with ALPHA 0; %0d lines on which groups meet, %0d without; %0d dots' flags,",
                 n_group, n_box, n_met, n_apart_, n_flags);
        $display("%0d dots in groups by the bench's own rule;", n_touch);
        $display("lines on which 11, 12, 13, 14, 22, 23, 24, 33, 34, 44 meet: %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d;",
                 n_pair[0], n_pair[1], n_pair[2], n_pair[3], n_pair[4], n_pair[5], n_pair[6], n_pair[7],
                 n_pair[8], n_pair[9]);
        $display("reads of textures: %0d; %0d frames with some that can't be read;", n_tex_reads, n_tex_bad);
        if (BG_IN)
            $display("background: off in %0d frames; %0d dots given; %0d in front of sprites, %0d seen through them; %0d lines without all of it;",
                     n_bg_off, n_back, n_behind, n_mixed, n_starved);
        $display("lines: %0d shown whole, %0d not taken in time; %0d cut short, %0d just finished;",
                 n_shown, n_unshown, n_cut, n_whole);
        $display("clocks: %0d lines without reads timed, %0d with;",
                 n_timed, n_clocked);
        $display("lists: %0d full, %0d endless, %0d stopped by a line, %0d by a frame;",
                 n_full, n_endless, n_stopped, n_again);
        $display("frames: %0d with LIST_ERR, %0d with BUS_ERR, %0d with OVER, %0d not loaded, %0d ended early;",
                 n_list_err, n_bus_err, n_over, n_off, n_short);
        $display("%0d register reads and %0d writes", n_reads, n_writes);
        if (frames >= 100)
            check(32'(n_full > 0 && n_endless > 0 && n_stopped > 0 && n_again > 0 && n_list_err > 0 &&
                      n_bus_err > 0 && n_off > 0 && n_over > 0 && n_double > 0 && n_unshown > 0 &&
                      n_cut > 0 && n_whole > 0 && n_short > 0 &&
                      n_affine > 0 && n_wrap > 0 && n_smooth > 0 && n_edge > 0 && n_split > 0 && n_apart > 0 &&
                      n_wave > 0 && n_waved_lines > 0 && n_mixes > 0 && n_see > 0 && n_add > 0 && n_mesh > 0 && n_inside > 0 && n_outside > 0 && n_hidden > 0 &&
                      n_group > 0 && n_box > 0 && n_met > 0 && n_apart_ > 0 &&
                      (!BG_IN || (n_behind > 0 && n_mixed > 0 && n_starved > 0 && n_bg_off > 0))), 1,
                  "every kind of frame came up");
        if (failed == 0)
            $display("PASS: %0d checks, seed %0d, %0d x %0d sprites", checks, seed, MAX_SPRITES, LINE_SPRITES);
        else
            $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        sprite_engine_free(model);
        $finish;
    end : TEST

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sprite_engine
    #(  .MAX_SPRITES (MAX_SPRITES), .LINE_SPRITES (LINE_SPRITES), .LINE_WIDTH (LINE_WIDTH), .CACHE_KB (CACHE_KB),
        .DOT_FIFO (DOT_FIFO), .BG_IN (BG_IN))
    u_dut
    (   .i_clk       (clk),       .i_rst_n    (rst_n),
        .i_psel      (psel),      .i_penable  (penable),  .i_pwrite  (pwrite),  .i_paddr   (paddr),
        .i_pwdata    (pwdata),    .i_pstrb    (pstrb),    .o_pready  (pready),  .o_prdata  (prdata),
        .o_pslverr   (pslverr),   .o_irq      (irq),
        .o_araddr    (araddr),    .o_arlen    (arlen),    .o_arsize  (arsize),  .o_arburst (arburst),
        .o_arvalid   (arvalid),   .i_arready  (arready),  .i_rdata   (rdata),   .i_rresp   (rresp),
        .i_rlast     (rlast),     .i_rvalid   (rvalid),   .o_rready  (rready),
        .i_frame_go  (frame_go),  .i_line_go  (line_go),  .i_line    (line_no),
        .i_bg_on     (bg_on),
        .i_bg_valid  (bg_valid),  .o_bg_ready (bg_ready), .i_bg_rgb  (w_bg_rgb), .i_bg_pri (w_bg_pri),
        .o_pix_valid (pix_valid), .i_pix_ready(pix_ready), .o_pix_rgb (pix_rgb), .o_pix_last(pix_last));

    sprite_engine_find
    #(  .MAX_SPRITES (MAX_SPRITES), .LINE_SPRITES (LINE_SPRITES))
    u_second
    (   .i_clk       (clk),                 .i_rst_n    (rst_n),
        .i_tab_wr    (u_dut.w_tab_wr),      .i_tab_adr  (u_dut.w_tab_adr),
        .i_tab_dat   (u_dut.w_tab_dat),     .i_count    (u_dut.w_count),
        .i_wave_wr   (u_dut.w_wave_wr),     .i_wave_adr (u_dut.w_wave_adr),
        .i_wave_dat  (u_dut.w_wave_dat),    .i_wave_strb(u_dut.w_wave_strb),
        .i_frame_go  (frame_go),            .i_go       (u_dut.w_find_go),
        .i_line      (u_dut.w_find_line),   .i_width    (u_dut.w_width),
        .o_done      (rd_said[0]),          .o_kept     (rd_said_kept),
        .o_over      (rd_said[1]),          .o_late     (rd_said[2]),
        .i_rd_odd    (rd_odd),              .i_rd_place (rd_place),     .i_rd_beat (rd_beat),
        .o_rd_kept   (rd_kept),             .o_rd_shift (rd_shift),
        .o_rd_dat   (rd_dat));

endmodule : sprite_engine_tb
`default_nettype wire
