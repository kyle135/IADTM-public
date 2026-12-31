//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_scene_tb.sv
//  Module:      sprite_engine_scene_tb
//  Description:
//      One frame of a scene file, drawn by the RTL as on a board: 640 x 480 at 60 Hz with a
//      100 MHz core clock, so 3,200 clocks a line and a dot taken every fourth clock. The
//      reference model (over DPI) gets the same scene, and every dot has to be the same. No
//      line may be late, and what the busiest one took is printed.
//
//      Some scenes have sprites that are there only when two groups have met, or unless they have.
//      Those take two frames: after the first the bench does what software would, reads COLLISION
//      from the RTL and changes the list for it. The second is the picture.
//
//      With BG_IN a scene can have a background that comes in from outside. A source of its own gives
//      its dots with their priorities, at times a few clocks late.
//
//        +SCENE=<file>      the scene, SCENE without it
//        +DELAY=<clocks>    from a read's address to its first beat, 30 without it
//        +PICTURE=<file>    writes the RTL's dots, not the model's, as a BMP file
//        +OFF               with the engine switched off, so that only what is behind the sprites is seen
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_scene_tb
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter bit          BG_IN = 1'b0,        // As in the RTL: the scene has a background
    parameter string       SCENE = "hvl/scenes/15_treasure.txt"
);
    import sprite_engine_model_pkg::*;

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int LINE_CLOCKS = 3200;          // A line of 800 pixel clocks at 25 MHz
    localparam int BLANK_LINES = 45;            // Vertical blank

    localparam int unsigned IRQ_STATUS = 'h08;
    localparam int unsigned CTRL       = 'h20;
    localparam int unsigned SCREEN     = 'h28;
    localparam int unsigned COLLISION  = 'h34;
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
    chandle             model;
    // verilator tracing_on
    int                 checks;
    int                 failed;
    int                 width;
    int                 height;
    int                 line;                   // The line being shown
    int                 taken;                  // Dots of it taken
    int                 dots;                   // Dots of the frame

    bit                 clk;
    logic               rst_n;
    logic               psel;
    logic               penable;
    logic               pwrite;
    logic [11:0]        paddr;
    logic [31:0]        pwdata;
    wire                pready;
    wire  [31:0]        prdata;
    wire                pslverr;
    wire                irq;
    wire  [31:0]        araddr;
    wire  [3:0]         arlen;
    wire  [2:0]         arsize;
    wire  [1:0]         arburst;
    wire                arvalid;
    logic [63:0]        rdata;
    logic               rlast;
    logic               rvalid;
    wire                rready;
    logic               frame_go;
    logic               line_go;
    logic signed [10:0] line_no;
    logic               bg_valid;
    wire                bg_ready;
    logic [23:0]        bg_rgb;
    logic [2:0]         bg_pri;
    wire                pix_valid;
    logic               pix_ready;
    wire  [23:0]        pix_rgb;
    wire                pix_last;

    //-----------------------------------------------------------------------------------
    // Checks, clock, memory and display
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

    // Reads are answered in order, each `delay` clocks after its own address
    typedef struct {
        int unsigned adr;
        int          beats;
        int unsigned due;                       // Clock of its first beat at the earliest
    } burst_t;
    burst_t      bursts [$];
    int          beat;
    int unsigned clocks;
    int          delay = 30;                    // Clocks from an address to the first beat
    int          reads;                         // Of textures
    always @(posedge clk) begin : MEMORY
        clocks <= clocks + 1;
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
                if (arlen == 4'd3) reads++;
            end
            if (bursts.size() > 0 && (!rvalid || rready) && beat < bursts[0].beats && clocks >= bursts[0].due) begin
                rvalid <= 1'b1;
                rlast  <= (beat == bursts[0].beats - 1);
                rdata  <= {sprite_engine_peek(model, bursts[0].adr + 32'(8 * beat + 4)),
                           sprite_engine_peek(model, bursts[0].adr + 32'(8 * beat))};
                beat++;
            end
        end
    end : MEMORY

    // A line's background from its first dot on, when the line begins; one time in eight it is late
    int          given;
    int unsigned late = 1;
    always @(posedge clk) begin : BACKGROUND
        automatic bit stands = bg_valid && !bg_ready && !line_go && !frame_go;
        late ^= late << 13;
        late ^= late >> 17;
        late ^= late << 5;
        if (bg_valid && bg_ready) given++;
        if (!rst_n || line_go || frame_go) given = 0;
        if (!rst_n) bg_valid <= 1'b0;
        else if (!stands) begin
            bg_valid         <= BG_IN && late[10:8] != 0;
            {bg_pri, bg_rgb} <= 27'(sprite_engine_back(model, given % width, line));
        end
        if (!BG_IN && bg_ready) check(1, 0, "a background is taken without BG_IN");
    end : BACKGROUND

    int pixel_clock;
    always @(posedge clk) begin : DISPLAY
        pixel_clock <= (pixel_clock + 1) % 4;
        pix_ready   <= rst_n && (pixel_clock == 0);
        if (rst_n && pix_valid && pix_ready) begin
            check(32'(pix_rgb), sprite_engine_shown(model, taken % width), $sformatf("dot %0d", taken));
            check(32'(pix_last), 32'(taken % width == width - 1), "the last dot");
            if (line >= 0) sprite_engine_canvas_dot(line * width + taken % width, 32'(pix_rgb));
            taken++;
            dots++;
        end
    end : DISPLAY

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    task automatic apb(input bit wr, input int unsigned adr, input int unsigned data, output int unsigned got);
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = wr;
        paddr   = 12'(adr);
        pwdata  = data;
        tick();
        penable = 1'b1;
        @(negedge clk);
        got     = prdata;
        tick();
        psel    = 1'b0;
        penable = 1'b0;
    endtask

    task automatic write(input int unsigned adr, input int unsigned data);
        int unsigned got;
        apb(1'b1, adr, data, got);
    endtask

    function automatic int unsigned model_reg(input int unsigned adr);
        int unsigned data;
        void'(sprite_engine_read(model, adr, data));
        return data;
    endfunction

    //-----------------------------------------------------------------------------------
    // The test
    //-----------------------------------------------------------------------------------
    initial begin : TEST
        automatic string path = SCENE;
        string           bmp;
        int unsigned     list, busy_line, lost, status, met;
        int              times, frames;
        void'($value$plusargs("SCENE=%s", path));
        void'($value$plusargs("DELAY=%d", delay));
        {rst_n, psel, penable, pwrite, paddr, pwdata, frame_go, line_go, line_no} = '0;
        line  = -3;
        width = 640;
        model = sprite_engine_new(256, 128, 640, 16, int'(BG_IN));
        check(sprite_engine_scene_behind(path), 32'(BG_IN), "BG_IN is 1 when the scene has a background");
        check(sprite_engine_scene(model, path), 1, "the scene can be read");
        repeat (4) tick();
        rst_n = 1'b1;
        tick();

        if ($test$plusargs("OFF")) void'(sprite_engine_write(model, CTRL, model_reg(CTRL) & ~32'd1, 15));
        // What the scene file left in the model's registers, and the palette
        for (int unsigned a = CTRL; a < STAT_LIST; a += 4) write(a, model_reg(a));
        write(PAL_ADR, 0);
        for (int i = 0; i < 1024; i++) write(PAL_DAT, sprite_engine_palette(model, i));

        frames = sprite_engine_frames(model);
        for (int frame = 0; frame < frames; frame++) begin
            if (frame > 0) sprite_engine_react(model, met);     // What the RTL found, not the model
            frame_go = 1'b1;
            tick();
            frame_go = 1'b0;
            sprite_engine_frame_go(model, -1);
            width  = sprite_engine_width(model);
            height = sprite_engine_height(model);
            times  = (model_reg(CTRL) & 2) != 0 ? 2 : 1;
            sprite_engine_canvas(width * height);
            repeat ((BLANK_LINES - 2) * LINE_CLOCKS) tick();
            for (int n = -2; n < height; n++) begin
                sprite_engine_line_go(model, n);
                line    = n;
                taken   = 0;
                line_no = 11'(n);
                line_go = 1'b1;
                tick();
                line_go = 1'b0;
                repeat (times * LINE_CLOCKS - 1) tick();
                check(taken, n >= 0 ? width * times : 0, "dots taken");
            end

            apb(1'b0, STAT_LIST, 0, list);
            apb(1'b0, STAT_LINE, 0, busy_line);
            apb(1'b0, STAT_LOST, 0, lost);
            apb(1'b0, IRQ_STATUS, 0, status);
            check(list, model_reg(STAT_LIST), "STAT_LIST");
            check(lost, 0, "no line is late, and none has too many sprites");
            check(status, model_reg(IRQ_STATUS), "the interrupts");
            apb(1'b0, COLLISION, 0, met);
            check(met, model_reg(COLLISION), "COLLISION");
            if (frames > 1 || met != 0)
                $display("%s, frame %0d: COLLISION is %010b in the RTL", path, frame + 1, met[9:0]);
        end
        $display("%s: %0d sprites, at most %0d on a line; %0d dots, CRC %08x in the model", path,
                 list & 'hFFFF, list >> 16, dots, sprite_engine_crc(model));
        $display("the busiest line is %0d: %0d clocks of %0d; %0d KB of textures read, %0d clocks to a first beat",
                 busy_line >> 16, busy_line & 'hFFFF, times * LINE_CLOCKS, reads / 32, delay);
        if ($value$plusargs("PICTURE=%s", bmp)) begin
            check(sprite_engine_canvas_save(bmp, width, height), 1, "the picture can be written");
            $display("%s: what the RTL drew", bmp);
        end
        if (failed == 0) $display("PASS: %0d checks", checks);
        else             $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        sprite_engine_free(model);
        $finish;
    end : TEST

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    sprite_engine #(.BG_IN (BG_IN)) u_dut
    (   .i_clk       (clk),       .i_rst_n    (rst_n),
        .i_psel      (psel),      .i_penable  (penable),  .i_pwrite  (pwrite),  .i_paddr   (paddr),
        .i_pwdata    (pwdata),    .i_pstrb    ({4{pwrite}}), .o_pready (pready), .o_prdata (prdata),
        .o_pslverr   (pslverr),   .o_irq      (irq),
        .o_araddr    (araddr),    .o_arlen    (arlen),    .o_arsize  (arsize),  .o_arburst (arburst),
        .o_arvalid   (arvalid),   .i_arready  (1'b1),     .i_rdata   (rdata),   .i_rresp   (2'b00),
        .i_rlast     (rlast),     .i_rvalid   (rvalid),   .o_rready  (rready),
        .i_frame_go  (frame_go),  .i_line_go  (line_go),  .i_line    (line_no),
        .i_bg_on     (1'b1),
        .i_bg_valid  (bg_valid),  .o_bg_ready (bg_ready), .i_bg_rgb  (bg_rgb),  .i_bg_pri  (bg_pri),
        .o_pix_valid (pix_valid), .i_pix_ready(pix_ready), .o_pix_rgb (pix_rgb), .o_pix_last(pix_last));

endmodule : sprite_engine_scene_tb
`default_nettype wire
