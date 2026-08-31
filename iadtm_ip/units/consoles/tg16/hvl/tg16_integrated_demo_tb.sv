`timescale 1ns/1ps
`default_nettype none
module tg16_integrated_demo_tb;
    localparam integer SAT_BASE = 28672;

    logic clk;
    logic rst_n;

    // VDC CPU-side register interface
    logic vdc_cs;
    logic vdc_write;
    logic vdc_addr;
    logic [7:0] vdc_wdata;
    wire [7:0] vdc_rdata;
    wire vdc_irq1_n;

    // VDC <-> raster engine shared VRAM port
    wire [14:0] raster_vram_adr;
    wire raster_vram_ena;
    wire [15:0] raster_vram_rdat;
    wire [9:0] scroll_x;
    wire [9:0] scroll_y;
    wire [1:0] bat_size;
    wire [15:0] sat_base;

    // VGA timing / raster engine / line buffer
    wire [10:0] h_count;
    wire [10:0] v_count;
    wire sprite_overflow;
    wire new_line;
    wire [8:0] col_adr;
    wire [8:0] col_pixel;
    wire col_we;
    wire [8:0] pixel_index;

    // VCE
    logic vce_access;
    logic vce_write;
    logic [2:0] vce_addr;
    logic [7:0] vce_wdata;
    wire [7:0] vce_rdata;
    wire [7:0] red, green, blue;

    // Controller / PSG (unrelated to video, kept from the original demo)
    logic controller_sel;
    logic controller_clr;
    wire [3:0] controller_data_n;
    logic psg_cs;
    logic psg_write;
    logic [3:0] psg_addr;
    logic [7:0] psg_wdata;
    wire signed [15:0] audio_left;
    wire signed [15:0] audio_right;

    vga_syn_counters u_timing (
        .i_clk(clk), .i_rst_n(rst_n),
        .o_h_count(h_count), .o_v_count(v_count),
        .o_h_sync(), .o_v_sync(), .o_h_blank(), .o_v_blank(), .o_active_video()
    );

    tg16_vdc u_vdc (
        .i_clk(clk), .i_rst_n(rst_n), .i_pixel_clk(clk), .i_pixel_rst_n(rst_n),
        .i_cs(vdc_cs), .i_write(vdc_write), .i_adr(vdc_addr), .i_wdata(vdc_wdata),
        .i_hsync_stb(1'b0), .i_vblank_stb(1'b0),
        .o_rdat(vdc_rdata), .o_irq1_n(vdc_irq1_n),
        .i_raster_adr(raster_vram_adr), .i_raster_ena(raster_vram_ena), .o_raster_rdat(raster_vram_rdat),
        .o_scroll_x(scroll_x), .o_scroll_y(scroll_y), .o_bat_size(bat_size), .o_sat_base(sat_base)
    );

    tg16_raster_engine u_raster (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_h_count(h_count), .i_v_count(v_count),
        .o_vram_adr(raster_vram_adr), .o_vram_ena(raster_vram_ena), .i_vram_rdat(raster_vram_rdat),
        .i_scroll_x(scroll_x), .i_scroll_y(scroll_y), .i_bat_size(bat_size), .i_sat_base(sat_base),
        .i_bg_enable(1'b1), .i_sprite_enable(1'b1), .o_sprite_overflow(sprite_overflow),
        .o_new_line(new_line), .o_col_adr(col_adr), .o_col_pixel(col_pixel), .o_col_we(col_we)
    );

    tg16_line_buffer u_line_buffer (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_new_line(new_line), .i_wadr(col_adr), .i_wdat(col_pixel), .i_we(col_we),
        .i_radr(h_count[9:1]), .o_rdat(pixel_index)
    );

    tg16_vce u_vce (
        .i_clk(clk), .i_pixel_clk(clk), .i_rst_n(rst_n),
        .i_cpu_acc(vce_access), .i_cpu_wr(vce_write), .i_cpu_adr(vce_addr), .i_cpu_wdat(vce_wdata),
        .o_cpu_rdat(vce_rdata), .i_pixel(pixel_index), .i_active(1'b1), .o_pixel_ce(),
        .o_red(red), .o_green(green), .o_blue(blue)
    );

    tg16_controller_port u_controller (
        .i_clk(clk), .i_rst_n(rst_n), .i_sel(controller_sel),
        .i_clr(controller_clr), .i_mode(2'd1),
        .i_pad1_buttons(8'hA5), .i_pad1_six_buttons(12'h5A5),
        .i_tap1_buttons(8'hFF), .i_tap2_buttons(8'hFF),
        .i_tap3_buttons(8'hFF), .i_tap4_buttons(8'hFF),
        .i_tap5_buttons(8'hFF), .o_data_n(controller_data_n)
    );

    huc_6280_psg u_psg (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(psg_cs), .i_write(psg_write),
        .i_addr(psg_addr), .i_wdata(psg_wdata), .o_rdata(), .o_audio(),
        .o_audio_left(audio_left), .o_audio_right(audio_right)
    );

    always #10 clk = ~clk;

    // -- VDC register-write helpers: this is how real CPU software drives
    // the VDC's MAWR/VWR path to populate VRAM, replacing the old direct
    // pokes into the renderers' (now-removed) private config ports. --
    task automatic vdc_select(input [4:0] reg_sel);
        begin
            vdc_cs = 1'b1; vdc_write = 1'b1; vdc_addr = 1'b0; vdc_wdata = {3'd0, reg_sel};
            @(posedge clk);
            vdc_cs = 1'b0; vdc_write = 1'b0;
        end
    endtask

    task automatic vdc_write16(input [4:0] reg_sel, input [15:0] value);
        begin
            vdc_select(reg_sel);
            vdc_cs = 1'b1; vdc_write = 1'b1; vdc_addr = 1'b1; vdc_wdata = value[7:0];
            @(posedge clk);
            vdc_wdata = value[15:8];
            @(posedge clk);
            vdc_cs = 1'b0; vdc_write = 1'b0;
        end
    endtask

    task automatic vram_write(input [14:0] addr, input [15:0] value);
        begin
            vdc_write16(5'd0, {1'b0, addr}); // MAWR
            vdc_write16(5'd2, value);        // VWR
        end
    endtask

    task automatic vce_color_write(input [8:0] palette_address, input [8:0] color);
        begin
            vce_access = 1'b1; vce_write = 1'b1;
            vce_addr = 3'd2; vce_wdata = palette_address[7:0]; @(posedge clk);
            vce_addr = 3'd3; vce_wdata = {7'd0, palette_address[8]}; @(posedge clk);
            vce_addr = 3'd4; vce_wdata = color[7:0]; @(posedge clk);
            vce_addr = 3'd5; vce_wdata = {7'd0, color[8]}; @(posedge clk);
            vce_access = 1'b0; vce_write = 1'b0;
        end
    endtask

    task automatic psg_reg_write(input [3:0] address, input [7:0] data);
        begin
            psg_cs = 1'b1; psg_write = 1'b1; psg_addr = address; psg_wdata = data;
            @(posedge clk);
            psg_cs = 1'b0; psg_write = 1'b0;
        end
    endtask

    task automatic pulse_controller;
        begin
            controller_sel = 1'b1; @(posedge clk);
            controller_sel = 1'b0; @(posedge clk);
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        vdc_cs = 1'b0; vdc_write = 1'b0; vdc_addr = 1'b0; vdc_wdata = 8'd0;
        vce_access = 1'b0; vce_write = 1'b0; vce_addr = 3'd0; vce_wdata = 8'd0;
        controller_sel = 1'b1; controller_clr = 1'b1;
        psg_cs = 1'b0; psg_write = 1'b0; psg_addr = 4'd0; psg_wdata = 8'd0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        // Point SAT away from BAT/pattern (both default to VRAM offset 0
        // onward) -- exactly what real software must do via DVSSR.
        vdc_write16(5'd7, SAT_BASE[15:0]);

        // Background: BAT[0] -> tile 1, palette 0xA. World line 5 is tile
        // row 0, sub_y=5, row groups {left=3,right=7}.
        vram_write(15'd0, 16'hA001);
        vram_write(4096 + (1 << 4) + (5 << 1) + 0, 16'h0300);
        vram_write(4096 + (1 << 4) + (5 << 1) + 1, 16'h0007);

        // Sprite: 8x8 at (x=20,y=0), palette 5, front priority, tile 2.
        vram_write(SAT_BASE + 0, 10'd0);    // Y
        vram_write(SAT_BASE + 1, 10'd20);   // X
        vram_write(SAT_BASE + 2, 11'd2);    // Tile
        vram_write(SAT_BASE + 3, 16'h0500); // Attr
        vram_write(4096 + (2 << 4) + (5 << 1) + 0, 16'h0600);
        vram_write(4096 + (2 << 4) + (5 << 1) + 1, 16'h0009);

        vce_color_write(9'h0A2, 9'b111_000_000);

        // Let world line 5 be composed and reach the line buffer's read
        // side (matches the timing tg16_raster_engine_tb established).
        repeat (20000) @(posedge clk);

        // Sample the line buffer's read output during an active-video line
        // whose world_y is 5 (v_count 10 or 11, since each world line spans
        // 2 VGA lines); i_radr = h_count[9:1], so column N is at h_count=2N.
        // Wait for v_count=11 (the *second* of the pair) rather than 10, so
        // a full extra VGA line (~800 cycles) separates this read from the
        // bank-swap edge at v_count=10.
        wait (v_count == 11'd11 && h_count == 11'd0);
        repeat (2) @(posedge clk); // radr=0 registered latency

        if (pixel_index !== {1'b0, 4'hA, 4'h3})
            $fatal(1, "bg tile pixel mismatch at col0: got=%03h", pixel_index);

        while (h_count != 11'd40)
            @(posedge clk);
        repeat (2) @(posedge clk);

        if (pixel_index !== {1'b1, 4'h5, 4'h6})
            $fatal(1, "sprite pixel mismatch at col20: got=%03h", pixel_index);

        // Controller protocol (unrelated to video, unchanged from before).
        controller_clr = 1'b0;
        @(posedge clk);
        controller_clr = 1'b1;
        @(posedge clk);
        if (controller_data_n !== 4'hA)
            $fatal(1, "controller face phase failed");
        pulse_controller();
        if (controller_data_n !== 4'h5)
            $fatal(1, "controller dpad phase failed");
        pulse_controller();
        if (controller_data_n !== 4'hA)
            $fatal(1, "controller extra phase failed");

        // PSG audio (unrelated to video, unchanged from before).
        psg_reg_write(4'h1, 8'hFF);
        psg_reg_write(4'h0, 8'h00);
        psg_reg_write(4'h5, 8'hFF);
        psg_reg_write(4'h4, 8'hDF);
        psg_reg_write(4'h6, 8'h1F);
        #1;
        if ((audio_left <= 0) || (audio_right <= 0))
            $fatal(1, "integrated PSG audio failed: l=%0d r=%0d", audio_left, audio_right);

        $display("[PASS] tg16_integrated_demo_tb CPU-driven VDC/VRAM/renderer/VCE/controller/PSG path");
        $finish;
    end
endmodule : tg16_integrated_demo_tb
`default_nettype wire
