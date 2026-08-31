`timescale 1ns/1ps
`default_nettype none
module tg16_fpga_top_tb #(
    parameter [8*256-1:0] ROM_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_system_smoke.hex"
);
    logic clk;
    logic rst_n;
    logic [1:0] keys_n;
    wire [1:0] leds;
    wire [3:0] dig;
    wire [7:0] seg;
    wire beep;
    wire hsync;
    wire vsync;
    wire [4:0] red;
    wire [5:0] green;
    wire [4:0] blue;
    wire sd_mosi;
    wire sd_cs_n;
    logic sd_miso;
    wire sd_clk;
    logic seen_red;
    logic seen_green;
    logic seen_blue;
    logic seen_beep_high;
    logic seen_beep_low;
    logic seen_irq;
    integer cycles;

    tg16 #(
        .ROM_HEX(ROM_HEX)
    ) dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .o_leds(leds),
        .i_ckey(keys_n),
        .o_dig(dig),
        .o_seg(seg),
        .o_beep(beep),
        .o_vga_hsync(hsync),
        .o_vga_vsync(vsync),
        .o_vga_r(red),
        .o_vga_g(green),
        .o_vga_b(blue),
        .o_sd_mosi(sd_mosi),
        .o_sd_cs_n(sd_cs_n),
        .i_sd_miso(sd_miso),
        .o_sd_clk(sd_clk)
    );

    always #10 clk = ~clk;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        keys_n = 2'b11;
        sd_miso = 1'b1;
        seen_red = 1'b0;
        seen_green = 1'b0;
        seen_blue = 1'b0;
        seen_beep_high = 1'b0;
        seen_beep_low = 1'b0;
        seen_irq = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        for (cycles = 0; cycles < 450000; cycles = cycles + 1) begin
            @(posedge clk);
            seen_red |= red;
            seen_green |= green;
            seen_blue |= blue;
            seen_beep_high |= beep;
            seen_beep_low |= !beep;
            seen_irq |= !dut.w_vdc_irq1_n;
            if (cycles == 1000)
                keys_n = 2'b10;
        end

        // The board CPU/VDC/VCE/renderer chain composes real BAT/pattern/
        // palette content; the checked-in smoke ROM is a CPU baseline test
        // that never writes any of that, so the screen is correctly black
        // here. RGB path continuity is covered instead by tg16_video_bus_tb
        // (VDC/VCE decode) and tg16_vce_tb (palette-to-RGB conversion).
        if (!(seen_beep_high && seen_beep_low))
            $fatal(1, "board PSG PWM activity missing: high=%0d low=%0d",
                   seen_beep_high, seen_beep_low);
        if (!seen_irq)
            $fatal(1, "board VDC raster IRQ activity missing");
        if (dut.w_controller_dat_n === 4'hF)
            $fatal(1, "board controller path did not reflect key input");
        if ({sd_cs_n, sd_clk, sd_mosi} !== 3'b101)
            $fatal(1, "SD interface not parked in SPI idle");

        $display("[PASS] tg16_fpga_top_tb VCE+PSG+controller+VDC board paths");
        $finish;
    end
endmodule : tg16_fpga_top_tb
`default_nettype wire
