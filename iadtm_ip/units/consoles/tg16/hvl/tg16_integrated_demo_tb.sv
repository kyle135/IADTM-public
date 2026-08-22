`timescale 1ns/1ps
`default_nettype none
module tg16_integrated_demo_tb;
    logic clk;
    logic rst_n;

    logic bg_cfg_we;
    logic [1:0] bg_cfg_type;
    logic [15:0] bg_cfg_addr;
    logic [15:0] bg_cfg_wdata;
    wire [3:0] bg_palette;
    wire [3:0] bg_pixel;
    wire bg_opaque;

    logic sprite_cfg_we;
    logic [1:0] sprite_cfg_type;
    logic [15:0] sprite_cfg_addr;
    logic [15:0] sprite_cfg_wdata;
    wire [3:0] sprite_palette;
    wire [3:0] sprite_pixel;
    wire sprite_opaque;

    logic [9:0] x;
    logic [9:0] y;
    logic [9:0] scroll_x;
    logic [8:0] composed_pixel;
    logic active_video;
    logic vce_access;
    logic vce_write;
    logic [2:0] vce_addr;
    logic [7:0] vce_wdata;
    wire [7:0] red;
    wire [7:0] green;
    wire [7:0] blue;

    logic vdc_cs;
    logic vdc_write;
    logic vdc_addr;
    logic [7:0] vdc_wdata;
    logic hsync_stb;
    wire [7:0] vdc_rdata;
    wire vdc_irq1_n;

    logic controller_sel;
    logic controller_clr;
    wire [3:0] controller_data_n;

    logic psg_cs;
    logic psg_write;
    logic [3:0] psg_addr;
    logic [7:0] psg_wdata;
    wire signed [15:0] audio_left;
    wire signed [15:0] audio_right;

    tg16_bg_renderer u_bg (
        .i_clk(clk), .i_rst_n(rst_n), .i_enable(1'b1),
        .i_x(x), .i_y(y), .i_scroll_x(scroll_x), .i_scroll_y(10'd0),
        .i_bat_size(2'd0), .i_cfg_we(bg_cfg_we), .i_cfg_type(bg_cfg_type),
        .i_cfg_addr(bg_cfg_addr), .i_cfg_wdata(bg_cfg_wdata),
        .o_palette(bg_palette), .o_pixel(bg_pixel), .o_opaque(bg_opaque)
    );

    tg16_sprite_renderer u_sprite (
        .i_clk(clk), .i_rst_n(rst_n), .i_enable(1'b1),
        .i_x(x), .i_y(y), .i_eval_line(y),
        .i_cfg_we(sprite_cfg_we), .i_cfg_type(sprite_cfg_type),
        .i_cfg_adr(sprite_cfg_addr), .i_cfg_wdat(sprite_cfg_wdata),
        .o_palette(sprite_palette), .o_pixel(sprite_pixel),
        .o_opaque(sprite_opaque), .o_priority(), .o_collision(), .o_overflow()
    );

    always_comb begin
        if (sprite_opaque)
            composed_pixel = {1'b1, sprite_palette, sprite_pixel};
        else if (bg_opaque)
            composed_pixel = {1'b0, bg_palette, bg_pixel};
        else
            composed_pixel = 9'h000;
    end

    tg16_vce u_vce (
        .i_clk(clk), .i_pixel_clk(clk), .i_rst_n(rst_n), .i_cpu_acc(vce_access),
        .i_cpu_wr(vce_write), .i_cpu_adr(vce_addr),
        .i_cpu_wdat(vce_wdata), .o_cpu_rdat(),
        .i_pixel(composed_pixel), .i_active(active_video), .o_pixel_ce(),
        .o_red(red), .o_green(green), .o_blue(blue)
    );

    tg16_vdc u_vdc (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(vdc_cs), .i_write(vdc_write),
        .i_adr(vdc_addr), .i_wdata(vdc_wdata),
        .i_hsync_stb(hsync_stb), .i_vblank_stb(1'b0),
        .o_rdat(vdc_rdata), .o_irq1_n(vdc_irq1_n)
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

    always #5 clk = ~clk;

    task automatic bg_write(input logic [1:0] kind,
                            input logic [15:0] address,
                            input logic [15:0] data);
        begin
            bg_cfg_type = kind;
            bg_cfg_addr = address;
            bg_cfg_wdata = data;
            bg_cfg_we = 1'b1;
            @(posedge clk);
            bg_cfg_we = 1'b0;
            @(posedge clk);
        end
    endtask

    task automatic sprite_write(input logic [1:0] kind,
                                input logic [15:0] address,
                                input logic [15:0] data);
        begin
            sprite_cfg_type = kind;
            sprite_cfg_addr = address;
            sprite_cfg_wdata = data;
            sprite_cfg_we = 1'b1;
            @(posedge clk);
            sprite_cfg_we = 1'b0;
            @(posedge clk);
        end
    endtask

    task automatic vce_reg_write(input logic [2:0] address,
                                 input logic [7:0] data);
        begin
            vce_access = 1'b1;
            vce_write = 1'b1;
            vce_addr = address;
            vce_wdata = data;
            @(posedge clk);
            vce_access = 1'b0;
        end
    endtask

    task automatic vce_color_write(input logic [8:0] palette_address,
                                   input logic [8:0] color);
        begin
            vce_reg_write(3'd2, palette_address[7:0]);
            vce_reg_write(3'd3, {7'd0, palette_address[8]});
            vce_reg_write(3'd4, color[7:0]);
            vce_reg_write(3'd5, {7'd0, color[8]});
        end
    endtask

    task automatic vdc_reg_write(input logic address,
                                 input logic [7:0] data);
        begin
            vdc_cs = 1'b1;
            vdc_write = 1'b1;
            vdc_addr = address;
            vdc_wdata = data;
            @(posedge clk);
            vdc_cs = 1'b0;
            vdc_write = 1'b0;
        end
    endtask

    task automatic psg_reg_write(input logic [3:0] address,
                                 input logic [7:0] data);
        begin
            psg_cs = 1'b1;
            psg_write = 1'b1;
            psg_addr = address;
            psg_wdata = data;
            @(posedge clk);
            psg_cs = 1'b0;
            psg_write = 1'b0;
        end
    endtask

    task automatic pulse_controller;
        begin
            controller_sel = 1'b1;
            @(posedge clk);
            controller_sel = 1'b0;
            @(posedge clk);
        end
    endtask

    task automatic pulse_hsync;
        begin
            hsync_stb = 1'b1;
            @(posedge clk);
            hsync_stb = 1'b0;
            @(posedge clk);
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        bg_cfg_we = 1'b0;
        bg_cfg_type = 2'd0;
        bg_cfg_addr = 16'd0;
        bg_cfg_wdata = 16'd0;
        sprite_cfg_we = 1'b0;
        sprite_cfg_type = 2'd0;
        sprite_cfg_addr = 16'd0;
        sprite_cfg_wdata = 16'd0;
        x = 10'd0;
        y = 10'd0;
        scroll_x = 10'd0;
        active_video = 1'b1;
        vce_access = 1'b0;
        vce_write = 1'b0;
        vce_addr = 3'd0;
        vce_wdata = 8'd0;
        vdc_cs = 1'b0;
        vdc_write = 1'b0;
        vdc_addr = 1'b0;
        vdc_wdata = 8'd0;
        hsync_stb = 1'b0;
        controller_sel = 1'b1;
        controller_clr = 1'b1;
        psg_cs = 1'b0;
        psg_write = 1'b0;
        psg_addr = 4'd0;
        psg_wdata = 8'd0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        bg_write(2'd0, 16'h0000, 16'hA001);
        bg_write(2'd0, 16'h0001, 16'h3002);
        bg_write(2'd1, 16'h0010, 16'h0200);
        bg_write(2'd1, 16'h0011, 16'h0007);
        bg_write(2'd1, 16'h0020, 16'h0000);
        bg_write(2'd1, 16'h0021, 16'h0005);

        sprite_write(2'd1, 16'h0010, 16'h0300);
        sprite_write(2'd1, 16'h0011, 16'h0004);
        sprite_write(2'd0, 16'h0000, 16'd0);
        sprite_write(2'd0, 16'h0001, 16'd16);
        sprite_write(2'd0, 16'h0002, 16'd1);
        sprite_write(2'd0, 16'h0003, 16'h0B00);

        vce_color_write(9'h0A2, 9'b111_000_000);
        vce_color_write(9'h035, 9'b000_111_000);
        vce_color_write(9'h1B3, 9'b000_000_111);

        x = 10'd16;
        y = 10'd0;
        @(posedge clk);
        #1;
        if (composed_pixel !== 9'h1B3 ||
            {red, green, blue} !== 24'h0000FF)
            $fatal(1, "sprite composition failed: idx=%03h rgb=%02h%02h%02h",
                   composed_pixel, red, green, blue);

        x = 10'd20;
        #1;
        if (composed_pixel !== 9'h1B4)
            $fatal(1, "sprite right-half composition failed: %03h", composed_pixel);

        x = 10'd8;
        scroll_x = 10'd0;
        #1;
        if (composed_pixel !== 9'h000)
            $fatal(1, "transparent background did not resolve to backdrop");
        x = 10'd4;
        scroll_x = 10'd8;
        @(posedge clk);
        #1;
        if (composed_pixel !== 9'h035 ||
            {red, green, blue} !== 24'hFF0000)
            $fatal(1, "scrolled background failed: idx=%03h rgb=%02h%02h%02h",
                   composed_pixel, red, green, blue);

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

        vdc_reg_write(1'b0, 8'h05);
        vdc_reg_write(1'b1, 8'h03);
        vdc_reg_write(1'b0, 8'h06);
        vdc_reg_write(1'b1, 8'h02);
        vdc_reg_write(1'b1, 8'h00);
        pulse_hsync();
        pulse_hsync();
        pulse_hsync();
        if (vdc_irq1_n !== 1'b0)
            $fatal(1, "integrated raster IRQ failed");
        vdc_cs = 1'b1;
        vdc_write = 1'b0;
        vdc_addr = 1'b0;
        @(posedge clk);
        #1;
        if (vdc_rdata[0] !== 1'b1)
            $fatal(1, "VDC status read failed");
        vdc_cs = 1'b0;
        @(posedge clk);
        if (vdc_irq1_n !== 1'b1)
            $fatal(1, "raster IRQ clear failed");

        psg_reg_write(4'h1, 8'hFF);
        psg_reg_write(4'h0, 8'h00);
        psg_reg_write(4'h5, 8'hFF);
        psg_reg_write(4'h4, 8'hDF);
        psg_reg_write(4'h6, 8'h1F);
        #1;
        if ((audio_left <= 0) || (audio_right <= 0))
            $fatal(1, "integrated PSG audio failed: l=%0d r=%0d",
                   audio_left, audio_right);

        $display("[PASS] tg16_integrated_demo_tb sprite+scroll+VCE+controller+raster+audio");
        $finish;
    end
endmodule : tg16_integrated_demo_tb
`default_nettype wire
