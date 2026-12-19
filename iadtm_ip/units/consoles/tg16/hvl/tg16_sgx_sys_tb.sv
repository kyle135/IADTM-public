// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// The SuperGrafx on the whole console (tg16 with SGX_ENA, FEAT-050): sw/tg16_sgx_test.hex
// runs on two consoles at once, one with the switch at SuperGrafx (i_sgx = 1) and one at
// PC Engine (i_sgx = 0). It tests the 32 KB of work RAM, both VDCs' VRAM, the HuC6202's
// registers, ST0/ST1/ST2 sent to VDC 2 and the video page's 32-byte repeat, and leaves
// each result in work RAM; they are compared with sw/tg16_sgx_test.exp and
// sw/tg16_sgx_test_pce.exp (both from sw/tg16_sgx_test.py; "100" is not compared).
module tg16_sgx_sys_tb;
    parameter CARTRIDGE_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/tg16_sgx_test.hex";
    parameter EXPECT_SGX    = "../../../../iadtm_ip/units/consoles/tg16/sw/tg16_sgx_test.exp";
    parameter EXPECT_PCE    = "../../../../iadtm_ip/units/consoles/tg16/sw/tg16_sgx_test_pce.exp";
    localparam int N = 18;

    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    logic [8:0] exp_sgx [0:N-1], exp_pce [0:N-1];  // 9'h100: not compared

    for (genvar m = 0; m < 2; m++) begin : CONSOLE
        tg16 #(.CARTRIDGE_ENA(1'b1), .CARTRIDGE_HEX(CARTRIDGE_HEX), .CART_BYTES(8192),
               .SGX_ENA(1'b1)) dut (
            .i_hucard(1'b0), .i_clk(clk), .i_rst_n(rst_n), .i_pad(8'h00), .i_pad6(4'h0), .i_pad6_ena(1'b0),
            .i_sgx(m == 0),
            .i_cd_img_present(1'b0), .o_cd_img_req(), .o_cd_img_hdr(), .o_cd_img_lba(),
            .i_cd_img_valid(1'b0), .i_cd_img_data(8'h00), .o_cd_play_state(), .o_cd_play_lba(), .o_cd_adpcm(), .o_cd_left(), .o_cd_right(),
            .i_cart_we(1'b0), .i_cart_wadr(13'd0), .i_cart_wdat(8'h00),
            .o_cart_cs(), .o_cart_wr(), .o_cart_adr(), .o_cart_wdat(), .i_cart_rdat(8'hFF),
            .i_cart_ready(1'b1), .o_cart_ena(), .o_cart_ac(),
            .o_vga_hsync(), .o_vga_vsync(), .o_vga_de(), .o_vga_r(), .o_vga_g(), .o_vga_b(),
            .o_audio(), .o_audio_left(), .o_audio_right(), .o_frame(), .o_gpio());
    end

    int pass_count = 0, fail_count = 0;

    // The picture (part 6 of the program): over one frame, the VCE indices of the display
    // area. SuperGrafx: VDC 1's palette 1 left of VDC 2's palette 2 on every line, both
    // seen. PC Engine: palette 2 alone.
    int  n11 [2], n21 [2], nother [2], bad_order [2];
    bit  sampling = 0;
    for (genvar m = 0; m < 2; m++) begin : PIC
        bit seen21 = 0;
        logic hs_q = 1;
        always @(posedge clk) begin
            logic [8:0] p;
            p = CONSOLE[m].dut.w_pixel;
            hs_q <= CONSOLE[m].dut.w_hsync;
            if (hs_q && !CONSOLE[m].dut.w_hsync) seen21 = 0;
            if (sampling && CONSOLE[m].dut.w_pixel_active) begin
                if (p == 9'h011) begin n11[m]++; if (seen21) bad_order[m]++; end
                else if (p == 9'h021) begin n21[m]++; seen21 = 1; end
                else if (p != 9'h100 && p != 9'h000) nother[m]++;
            end
        end
    end

    task automatic compare(input int m, input string mode);
        for (int i = 0; i < N; i++) begin
            logic [7:0] got;
            logic [8:0] e;
            got = (m == 0) ? CONSOLE[0].dut.u_system.u_work_ram.mem[i]
                           : CONSOLE[1].dut.u_system.u_work_ram.mem[i];
            e = (m == 0) ? exp_sgx[i] : exp_pce[i];
            if (e[8]) continue;
            if (got === e[7:0]) pass_count++;
            else begin
                fail_count++;
                $display("FAIL: %s result %0d: %02h, expected %02h (see the .exp file)", mode, i, got, e);
            end
        end
    endtask

    initial begin
        int cycles;
        for (int i = 0; i < N; i++) begin exp_sgx[i] = 9'h100; exp_pce[i] = 9'h100; end
        $readmemh(EXPECT_SGX, exp_sgx);
        $readmemh(EXPECT_PCE, exp_pce);
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        for (cycles = 0; cycles < 300000 &&
             (CONSOLE[0].dut.u_system.u_work_ram.mem[16'h100] !== 8'hA5 ||
              CONSOLE[1].dut.u_system.u_work_ram.mem[16'h100] !== 8'hA5); cycles++)
            @(posedge clk);
        if (cycles == 300000) begin
            fail_count++; $display("FAIL: the program did not finish");
        end
        compare(0, "SuperGrafx");
        compare(1, "PC Engine");
        // Two frames to settle, then one sampled
        for (int m = 0; m < 2; m++) begin n11[m] = 0; n21[m] = 0; nother[m] = 0; bad_order[m] = 0; end
        repeat (2) @(CONSOLE[0].dut.o_frame);
        sampling = 1;
        @(CONSOLE[0].dut.o_frame);
        sampling = 0;
        $display("picture: SuperGrafx %0d of palette 1, %0d of palette 2, %0d other, %0d out of order; PC Engine %0d, %0d, %0d",
                 n11[0], n21[0], nother[0], bad_order[0], n11[1], n21[1], nother[1]);
        if (n11[0] > 10000 && n21[0] > 10000 && nother[0] == 0 && bad_order[0] == 0) pass_count++;
        else begin fail_count++; $display("FAIL: SuperGrafx picture"); end
        if (n11[1] == 0 && n21[1] > 50000 && nother[1] == 0) pass_count++;
        else begin fail_count++; $display("FAIL: PC Engine picture"); end
        $display("tg16_sgx_sys_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_sgx_sys_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
