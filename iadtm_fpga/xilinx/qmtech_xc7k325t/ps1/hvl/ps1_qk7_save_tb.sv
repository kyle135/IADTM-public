//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_qk7_save_tb.sv
//  Module:      ps1_qk7_save_tb
//  Description:
//      The whole image keeping a memory card on the SD card (make save_sim): ps1_qk7_top with
//      the timed DDR3 model and a modelled SD card that can be written (+SD=<image>).
//      sw/ps1_card_test.S, loaded from the card as the BIOS, counts its starts in a sector.
//      Three starts: SW2 once the first count is on the SD card, SW2 at once after the second
//      is written, and the third. Each must find the count of the one before, so the saves and
//      the loads both work. At the end the SD card must differ from the image in that sector
//      alone, and one block must have been written for each start.
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_qk7_save_tb;
    localparam int RESULT = 32'h6000 >> 3, SECTOR = 32'h3F5;
    logic clk_50 = 1'b0, sw2 = 1'b0;
    always #10 clk_50 = !clk_50;
    wire  cs, sclk, mosi, miso;
    int   reads, bad_adr, writes;

    ps1_qk7_top #(.CODEC_WAIT(1000), .SD_HALF_FAST(2), .SAVE_QUIET(20)) u_top (
        .i_clk_50 ( clk_50 ), .i_sw2_n ( !sw2 ), .i_sw3_n ( 1'b1 ),
        .o_led_d2_n ( ), .o_led_d3_n ( ), .o_led_d7_n ( ),
        .o_tmds_clk_p ( ), .o_tmds_clk_n ( ), .o_tmds_d_p ( ), .o_tmds_d_n ( ),
        .io_usb1_dp ( ), .io_usb1_dn ( ), .io_usb2_dp ( ), .io_usb2_dn ( ),
        .o_sd_cs ( cs ), .o_sd_mosi ( mosi ), .i_sd_miso ( miso ), .o_sd_sclk ( sclk ),
        .o_i2s_sck ( ), .o_i2s_bck ( ), .o_i2s_din ( ), .o_i2s_lck ( ),
        .ddr3_dq ( ), .ddr3_dqs_p ( ), .ddr3_dqs_n ( ), .ddr3_addr ( ), .ddr3_ba ( ), .ddr3_ras_n ( ),
        .ddr3_cas_n ( ), .ddr3_we_n ( ), .ddr3_reset_n ( ), .ddr3_ck_p ( ), .ddr3_ck_n ( ),
        .ddr3_cke ( ), .ddr3_dm ( ), .ddr3_odt ( ));
    zedboard_sd_card_model card (.i_cs(cs), .i_sclk(sclk), .i_mosi(mosi), .o_miso(miso),
        .o_reads(reads), .o_bad_adr(bad_adr), .o_writes(writes));
    initial begin                               // A pad beside the memory card
        force u_top.w_p1 = '0; force u_top.w_p2 = '0;
        force u_top.w_usb_present = 2'b01; force u_top.w_two = 1'b0;
    end

    wire clk = u_top.w_clk;
    int  cycles = 0, checks = 0, fails = 0;
    always @(posedge clk) begin
        cycles++;
        if (u_top.w_mem_bad || u_top.w_ld_err || u_top.w_sv_err) begin
            $display("FAIL: an error on the board at cycle %0d", cycles); $fatal(1);
        end
        if (cycles > 60_000_000) begin $display("FAIL: no end; the result is %h", result()); $fatal(1); end
    end
    task automatic check(input string what, input bit ok);
        checks++;
        if (!ok) begin fails++; $display("FAIL: %s at cycle %0d", what, cycles); end
    endtask
    function automatic logic [31:0] result(); return u_top.u_mem.u_mem.mem[RESULT][31:0]; endfunction

    task automatic start(input int n);          // Wait for start n's result
        while (result() != 32'h600D_0000 + 32'(n) && result()[31:16] != 16'hBAD0) @(posedge clk);
        $display("start %0d: result %h, flag byte %h, cycle %0d, %0d blocks written", n, result(),
                 u_top.u_mem.u_mem.mem[RESULT][39:32], cycles, writes);
        check($sformatf("start %0d", n), result() == 32'h600D_0000 + 32'(n)
              && u_top.u_mem.u_mem.mem[RESULT][39:32] == 8'h08);
    endtask
    task automatic press; sw2 = 1'b1; repeat (10) @(negedge clk); sw2 = 1'b0; endtask

    bit [7:0] orig [longint];
    initial begin
        automatic longint at = 0;
        automatic int bad = 0;
        #1;
        foreach (card.img[a]) orig[a] = card.img[a];
        for (int i = 0; i < int'(orig[16]); i++)
            if ({orig[35 + 16 * i], orig[34 + 16 * i], orig[33 + 16 * i], orig[32 + 16 * i]} == 32'h0200_0000)
                at = 512 * longint'({orig[43 + 16 * i], orig[42 + 16 * i], orig[41 + 16 * i], orig[40 + 16 * i]});
        check("the memory card's file", at != 0);
        start(1);
        while (u_top.w_sv_pend) @(posedge clk);
        check("one block", writes == 1);
        press();
        start(2);
        check("the save waits", u_top.w_sv_pend && writes == 1);
        press();
        start(3);
        while (u_top.w_sv_pend) @(posedge clk);
        check("three blocks", writes == 3 && bad_adr == 0);
        foreach (card.img[a])
            if (a >= at + 128 * SECTOR && a < at + 128 * SECTOR + 128) begin
                if (card.img[a] != 8'(7 * (a - at - 128 * SECTOR) + 3)) bad++;
            end else if (card.img[a] != orig[a]) bad++;
        check("the SD card's bytes", bad == 0);
        $display("%s: ps1_qk7_save_tb, %0d checks, %0d failed", fails ? "FAIL" : "PASS", checks, fails);
        if (fails) $fatal(1);
        $finish;
    end
endmodule
`default_nettype wire
