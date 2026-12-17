// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// tg16_zedboard_top (behavioural clock) with an SD card (zedboard_sd_card_model):
//   +SD=<img> +ROM=<file>   the card, and the HuCard file it holds (tg16_rom.bin layout)
// Checks: the console is held in reset while the card is read and released after; every
// byte of the file goes once, in order, through the core's HuCard write port; LD5 (from the
// card) is on; VGA syncs toggle after the release. Without +SD: no card, the console starts
// on the built-in HuCard and nothing is written.
//---------------------------------------------------------------------------------------
module tg16_hucard_sd_tb;
    wire  [7:0]  led;
    wire  [3:0]  vr, vg, vb;
    wire         vhs, vvs, sd_cs, sd_sclk, sd_mosi, sd_miso;
    tri1         ac_scl, ac_sda;
    int          sd_reads, sd_bad;

    tg16_zedboard_top dut (
        .i_clk_100 ( 1'b0 ), .i_btn_c ( 1'b0 ), .i_btn ( 4'd0 ), .i_sw ( 8'd0 ), .o_led ( led ),
        .o_vga_r ( vr ), .o_vga_g ( vg ), .o_vga_b ( vb ), .o_vga_hs ( vhs ), .o_vga_vs ( vvs ),
        .o_ac_mclk ( ), .o_ac_bclk ( ), .o_ac_lrclk ( ), .o_ac_sdata ( ), .o_ac_adr0 ( ),
        .o_ac_adr1 ( ), .io_ac_scl ( ac_scl ), .io_ac_sda ( ac_sda ),
        .io_usb1_dp ( ), .io_usb1_dn ( ), .io_usb2_dp ( ), .io_usb2_dn ( ),
        .o_sd_cs ( sd_cs ), .o_sd_mosi ( sd_mosi ), .i_sd_miso ( sd_miso ), .o_sd_sclk ( sd_sclk ));

    zedboard_sd_card_model card (
        .i_cs ( sd_cs ), .i_sclk ( sd_sclk ), .i_mosi ( sd_mosi ), .o_miso ( sd_miso ),
        .o_reads ( sd_reads ), .o_bad_adr ( sd_bad ));

    logic [7:0] rom [0:393215];
    int         n_we = 0, n_bad = 0, next_adr = 0, rom_len = 0, hs_edges = 0;
    bit         use_sd;
    always @(posedge dut.w_clk) begin
        if (dut.u_tg16.i_cart_we) begin
            if (dut.u_tg16.i_rst_n) n_bad++;                   // Writes only in reset
            if (int'(dut.u_tg16.i_cart_wadr) != next_adr || dut.u_tg16.i_cart_wdat !== rom[next_adr]) n_bad++;
            next_adr++; n_we++;
        end
    end
    logic hs_q;
    always @(posedge dut.w_clk) begin hs_q <= vhs; if (dut.u_tg16.i_rst_n && hs_q != vhs) hs_edges++; end

    initial begin
        string rp; int fd; logic [7:0] b;
        use_sd = $test$plusargs("SD=");
        if (use_sd) begin
            if (!$value$plusargs("ROM=%s", rp)) $fatal(1, "+SD needs +ROM");
            fd = $fopen(rp, "rb");
            while ($fread(b, fd) == 1) begin rom[rom_len] = b; rom_len++; end
            $fclose(fd);
        end
        wait (dut.u_tg16.i_rst_n === 1'b1);
        $display("console released at %0t: %0d HuCard bytes written, %0d SD blocks read", $time, n_we, sd_reads);
        repeat (200000) @(posedge dut.w_clk);
        if (use_sd) begin
            if (n_we != rom_len || n_bad != 0) $fatal(1, "FAIL: %0d of %0d bytes written, %0d wrong", n_we, rom_len, n_bad);
            if (!led[5]) $fatal(1, "FAIL: LD5 off (LEDs %08b)", led);
        end
        else if (n_we != 0) $fatal(1, "FAIL: %0d bytes written without a card", n_we);
        if (hs_edges < 100) $fatal(1, "FAIL: no VGA after the release");
        $display("PASS (LEDs %08b)", led);
        $finish;
    end
endmodule
`default_nettype wire
