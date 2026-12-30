//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_tb.sv
//  Module:      sprite_engine_tb
//  Description:
//      The sprite engine's RTL against its reference model (hvl/c_model, over DPI). Both
//      get the same register writes, memory and raster. Compared so far, for build step 2:
//      every register read, the interrupts, the table after each list and the list of every
//      line. Frames are random: straight, woven and wild lists with links, calls, skips,
//      origins and animation, lists that never end or are too long, reads with errors, and
//      lists that aren't loaded in time. Three parts are by hand: the clocks, a search that
//      is cut short, and loading stopped in each clock there is.
//
//      The AXI memory answers after 20 to 60 clocks, holds back at random and is away at
//      times. +SEED=<n> and +FRAMES=<n> give other and more frames.
//
//      Nothing draws yet, so the model is told that every line runs out of time before its
//      first dot. What comes of that, LATE and the low half of STAT_LOST, is not compared.
//
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_tb
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          MAX_SPRITES  = 256,  // As in the RTL
    parameter int          LINE_SPRITES = 128,
    parameter int          LINE_WIDTH   = 640,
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
    localparam int unsigned LINE_IRQ   = 'h30;
    localparam int unsigned STAT_LIST  = 'h60;
    localparam int unsigned STAT_LOST  = 'h68;
    localparam int unsigned PAL_DAT    = 'h70;

    localparam int unsigned I_LIST     = 'h01;          // Interrupts
    localparam int unsigned I_LINE     = 'h02;
    localparam int unsigned I_FRAME    = 'h04;
    localparam int unsigned I_OVER     = 'h08;
    localparam int unsigned I_LATE     = 'h10;
    localparam int unsigned I_LIST_ERR = 'h40;
    localparam int unsigned I_BUS_ERR  = 'h80;
    localparam int unsigned COMPARED   = 'hFF & ~I_LATE;

    // Clocks from a line to the next: a search has to end in between
    localparam int LINE_CLOCKS = MAX_SPRITES + 8;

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
    wire                bg_ready;
    wire                pix_valid;
    wire  [23:0]        pix_rgb;
    wire                pix_last;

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
    int                 speed;                  // 0: as fast as can be, 1: 20 to 60, 2: slow

    // What the frames had in them
    int                 n_frames, n_sprites, n_lines, n_entries, n_over, n_list_err, n_bus_err;
    int                 n_full, n_endless, n_stopped, n_again, n_off, n_reads, n_writes;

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
        else if (rvalid && rready && rlast) delivered <= delivered + 1;
        if (u_dut.w_list_done) begin
            // With frame_go in the same clock it is the frame before's
            if (!frame_go) loaded <= 1'b1;
            reads_done <= int'(u_dut.u_sprite_engine_list.r_reads);
            check(32'(busy), 0, "a read is on its way when LIST comes");
        end
        if (line_go) found <= 1'b0;
        if (u_dut.w_found) begin
            found    <= !line_go;
            found_at <= clocks;
        end
        if (u_dut.w_pal_wr)
            for (int b = 0; b < 4; b++)
                if (u_dut.w_pal_strb[b]) pal[u_dut.w_pal_adr][8*b +: 8] <= 8'({2'b0, u_dut.w_pal_dat} >> 8*b);
        check(32'({pix_valid, bg_ready}), 0, "no dots yet");
        // A list takes at most 4 x MAX_SPRITES reads, and no read takes this long
        idle <= (frame_go || line_go || !rst_n) ? 0 : idle + 1;
        if (idle > 4 * MAX_SPRITES * 1000) begin
            $display("SIMULATION FAIL: a list that never ends to load, in frame %0d", n_frames);
            $finish;
        end
    end : WATCH

    //-----------------------------------------------------------------------------------
    // The memory: one burst at a time, as the loader asks
    //-----------------------------------------------------------------------------------
    bit          busy;                          // A burst has been taken and isn't over
    int          wait_clocks;                   // Until its next beat
    int          away;                          // Clocks for which no address is taken
    int unsigned burst;                         // Its address
    int          beat;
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
            busy        <= 1'b0;
            was_waiting <= 1'b0;
            away        <= 0;
        end
        else begin
            // The address channel's rules, and those of section 9
            if (was_waiting) begin
                check(32'(arvalid), 1, "ARVALID was taken back");
                check(araddr, was_adr, "ARADDR changed while it waited");
            end
            was_waiting <= arvalid && !arready;
            was_adr     <= araddr;
            if (arvalid && arready) begin
                check(32'(busy), 0, "a second read before the first has ended");
                check({araddr[5:0], arlen, 1'b0, arsize, 2'b0, arburst},
                      {6'd0, 4'd7, 1'b0, 3'd3, 2'b0, 2'b01}, "the burst");
                busy        <= 1'b1;
                burst       <= araddr;
                beat        <= 0;
                wait_clocks <= (speed == 0) ? 0 : (speed == 1) ? mem_between(20, 60) :
                               (speed == 2) ? mem_between(60, 300) : 30;
            end
            if (away > 0) away <= away - 1;
            else if (speed inside {1, 2} && mem_between(1, 200) == 1) away <= mem_between(1, 200);
            arready <= (speed inside {0, 3}) || (away == 0 && mem_between(1, 3) != 1);

            if (rvalid && rready) begin
                rvalid <= 1'b0;
                if (rlast) busy <= 1'b0;
            end
            if (busy && (!rvalid || rready) && !(rvalid && rlast)) begin
                if (wait_clocks > 1) wait_clocks <= wait_clocks - 1;
                else if ((speed inside {0, 3}) || mem_between(1, 5) != 1) begin
                    automatic int unsigned a = burst + 32'(8 * beat);
                    rvalid <= 1'b1;
                    rdata  <= {word(a + 4), word(a)};
                    rresp  <= ((a >> 5) >= bad_first && (a >> 5) <= bad_last)
                              ? (mem_between(0, 1) == 1 ? 2'b10 : 2'b11) : 2'b00;
                    rlast  <= (beat == 7);
                    beat   <= beat + 1;
                end
            end
        end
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
            IRQ_STATUS: mask = COMPARED;
            IRQ_RAW:    mask = 0;               // The model has no clocks, so no such moment
            STAT_LOST:  mask = 'hFFFF_0000;
            default:    ;
        endcase
        check(32'(!err), mapped, $sformatf("PSLVERR, read %03x", adr));
        check(got & mask, want & mask, $sformatf("read %03x", adr));
        n_reads++;
    endtask

    // The interrupts, and the pin
    task automatic check_status(input string when_);
        int unsigned got, want, enabled;
        bit          err;
        void'(sprite_engine_read(model, IRQ_STATUS, want));
        void'(sprite_engine_read(model, IRQ_ENABLE, enabled));
        apb(1'b0, IRQ_STATUS, 0, 0, got, err);
        check(got & COMPARED, want & COMPARED, {"IRQ_STATUS ", when_});
        check(got & I_LATE, 0, {"LATE ", when_});
        check(32'(irq), 32'((want & enabled & COMPARED) != 0), {"the interrupt pin ", when_});
    endtask

    // A line for LINE_IRQ. The lowest ten bits of lines -2 and -1 are 1022 and 1023
    function automatic int unsigned likely_line();
        return one_in(4) ? between(1021, 1023) : between(0, sprite_engine_height(model));
    endfunction

    // Anything software might do. The model is done with a list or a search at once, so while
    // one goes on the interrupts are left alone
    task automatic traffic(input bit working);
        int unsigned adr, data, strobes;
        adr     = one_in(12) ? rnd() & 'hFFF : 4 * between(0, 30) + between(0, 3);
        data    = one_in(3) ? rnd() & 'h03FF_03FF : rnd();
        strobes = one_in(3) ? between(0, 15) : 15;
        if (one_in(4)) adr = PAL_DAT;
        if (one_in(2)) begin
            if (!(working && (adr & 'hFFC) == IRQ_STATUS)) read(adr);
        end
        else begin
            if ((adr & 'hFFC) == LINE_IRQ) data = likely_line();
            if (!(working && (adr & 'hFFC) == IRQ_STATUS)) write(adr, data, strobes);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The raster
    //-----------------------------------------------------------------------------------
    task automatic pulse_frame();
        tick();
        frame_go = 1'b1;
        tick();
        frame_go = 1'b0;
    endtask
    task automatic pulse_line(input int n);
        tick();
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
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Lists
    //-----------------------------------------------------------------------------------
    int          height;                        // This frame's screen
    int unsigned pool;                          // Where its descriptors are
    int          slots;                         // How many places there are

    function automatic int unsigned slot(input int n);
        return pool + 32'(64 * n);
    endfunction

    function automatic int unsigned place16();  // An x and a y, mostly on the screen
        automatic int x = between(-80, LINE_WIDTH + 40);
        automatic int y = one_in(3) ? between(0, 7) : between(-40, height + 10);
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
        poke(adr + 12, box);
    endtask

    // CTRL: random, with the fields that the loader looks at given
    function automatic int unsigned control(input int kind, input bit skip, input int jump);
        automatic int unsigned c = rnd() & ~32'h0000_071F;
        automatic int unsigned format = one_in(300) ? between(5, 7) : between(0, 4);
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

    int unsigned first;                         // LIST_ADR
    bit          begun;                         // The raster is at line -2 already

    task automatic random_list();
        int n;
        slots = 2 * MAX_SPRITES + 32;
        pool  = {12'(rnd()), 20'd0} + 32'(64 * between(0, 1000));
        if (one_in(6)) pool = 32'd0 - 32'(64 * between(1, slots));     // Over the end of memory
        first = pool;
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
        if (one_in(4)) begin
            automatic int unsigned a = slot(between(0, one_in(2) ? slots - 1 : 5)) + 32'(32 * between(0, 1));
            bad_first = a >> 5;
            bad_last  = a >> 5;
            sprite_engine_bad_memory(model, a, 32);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // A frame
    //-----------------------------------------------------------------------------------
    task automatic settings();
        height = one_in(25) ? between(200, 1024) : between(1, 50);
        write(SCREEN, {6'(rnd()), 10'(height - 1), 6'(rnd()), 10'(one_in(3) ? rnd() : 32'(LINE_WIDTH - 1))});
        write(CTRL, (rnd() & ~32'd1) | 32'(!one_in(12)));
        write(LINE_IRQ, likely_line());
        write(IRQ_ENABLE, rnd());
        if (one_in(2)) write(IRQ_STATUS, rnd());
    endtask

    // The list's end, the lines and the counts; the model has had its frame_go
    task automatic lines();
        int unsigned status;
        for (int n = -2; n < height; n++) begin
            automatic int unsigned went;
            sprite_engine_line_go(model, n);
            if (!begun) pulse_line(n);          // stopped_frame has given line -2 already
            begun = 1'b0;
            went = clocks;
            if (n % 4 == 0) for (int i = between(0, 2); i > 0; i--) traffic(1'b1);
            while (clocks < went + 32'(LINE_CLOCKS)) tick();
            if (n % 4 == 1) for (int i = between(0, 2); i > 0; i--) traffic(1'b0);
            if (n + 2 < height) begin
                check_list(n + 2);
                check(32'(int'(found_at) - int'(went) <= int'(u_dut.w_count) + 4), 1, "a search's clocks");
            end
            else check(32'(found), 0, "no search past the last line");
            check_status("after a line");
        end
        read(STAT_LIST);
        read(STAT_LOST);
        read('h38);
        void'(sprite_engine_read(model, IRQ_STATUS, status));
        if ((status & I_OVER) != 0) n_over++;
        write(IRQ_STATUS, 'hFF);
        check_status("after it was cleared");
    endtask

    task automatic cut_lines();
        for (int y = 0; y < height; y++) sprite_engine_cut(model, y, 0, 0);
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
        speed = one_in(6) ? 0 : one_in(20) ? 2 : 1;
        settings();
        random_list();
        write(LIST_ADR, first | (rnd() & 63));
        void'(sprite_engine_read(model, CTRL, control_));
        on = control_[0];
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
    bit          was_loaded;
    int          was_given;
    int          ends;                          // Lists that have ended since the last frame_go
    int          first_reads;                   // Descriptors of the first of them
    always @(posedge clk) begin : STANDING
        if (frame_go || line_go) begin
            was_loaded <= loaded || u_dut.w_list_done;
            was_given  <= int'(delivered) + int'(rvalid && rready && rlast);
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
            poke(slot(i) + 8, (i < LINE_SPRITES / 2) ? 32'd0 : {16'(20 + i % 2), 16'd0});
            poke(slot(i) + 12, 0);
        end
        descriptor(slot(MAX_SPRITES), 2, 0);
        write(SCREEN, {16'd39, 16'd39});
        write(CTRL, 1);
        write(LIST_ADR, pool);
        pulse_frame();
        went = clocks;
        wait_loaded();
        $display("%0d sprites loaded in %0d clocks, %0d.%0d each, with 30 clocks to a read's first beat",
                 MAX_SPRITES, clocks - went, (clocks - went) / 32'(MAX_SPRITES),
                 (clocks - went) * 10 / 32'(MAX_SPRITES) % 10);
        check(32'(clocks - went <= 32'(48 * (MAX_SPRITES + 1))), 1, "at most 48 clocks a descriptor");
        write(IRQ_STATUS, 'hFF);
        pulse_line(-2);
        repeat (LINE_SPRITES / 4) tick();
        pulse_line(-1);
        apb(1'b0, IRQ_STATUS, 0, 0, status, err);
        check(status, I_LATE, "LATE, when a search is cut short");
        kept = 32'(u_dut.u_sprite_engine_find.r_kept[0]);
        check(32'(kept > 0 && kept < 32'(LINE_SPRITES / 2)), 1, "some of the line's sprites were found");
        for (int i = 0; i < int'(kept); i++)
            check(32'(u_dut.u_sprite_engine_find.u_lists.mem[i]), i, "and they are the first ones");
        for (int n = 0; n < height; n++) begin
            repeat (MAX_SPRITES + 3) tick();    // MAX_SPRITES + 5 clocks from line to line
            if (n == 0) check(32'(u_dut.u_sprite_engine_find.r_kept[1]), 0, "nothing of it is on line 1");
            pulse_line(n);
        end
        repeat (4) tick();
        apb(1'b0, STAT_LOST, 0, 0, status, err);
        check(status, 1, "one line not finished, none with too many");
        // The model takes the same frame, so that FRAME agrees
        sprite_engine_frame_go(model, -1);
        cut_lines();
        for (int n = -2; n < height; n++) sprite_engine_line_go(model, n);
        write(IRQ_STATUS, 'hFF);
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
    endtask

    //-----------------------------------------------------------------------------------
    // The test
    //-----------------------------------------------------------------------------------
    initial begin : TEST
        int frames;
        seed   = 1;
        frames = FRAMES;
        void'($value$plusargs("SEED=%d", seed));
        void'($value$plusargs("FRAMES=%d", frames));
        rnd_state = seed * 32'h9E37_79B9 + 32'd1;
        mem_state = seed * 32'h85EB_CA6B + 32'd1;
        bad_first = '1;
        speed     = 1;
        begun     = 1'b0;
        foreach (pal[i]) pal[i] = 0;
        model = sprite_engine_new(MAX_SPRITES, LINE_SPRITES, LINE_WIDTH, 16, 0);
        reset();
        clocks_by_hand();
        stops_by_hand();
        repeat (frames) if (failed <= 40) random_frame();
        for (int i = 0; i < 1024; i++) check(pal[i], sprite_engine_palette(model, i), $sformatf("palette %0d", i));

        $display("%0d frames in %0d clocks: %0d sprites loaded, %0d lines with %0d sprites found;",
                 n_frames, clocks, n_sprites, n_lines, n_entries);
        $display({"lists: %0d full, %0d endless, %0d stopped by a line, %0d by a frame, ",
                  "%0d with LIST_ERR, %0d with BUS_ERR, %0d not loaded;"},
                 n_full, n_endless, n_stopped, n_again, n_list_err, n_bus_err, n_off);
        $display("%0d frames with OVER; %0d register reads and %0d writes", n_over, n_reads, n_writes);
        if (frames >= 100)
            check(32'(n_full > 0 && n_endless > 0 && n_stopped > 0 && n_again > 0 && n_list_err > 0 &&
                      n_bus_err > 0 && n_off > 0 && n_over > 0), 1, "every kind of list came up");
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
    #(  .MAX_SPRITES (MAX_SPRITES), .LINE_SPRITES (LINE_SPRITES), .LINE_WIDTH (LINE_WIDTH), .CACHE_KB (16))
    u_dut
    (   .i_clk       (clk),       .i_rst_n    (rst_n),
        .i_psel      (psel),      .i_penable  (penable),  .i_pwrite  (pwrite),  .i_paddr   (paddr),
        .i_pwdata    (pwdata),    .i_pstrb    (pstrb),    .o_pready  (pready),  .o_prdata  (prdata),
        .o_pslverr   (pslverr),   .o_irq      (irq),
        .o_araddr    (araddr),    .o_arlen    (arlen),    .o_arsize  (arsize),  .o_arburst (arburst),
        .o_arvalid   (arvalid),   .i_arready  (arready),  .i_rdata   (rdata),   .i_rresp   (rresp),
        .i_rlast     (rlast),     .i_rvalid   (rvalid),   .o_rready  (rready),
        .i_frame_go  (frame_go),  .i_line_go  (line_go),  .i_line    (line_no),
        .i_bg_valid  (1'b0),      .o_bg_ready (bg_ready), .i_bg_rgb  (24'd0),   .i_bg_pri  (3'd0),
        .o_pix_valid (pix_valid), .i_pix_ready(1'b1),     .o_pix_rgb (pix_rgb), .o_pix_last(pix_last));

    sprite_engine_find
    #(  .MAX_SPRITES (MAX_SPRITES), .LINE_SPRITES (LINE_SPRITES))
    u_second
    (   .i_clk       (clk),                 .i_rst_n    (rst_n),
        .i_tab_wr    (u_dut.w_tab_wr),      .i_tab_adr  (u_dut.w_tab_adr),
        .i_tab_dat   (u_dut.w_tab_dat),     .i_count    (u_dut.w_count),
        .i_frame_go  (frame_go),            .i_go       (u_dut.w_find_go),
        .i_line      (u_dut.w_find_line),   .i_width    (u_dut.w_width),
        .o_done      (rd_said[0]),          .o_kept     (rd_said_kept),
        .o_over      (rd_said[1]),          .o_late     (rd_said[2]),
        .i_rd_odd    (rd_odd),              .i_rd_place (rd_place),     .i_rd_beat (rd_beat),
        .o_rd_kept   (rd_kept),             .o_rd_dat   (rd_dat));

endmodule : sprite_engine_tb
`default_nettype wire
