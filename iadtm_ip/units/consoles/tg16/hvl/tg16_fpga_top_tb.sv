// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// The whole console (tg16) running sw/tg16_test_card.hex from the HuCard ROM.
//  - VGA timing on the outputs: 682 clocks a line with 82 of sync, 526 lines a frame with
//    2 of sync, 512 x 480 picture clocks (o_vga_de)
//  - The card's picture: red overscan around a 448-clock window of stripes, 8 clocks of
//    color 1 then 8 of blue
//  - The pad: color 1 is the direction bits the program reads (Up, Right, Down, Left = 0
//    when pressed), so it changes as i_pad changes
module tg16_fpga_top_tb #(
    parameter CARTRIDGE_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/tg16_test_card.hex"
);
    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;                       // 21.477 MHz

    logic [7:0] pad = 8'h00;
    wire        hs, vs, de, frame;
    wire  [7:0] r, g, b, gpio;
    wire  [9:0] audio;

    tg16 #(.CARTRIDGE_ENA(1'b1), .CARTRIDGE_HEX(CARTRIDGE_HEX), .CART_BYTES(8192)) dut (
        .i_hucard(1'b0), .i_clk(clk), .i_rst_n(rst_n), .i_pad(pad), .i_pad6(4'h0), .i_pad6_ena(1'b0), .i_sgx(1'b0),
        .i_cd_img_present(1'b0), .o_cd_img_req(), .o_cd_img_hdr(), .o_cd_img_lba(),
        .i_cd_img_valid(1'b0), .i_cd_img_data(8'h00), .o_cd_play_state(), .o_cd_play_lba(), .o_cd_adpcm(), .o_cd_left(), .o_cd_right(),
        .i_cart_we(1'b0), .i_cart_wadr(13'd0), .i_cart_wdat(8'h00),
        .o_cart_cs(), .o_cart_wr(), .o_cart_adr(), .o_cart_wdat(), .i_cart_rdat(8'hFF),
        .i_cart_ready(1'b1), .o_cart_ena(), .o_cart_ac(),
        .o_vga_hsync(hs), .o_vga_vsync(vs), .o_vga_de(de), .o_vga_r(r), .o_vga_g(g), .o_vga_b(b),
        .o_audio(audio), .o_frame(frame), .o_gpio(gpio));

    int pass_count = 0, fail_count = 0;
    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin fail_count++; $display("FAIL: %s %s", what, detail); end
    endtask

    // Clock counters on the outputs
    longint n = 0;
    always @(posedge clk) n++;

    logic [23:0] line_rgb [0:511];
    task automatic grab_line(input int want);       // Picture line 'want' of the next frame
        int pl = -1, p = 0;
        logic prev = 0;
        @(negedge vs);
        forever begin
            @(posedge clk);
            if (de && !prev) begin pl++; p = 0; end
            if (de && pl == want) begin line_rgb[p] = {r, g, b}; p++; end
            if (!de && prev && pl == want) break;
            prev = de;
        end
    endtask

    function automatic string rgb(input logic [23:0] c);
        return $sformatf("%06h", c);
    endfunction

    task automatic check_stripes(input string what, input logic [23:0] c1);
        int okc = 0;
        for (int p = 0; p < 32; p++) okc += (line_rgb[p] == 24'hFF0000);
        for (int p = 480; p < 512; p++) okc += (line_rgb[p] == 24'hFF0000);
        check({what, ": red borders"}, okc == 64, $sformatf("%0d of 64; col 0 %s", okc, rgb(line_rgb[0])));
        okc = 0;
        for (int p = 32; p < 480; p++)
            okc += (line_rgb[p] == ((((p - 32) / 8) % 2 == 0) ? c1 : 24'h0000FF));
        check({what, ": stripes"}, okc == 448,
              $sformatf("%0d of 448; cols 32 %s, 40 %s, expected color 1 %s",
                        okc, rgb(line_rgb[32]), rgb(line_rgb[40]), rgb(c1)));
    endtask

    initial begin
        longint t0, t1, t2, t3;
        int lines, de_lines, de_clk, hs_low;
        repeat (10) @(posedge clk);
        rst_n = 1'b1;

        // Timing
        @(negedge hs); t0 = n;
        @(posedge hs); t1 = n;
        @(negedge hs); t2 = n;
        check("hsync: 682-clock line", t2 - t0 == 682, $sformatf("%0d", t2 - t0));
        check("hsync: 82 clocks low", t1 - t0 == 82, $sformatf("%0d", t1 - t0));
        @(negedge vs); t0 = n;
        @(posedge vs); t1 = n;
        de_lines = 0; de_clk = 0;
        fork
            begin @(negedge vs); t2 = n; end
            begin
                logic prev = 0;
                while (1) begin
                    @(posedge clk);
                    if (de) de_clk++;
                    if (de && !prev) de_lines++;
                    prev = de;
                end
            end
        join_any
        disable fork;
        check("vsync: 526 lines", t2 - t0 == 682 * 526, $sformatf("%0d clocks", t2 - t0));
        check("vsync: 2 lines low", t1 - t0 == 2 * 682, $sformatf("%0d clocks", t1 - t0));
        check("picture: 480 lines", de_lines == 480, $sformatf("%0d", de_lines));
        check("picture: 512 x 480 clocks", de_clk == 512 * 480, $sformatf("%0d", de_clk));

        // The card's picture, nothing pressed: color 1 = $00F (red 1, blue 7)
        repeat (3) @(negedge vs);
        grab_line(100);
        check_stripes("nothing pressed", 24'h2400FF);
        grab_line(479);
        check_stripes("last line", 24'h2400FF);

        // Up: $00E (blue 6)
        pad = 8'h01;
        repeat (2) @(negedge vs);
        grab_line(200);
        check_stripes("Up", 24'h2400DB);
        // Right and Left: $005 (red 0, blue 5)
        pad = 8'h0A;
        repeat (2) @(negedge vs);
        grab_line(10);
        check_stripes("Right + Left", 24'h0000B6);
        // Run, Select, II, I are not read with SEL = 1
        pad = 8'hF0;
        repeat (2) @(negedge vs);
        grab_line(300);
        check_stripes("buttons with SEL high", 24'h2400FF);
        check("output port: SEL 1, CLR 0", gpio[1:0] == 2'b01, $sformatf("%02h", gpio));

        $display("tg16_fpga_top_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_fpga_top_tb failed");
        $finish;
    end

    initial begin #1s; $fatal(1, "tg16_fpga_top_tb: timeout"); end
endmodule
`default_nettype wire
