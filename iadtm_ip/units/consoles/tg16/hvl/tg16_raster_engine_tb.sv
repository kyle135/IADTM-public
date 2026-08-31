`timescale 1ns/1ps
`default_nettype none
module tg16_raster_engine_tb;
    localparam integer VRAM_ADR_W = 15;
    localparam integer BAT_BASE = 0;
    localparam integer PATTERN_BASE = 4096;
    localparam integer SAT_BASE = 28672;

    logic clk;
    logic rst_n;

    wire [10:0] h_count;
    wire [10:0] v_count;

    wire [VRAM_ADR_W-1:0] vram_adr;
    wire vram_ena;
    wire [15:0] vram_rdat;

    wire new_line;
    wire [8:0] col_adr;
    wire [8:0] col_pixel;
    wire col_we;
    wire sprite_overflow;

    vga_syn_counters u_timing (
        .i_clk(clk), .i_rst_n(rst_n),
        .o_h_count(h_count), .o_v_count(v_count),
        .o_h_sync(), .o_v_sync(), .o_h_blank(), .o_v_blank(), .o_active_video()
    );

    // Stand-in for tg16_vdc's shared VRAM: same primitive, same registered
    // 1-cycle-latency contract on the raster-side port. Port A is unused at
    // runtime -- test content is poked directly into its backing array
    // before reset, exactly like tg16_vdc_timing_dma_tb.sv does for VDC's
    // own VRAM instance.
    true_dual_port_memory #(.D(16), .N(1 << VRAM_ADR_W), .A(VRAM_ADR_W), .REGISTERED(1'b1)) u_fake_vram (
        .i_aclk(clk), .i_arst_n(rst_n), .i_aadr('0), .i_aena(1'b0),
        .i_awena(1'b0), .i_awstrb(2'b00), .i_awdat(16'h0000), .o_ardat(),
        .i_bclk(clk), .i_brst_n(rst_n), .i_badr(vram_adr), .i_bena(1'b1),
        .i_bwena(1'b0), .i_bwstrb(2'b00), .i_bwdat(16'h0000), .o_brdat(vram_rdat)
    );
    assign vram_ena = 1'b1;

    tg16_raster_engine #(.VRAM_ADR_W(VRAM_ADR_W), .BAT_BASE(BAT_BASE), .PATTERN_BASE(PATTERN_BASE)) dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_h_count(h_count), .i_v_count(v_count),
        .o_vram_adr(vram_adr), .o_vram_ena(), .i_vram_rdat(vram_rdat),
        .i_scroll_x(10'd0), .i_scroll_y(10'd0), .i_bat_size(2'd0), .i_sat_base(SAT_BASE[15:0]),
        .i_bg_enable(1'b1), .i_sprite_enable(1'b1), .o_sprite_overflow(sprite_overflow),
        .o_new_line(new_line), .o_col_adr(col_adr), .o_col_pixel(col_pixel), .o_col_we(col_we)
    );

    always #10 clk = ~clk;

    // Capture every composed column written while target_y==5 into a small
    // shadow line, keyed by column address.
    logic [8:0] captured [0:319];
    logic captured_valid [0:319];
    integer ci;

    always @(posedge clk) begin
        if (col_we && (dut.r_target_y == 10'd5) && (col_adr < 9'd320)) begin
            captured[col_adr] <= col_pixel;
            captured_valid[col_adr] <= 1'b1;
        end
    end

    integer i;

    task automatic check(input [8:0] adr, input [8:0] exp, input string tag);
        begin
            if (!captured_valid[adr])
                $fatal(1, "%s: column %0d was never written", tag, adr);
            if (captured[adr] !== exp)
                $fatal(1, "%s: column %0d exp=%03h got=%03h", tag, adr, exp, captured[adr]);
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;

        for (i = 0; i < 320; i = i + 1) begin
            captured[i] = 9'h000;
            captured_valid[i] = 1'b0;
        end

        // Default every SAT entry's Y field out of range so only the two
        // sprites explicitly written below can hit line 5.
        for (i = 0; i < 64; i = i + 1)
            u_fake_vram.mem[SAT_BASE + i * 4 + 0] = 16'h03FF;

        // Background: BAT[0] -> tile 1, palette 0xA. World (0,5) is tile
        // (0,0), sub_y=5, row groups {left=3,right=7}.
        u_fake_vram.mem[BAT_BASE + 0] = 16'hA001;
        u_fake_vram.mem[PATTERN_BASE + (1 << 4) + (5 << 1) + 0] = 16'h0300;
        u_fake_vram.mem[PATTERN_BASE + (1 << 4) + (5 << 1) + 1] = 16'h0007;

        // Sprite 0: 8x8 at (x=20,y=0), palette 5, front priority, tile 2.
        // Row 5 groups {left=6,right=9}.
        u_fake_vram.mem[SAT_BASE + 0 * 4 + 0] = 10'd0;    // Y
        u_fake_vram.mem[SAT_BASE + 0 * 4 + 1] = 10'd20;   // X
        u_fake_vram.mem[SAT_BASE + 0 * 4 + 2] = 11'd2;    // Tile
        u_fake_vram.mem[SAT_BASE + 0 * 4 + 3] = 16'h0500; // Attr: palette=5, front, narrow
        u_fake_vram.mem[PATTERN_BASE + (2 << 4) + (5 << 1) + 0] = 16'h0600;
        u_fake_vram.mem[PATTERN_BASE + (2 << 4) + (5 << 1) + 1] = 16'h0009;

        // Sprite 1: 8x8 at (x=0,y=0), palette 0xB, BACK priority, tile 3.
        // Overlaps the opaque bg tile at x=0 -- bg must win.
        u_fake_vram.mem[SAT_BASE + 1 * 4 + 0] = 10'd0;
        u_fake_vram.mem[SAT_BASE + 1 * 4 + 1] = 10'd0;
        u_fake_vram.mem[SAT_BASE + 1 * 4 + 2] = 11'd3;
        u_fake_vram.mem[SAT_BASE + 1 * 4 + 3] = 16'h8B00; // Attr: palette=B, BACK priority
        u_fake_vram.mem[PATTERN_BASE + (3 << 4) + (5 << 1) + 0] = 16'h0400;
        u_fake_vram.mem[PATTERN_BASE + (3 << 4) + (5 << 1) + 1] = 16'h0000;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        // Target line 5 is composed shortly after v_count reaches 8 and is
        // fully written well before v_count reaches 10; run generously past
        // that.
        repeat (20000) @(posedge clk);

        check(9'd0, {1'b0, 4'hA, 4'h3}, "bg_left_beats_back_sprite");
        check(9'd4, {1'b0, 4'hA, 4'h7}, "bg_right_half");
        check(9'd20, {1'b1, 4'h5, 4'h6}, "front_sprite_group0");
        check(9'd24, {1'b1, 4'h5, 4'h9}, "front_sprite_group1");

        $display("[PASS] tg16_raster_engine_tb");
        $finish;
    end
endmodule : tg16_raster_engine_tb
`default_nettype wire
