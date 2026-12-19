// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// The Arcade Card on the whole console (tg16 with CD_ENA and AC_ENA, FEAT-050):
// sw/tg16_arcade_test.hex drives its registers and its banks $40-$43 from the CPU (ID,
// stepping ports, bank reads and writes, the 2 MB's top and wrap, base + offset, the add
// trigger, shift and rotate, the map around it) and leaves each result in work RAM; they
// are compared with sw/tg16_arcade_test.exp (both from sw/tg16_arcade_test.py).
module tg16_arcade_sys_tb;
    parameter CARTRIDGE_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/tg16_arcade_test.hex";
    parameter EXPECT_HEX    = "../../../../iadtm_ip/units/consoles/tg16/sw/tg16_arcade_test.exp";
    localparam int N = 22;

    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    wire        hs, vs, de, frame;
    wire  [7:0] r, g, b, gpio;
    wire  [9:0] audio;
    logic [7:0] expect_b [0:N-1];

    tg16 #(.CARTRIDGE_ENA(1'b1), .CARTRIDGE_HEX(CARTRIDGE_HEX), .CART_BYTES(8192), .CD_ENA(1'b1), .AC_ENA(1'b1)) dut (
        .i_hucard(1'b0), .i_clk(clk), .i_rst_n(rst_n), .i_pad(8'h00), .i_pad6(4'h0), .i_pad6_ena(1'b0), .i_sgx(1'b0),
        .i_cd_img_present(1'b0), .o_cd_img_req(), .o_cd_img_hdr(), .o_cd_img_lba(),
        .i_cd_img_valid(1'b0), .i_cd_img_data(8'h00), .o_cd_play_state(), .o_cd_play_lba(), .o_cd_adpcm(), .o_cd_left(), .o_cd_right(),
        .i_cart_we(1'b0), .i_cart_wadr(13'd0), .i_cart_wdat(8'h00),
        .o_cart_cs(), .o_cart_wr(), .o_cart_adr(), .o_cart_wdat(), .i_cart_rdat(8'hFF),
        .i_cart_ready(1'b1), .o_cart_ena(), .o_cart_ac(),
        .o_vga_hsync(hs), .o_vga_vsync(vs), .o_vga_de(de), .o_vga_r(r), .o_vga_g(g), .o_vga_b(b),
        .o_audio(audio), .o_audio_left(), .o_audio_right(), .o_frame(frame), .o_gpio(gpio));

    int pass_count = 0, fail_count = 0;
    bit irq2_seen = 0;
    always @(posedge clk) if (rst_n && !dut.w_irq2_n) irq2_seen <= 1;

    initial begin
        int cycles;
        for (int i = 0; i < N; i++) expect_b[i] = 8'hXX;
        $readmemh(EXPECT_HEX, expect_b);
        repeat (10) @(posedge clk);
        rst_n = 1'b1;
        for (cycles = 0; cycles < 200000 && dut.u_system.u_work_ram.mem[16'h100] !== 8'hA5; cycles++)
            @(posedge clk);
        if (cycles == 200000) begin
            fail_count++; $display("FAIL: the program did not finish");
        end
        for (int i = 0; i < N; i++) begin
            logic [7:0] got;
            got = dut.u_system.u_work_ram.mem[i];
            if (got === expect_b[i]) pass_count++;
            else begin
                fail_count++;
                $display("FAIL: result %0d: %02h, expected %02h (see sw/tg16_arcade_test.exp)", i, got, expect_b[i]);
            end
        end
        if (!irq2_seen) pass_count++; else begin fail_count++; $display("FAIL: IRQ2 asserted"); end
        $display("tg16_arcade_sys_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_arcade_sys_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
