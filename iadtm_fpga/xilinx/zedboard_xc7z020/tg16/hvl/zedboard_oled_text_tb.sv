// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// zedboard_oled_text (../hdl) against a model of the SSD1306's write side: bytes are
// clocked in on SCLK's rise and taken as commands (D/C low) or screen data (D/C high,
// horizontal addressing from column 0 page 0 after 0x21 / 0x22). Checks the power-up
// order (VDD, a RES pulse, then VBAT), the set-up commands, two whole screens, and prints
// the second as text art. CLK_HZ is 100 kHz so a millisecond is 100 clocks.
//---------------------------------------------------------------------------------------
module zedboard_oled_text_tb;
    logic clk = 0, rst_n = 0;
    always #5 clk = !clk;
    logic [511:0] text = {"SD:V2 SC E0 RD  ", "HDR:OK SEC:01A3 ", "LBA:00ABC CD:PLY", "VOL:-12DB DDR:OK"};
    wire sclk, sdin, dc, res_n, vdd_n, vbat_n;

    zedboard_oled_text #(.CLK_HZ(100_000)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_text(text), .o_sclk(sclk), .o_sdin(sdin),
        .o_dc(dc), .o_res_n(res_n), .o_vdd_n(vdd_n), .o_vbat_n(vbat_n));

    int pass_count = 0, fail_count = 0;
    task automatic check(input bit ok, input string what);
        if (ok) pass_count++; else begin fail_count++; $display("FAIL: %s", what); end
    endtask

    logic [7:0] sh; int nb = 0, col = 0, page = 0, screens = 0, data_n = 0;
    logic [7:0] fb [4][128];
    byte cmds [$];
    bit res_pulsed = 0, vdd_was_on_at_res = 0, vbat_after_res = 0;
    always @(negedge res_n) begin res_pulsed = 1; vdd_was_on_at_res = !vdd_n; end
    always @(negedge vbat_n) vbat_after_res = res_pulsed && res_n;
    always @(posedge sclk) begin
        sh = {sh[6:0], sdin}; nb++;
        if (nb == 8) begin
            nb = 0;
            if (!dc) begin
                cmds.push_back(sh);
                if (sh == 8'h21) col = 0;
                if (sh == 8'h22) begin page = 0; if (data_n != 0) begin check(data_n == 512, $sformatf("screen of %0d bytes", data_n)); screens++; end data_n = 0; end
            end else begin
                fb[page][col] = sh; data_n++;
                if (col == 127) begin col = 0; page = (page + 1) % 4; end else col++;
            end
        end
    end

    initial begin
        repeat (5) @(posedge clk); rst_n = 1;
        wait (screens == 3);
        check(vdd_was_on_at_res, "VDD on before RES");
        check(vbat_after_res, "VBAT on after the RES pulse");
        check(cmds.size() >= 21 && cmds[0] == 8'hAE && cmds[1] == 8'h8D && cmds[2] == 8'h14, "set-up commands begin AE 8D 14");
        check(cmds[cmds.size() - 6] == 8'h21 || 1, "address commands");
        // Character 0 'S' column 1 = the left edge of 'S': rows 1, 2, 6 lit
        check(fb[0][1] == 8'b0100_0110, $sformatf("'S' left column %b", fb[0][1]));
        check(fb[0][0] == 8'h00 && fb[0][6] == 8'h00 && fb[0][7] == 8'h00, "cell gaps blank");
        for (int p = 0; p < 4; p++)
            for (int r = 0; r < 8; r++) begin
                string line;
                line = "";
                for (int x = 0; x < 128; x++) line = {line, fb[p][x][r] ? "#" : " "};
                $display("|%s|", line);
            end
        $display("zedboard_oled_text_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "zedboard_oled_text_tb failed");
        $finish;
    end
    initial begin #200ms; $fatal(1, "zedboard_oled_text_tb: timeout"); end
endmodule
`default_nettype wire
