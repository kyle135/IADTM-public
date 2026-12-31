//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_two_tb.sv
//  Module:      sprite_engine_two_tb
//  Description:
//      Two sprite engines, one behind the other: the picture of the first is the background of the
//      second, wired port to port, with priority 0. They share the raster, and each has its own
//      registers, list and memory, as on a board: 640 x 480 with 3,200 clocks a line. Each has a
//      reference model of its own, the second with what the first model shows as its background.
//      Compared are the dots between the two engines and those that come out.
//
//      The display takes a dot every fourth clock. On one line in eight it takes one in any clock,
//      and in the upper part of the picture on one in eight it stops part of the way, so that both
//      engines have to drop the rest of that line and be together again on the next.
//
//        +BEHIND=<file>     the first engine's scene, hvl/scenes/10_reef.txt without it
//        +FRONT=<file>      the second one's, hvl/scenes/2_turned.txt without it
//        +DELAY=<clocks>    from a read's address to its first beat, 30 without it
//        +PICTURE=<file>    writes the dots that came out of the RTL as a BMP file
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_two_tb;
    import sprite_engine_model_pkg::*;

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int LINE_CLOCKS = 3200;          // A line of 800 pixel clocks at 25 MHz
    localparam int BLANK_LINES = 20;            // Enough for both lists
    localparam int BEHIND      = 0;             // The engines
    localparam int FRONT       = 1;

    localparam int unsigned IRQ_STATUS = 'h08;
    localparam int unsigned CTRL       = 'h20;
    localparam int unsigned STAT_LIST  = 'h60;
    localparam int unsigned STAT_LINE  = 'h64;
    localparam int unsigned STAT_LOST  = 'h68;
    localparam int unsigned PAL_ADR    = 'h6C;
    localparam int unsigned PAL_DAT    = 'h70;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // verilator tracing_off
    // (Verilator 5.020 writes C++ that does not compile for a traced chandle)
    chandle             model [0:1];
    // verilator tracing_on
    int                 checks;
    int                 failed;
    int                 width = 640;
    int                 height;
    int                 line;                   // The line being shown
    int                 taken;                  // Dots of it taken by the display
    int                 passed;                 // And from the first engine by the second
    int                 stop;                   // The display takes so many
    bit                 hurry;                  // It takes them in any clock
    int                 dots, between, lost;
    int                 delay = 30;
    int unsigned        clocks;
    int unsigned        luck = 1;               // Random bits

    bit                 clk;
    logic               rst_n;
    logic [1:0]         psel;
    logic               penable;
    logic               pwrite;
    logic [11:0]        paddr;
    logic [31:0]        pwdata;
    wire  [31:0]        prdata [0:1];
    logic               frame_go;
    logic               line_go;
    logic signed [10:0] line_no;
    logic               pix_ready;
    wire  [1:0]         w_valid;                // Out of each engine
    wire  [1:0]         w_ready;
    wire  [23:0]        w_rgb [0:1];
    wire  [1:0]         w_last;
    wire  [1:0]         w_bg_ready;             // Each engine takes a dot of its background

    //-----------------------------------------------------------------------------------
    // Checks, clock and display
    //-----------------------------------------------------------------------------------
    function automatic void check(input int unsigned got, input int unsigned want, input string what);
        checks++;
        if (got !== want) begin
            failed++;
            if (failed <= 20) $display("[FAIL] line %0d, %s: got %08x, want %08x", line, what, got, want);
        end
    endfunction

    initial forever #5ns clk = ~clk;

    task automatic tick();
        @(posedge clk);
        #1ns;
    endtask

    always @(posedge clk) begin : DISPLAY
        clocks <= clocks + 1;
        luck ^= luck << 13;
        luck ^= luck >> 17;
        luck ^= luck << 5;
        if (rst_n && w_valid[BEHIND] && w_ready[BEHIND]) begin
            check(32'(w_rgb[BEHIND]), sprite_engine_shown(model[BEHIND], passed), $sformatf("dot %0d between them", passed));
            passed++;
            between++;
        end
        if (rst_n && w_valid[FRONT] && w_ready[FRONT]) begin
            check(32'(w_rgb[FRONT]), sprite_engine_shown(model[FRONT], taken), $sformatf("dot %0d", taken));
            check(32'(w_last[FRONT]), 32'(taken == width - 1), "the last dot");
            if (line >= 0) sprite_engine_canvas_dot(line * width + taken, 32'(w_rgb[FRONT]));
            taken++;
            dots++;
        end
        if (rst_n && w_bg_ready[BEHIND]) check(1, 0, "the first engine takes a background");
        pix_ready <= rst_n && taken < stop && (hurry ? luck[8] : clocks[1:0] == 2'd0);
    end : DISPLAY

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    task automatic apb(input int engine, input bit wr, input int unsigned adr, input int unsigned data,
                       output int unsigned got);
        psel    = 2'(1 << engine);
        penable = 1'b0;
        pwrite  = wr;
        paddr   = 12'(adr);
        pwdata  = data;
        tick();
        penable = 1'b1;
        @(negedge clk);
        got     = prdata[engine];
        tick();
        psel    = 2'b00;
        penable = 1'b0;
    endtask

    function automatic int unsigned model_reg(input int engine, input int unsigned adr);
        int unsigned data;
        void'(sprite_engine_read(model[engine], adr, data));
        return data;
    endfunction

    //-----------------------------------------------------------------------------------
    // The test
    //-----------------------------------------------------------------------------------
    initial begin : TEST
        string           path [0:1];
        string           bmp;
        int unsigned     got;
        path[BEHIND] = "hvl/scenes/10_reef.txt";
        path[FRONT]  = "hvl/scenes/2_turned.txt";
        void'($value$plusargs("BEHIND=%s", path[BEHIND]));
        void'($value$plusargs("FRONT=%s", path[FRONT]));
        void'($value$plusargs("DELAY=%d", delay));
        {rst_n, psel, penable, pwrite, paddr, pwdata, frame_go, line_go, line_no} = '0;
        line = -3;
        stop = 1 << 30;
        for (int e = 0; e < 2; e++) begin
            model[e] = sprite_engine_new(256, 128, 640, 16, e);
            check(sprite_engine_scene_behind(path[e]), 0, "neither scene has a background of its own");
            check(sprite_engine_scene(model[e], path[e]), 1, "the scene can be read");
        end
        repeat (4) tick();
        rst_n = 1'b1;
        tick();
        for (int e = 0; e < 2; e++) begin
            for (int unsigned a = CTRL; a < STAT_LIST; a += 4) apb(e, 1'b1, a, model_reg(e, a), got);
            apb(e, 1'b1, PAL_ADR, 0, got);
            for (int i = 0; i < 1024; i++) apb(e, 1'b1, PAL_DAT, sprite_engine_palette(model[e], i), got);
        end

        frame_go = 1'b1;
        tick();
        frame_go = 1'b0;
        for (int e = 0; e < 2; e++) sprite_engine_frame_go(model[e], -1);
        width  = sprite_engine_width(model[FRONT]);
        height = sprite_engine_height(model[FRONT]);
        check(sprite_engine_width(model[BEHIND]), width, "both have one width");
        check(sprite_engine_height(model[BEHIND]), height, "and one height");
        sprite_engine_canvas(width * height);
        repeat ((BLANK_LINES - 2) * LINE_CLOCKS) tick();
        for (int n = -2; n < height; n++) begin
            sprite_engine_line_go(model[BEHIND], n);
            if (n >= 0)
                for (int x = 0; x < width; x++)
                    sprite_engine_background(model[FRONT], x, n, sprite_engine_shown(model[BEHIND], x), 0);
            sprite_engine_line_go(model[FRONT], n);
            line    = n;
            line_no = 11'(n);
            line_go = 1'b1;
            tick();
            line_go = 1'b0;
            taken   = 0;
            passed  = 0;
            hurry   = luck[14:12] == 0;
            // What is left in a buffer is wiped before it is drawn into, a clock a dot. Only the scenes' upper
            // parts leave time for that
            stop    = (n < 200 && luck[18:16] == 0) ? int'(luck[31:20]) % width : width;
            if (n >= 0 && stop < width) lost++;
            repeat (LINE_CLOCKS - 1) tick();
            check(taken, n < 0 ? 0 : stop, "dots taken");
            if (stop == width) check(passed, taken, "dots between them");
        end
        for (int e = 0; e < 2; e++) begin
            apb(e, 1'b0, STAT_LIST, 0, got);
            check(got, model_reg(e, STAT_LIST), "STAT_LIST");
            apb(e, 1'b0, STAT_LOST, 0, got);
            check(got, 0, "no line is late, and none has too many sprites");
            apb(e, 1'b0, IRQ_STATUS, 0, got);
            check(got, model_reg(e, IRQ_STATUS), "the interrupts");
            apb(e, 1'b0, STAT_LINE, 0, got);
            $display("%s, %s: %0d sprites; the busiest line is %0d with %0d clocks of %0d", e == 0 ? "behind" : "in front",
                     path[e], model_reg(e, STAT_LIST) & 'hFFFF, got >> 16, got & 'hFFFF, LINE_CLOCKS);
        end
        $display("%0d dots between the engines and %0d out of the second; the display stopped on %0d lines", between, dots, lost);
        check(32'(lost > 0), 1, "some lines were lost");
        if ($value$plusargs("PICTURE=%s", bmp))
            check(sprite_engine_canvas_save(bmp, width, height), 1, "the picture can be written");
        if (failed == 0) $display("PASS: %0d checks", checks);
        else             $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        for (int e = 0; e < 2; e++) sprite_engine_free(model[e]);
        $finish;
    end : TEST

    //-----------------------------------------------------------------------------------
    // The engines, each with its memory
    //-----------------------------------------------------------------------------------
    assign w_ready[FRONT]  = pix_ready;
    assign w_ready[BEHIND] = w_bg_ready[FRONT];

    typedef struct {
        int unsigned adr;
        int          beats;
        int unsigned due;                       // Clock of its first beat at the earliest
    } burst_t;

    genvar g;
    generate
        for (g = 0; g < 2; g = g + 1) begin : gen_engine
            burst_t             bursts [$];
            int                 beat;
            wire  [31:0]        araddr;
            wire  [3:0]         arlen;
            wire                arvalid;
            logic [63:0]        rdata;
            logic               rlast;
            logic               rvalid;
            wire                rready;

            // Reads are answered in order, each `delay` clocks after its own address
            always @(posedge clk) begin : MEMORY
                if (!rst_n) begin
                    rvalid <= 1'b0;
                    rlast  <= 1'b0;
                    rdata  <= '0;
                    beat   = 0;
                end
                else begin
                    if (rvalid && rready) begin
                        rvalid <= 1'b0;
                        if (rlast) begin
                            void'(bursts.pop_front());
                            beat = 0;
                        end
                    end
                    if (arvalid) begin
                        automatic burst_t b;
                        b.adr   = araddr;
                        b.beats = int'(arlen) + 1;
                        b.due   = clocks + delay;
                        bursts.push_back(b);
                    end
                    if (bursts.size() > 0 && (!rvalid || rready) && beat < bursts[0].beats && clocks >= bursts[0].due) begin
                        rvalid <= 1'b1;
                        rlast  <= (beat == bursts[0].beats - 1);
                        rdata  <= {sprite_engine_peek(model[g], bursts[0].adr + 32'(8 * beat + 4)),
                                   sprite_engine_peek(model[g], bursts[0].adr + 32'(8 * beat))};
                        beat++;
                    end
                end
            end : MEMORY

            sprite_engine #(.BG_IN (g == FRONT)) u_engine
            (   .i_clk       (clk),       .i_rst_n    (rst_n),
                .i_psel      (psel[g]),   .i_penable  (penable),  .i_pwrite  (pwrite),  .i_paddr   (paddr),
                .i_pwdata    (pwdata),    .i_pstrb    ({4{pwrite}}), .o_pready (),      .o_prdata  (prdata[g]),
                .o_pslverr   (),          .o_irq      (),
                .o_araddr    (araddr),    .o_arlen    (arlen),    .o_arsize  (),        .o_arburst (),
                .o_arvalid   (arvalid),   .i_arready  (1'b1),     .i_rdata   (rdata),   .i_rresp   (2'b00),
                .i_rlast     (rlast),     .i_rvalid   (rvalid),   .o_rready  (rready),
                .i_frame_go  (frame_go),  .i_line_go  (line_go),  .i_line    (line_no),
                .i_bg_on     (1'b1),
                .i_bg_valid  (w_valid[BEHIND]),       .o_bg_ready  (w_bg_ready[g]),
                .i_bg_rgb    (w_rgb[BEHIND]),         .i_bg_pri    (3'd0),
                .o_pix_valid (w_valid[g]),            .i_pix_ready (w_ready[g]),
                .o_pix_rgb   (w_rgb[g]),              .o_pix_last  (w_last[g]));
        end : gen_engine
    endgenerate

endmodule : sprite_engine_two_tb
`default_nettype wire
