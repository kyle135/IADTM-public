//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sd_reader_tb.sv
// Module:      sd_reader_tb (with sd_reader_cfg_tb; card model in sd_card_model.sv)
// Description: Self-checking bench for sd_reader (Basys 2 + SD card in SPI mode).
//              sd_card_model (sd_card_model.sv) answers in SPI mode 0 (samples MOSI on SCLK rising, changes
//              MISO after SCLK falling) and logs every command. Six cards run side by side:
//               C1 SDHC v2 (CMD8 echo, ACMD41 busy twice, CCS = 1)  -> done, HC, v2;
//               C2 SDSC v2 (CCS = 0)                                -> done, v2;
//               C3 SD v1 (CMD8 illegal, CMD16 512)                  -> done;
//               C4 no card (MISO stays high)                        -> "Err1" after 10 CMD0s;
//               C5 data error token after CMD17                     -> "Err6";
//               C6 wrong CMD8 check pattern                         -> "Err2".
//              For every card: >= 74 clocks with CS and MOSI high before CMD0; CMD0 and CMD8
//              carry valid CRC7s; ACMD41 always follows CMD55 and sets HCS only for v2
//              cards; CMD17 reads block 0; no write command is ever sent; SCLK <= 400 kHz;
//              the command order is as expected; LD7..LD0 show done/error/busy/HC/v2/step.
//              After a good read the 7-segment shows bytes 2*SW and 2*SW+1 (SW = $FF -> 55AA).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module sd_reader_cfg_tb #(
    parameter string NAME      = "C",
    parameter bit    PRESENT   = 1,
    parameter bit    V2        = 1,
    parameter bit    CCS       = 1,
    parameter bit    BAD_ECHO  = 0,
    parameter bit    BAD_TOKEN = 0,
    parameter logic [7:0] EXP_LED = 8'h9E,
    parameter int    EXP_ERR   = 0,       // 0 = success, else the code on the display
    parameter string EXP_CMDS  = ""       // command order, e.g. "0 8 55 41 58 17"
)(output logic done, output int fails);

    logic       clk = 0;
    logic       btn0 = 0;
    logic [7:0] sw = 8'h00;
    wire        cs, sclk, mosi, miso, dp;
    wire  [7:0] led;
    wire  [6:0] seg;
    wire  [3:0] an;
    always #10 clk = ~clk;

    sd_reader dut (.mclk(clk), .btn0(btn0), .sw(sw), .sd_cs(cs), .sd_sclk(sclk), .sd_mosi(mosi),
                   .sd_miso(miso), .led(led), .seg(seg), .dp(dp), .an(an));
    sd_card_model #(.PRESENT(PRESENT), .V2(V2), .CCS(CCS), .BAD_ECHO(BAD_ECHO), .BAD_TOKEN(BAD_TOKEN))
        card (.cs(cs), .sclk(sclk), .mosi(mosi), .miso(miso));

    task automatic check(input string what, input bit cond);
        if (!cond) begin fails++; $display("[FAIL] %s: %s", NAME, what); end
    endtask

    // SCLK period (rising to rising) within a byte
    longint t_rise = 0, cyc = 0;
    int     min_period = 1 << 30;
    always @(posedge clk) cyc <= cyc + 1;
    always @(posedge sclk) begin
        if (t_rise != 0 && cyc - t_rise < min_period) min_period = int'(cyc - t_rise);
        t_rise = cyc;
    end

    localparam logic [6:0] HEX [16] = '{7'h40, 7'h79, 7'h24, 7'h30, 7'h19, 7'h12, 7'h02, 7'h78,
                                        7'h00, 7'h10, 7'h08, 7'h03, 7'h46, 7'h21, 7'h06, 7'h0E};

    task automatic glyphs(output logic [6:0] g [4]);
        repeat (4 * 65536 + 4) begin
            @(negedge clk);
            case (an)
                4'b0111: g[0] = seg;
                4'b1011: g[1] = seg;
                4'b1101: g[2] = seg;
                4'b1110: g[3] = seg;
                default: ;
            endcase
        end
    endtask

    function automatic string cmds_str();
        string s = "";
        foreach (card.log_cmd[i]) s = {s, (i == 0) ? "" : " ", $sformatf("%0d", card.log_cmd[i])};
        return s;
    endfunction

    initial begin
        logic [6:0] g [4];
        done = 0; fails = 0;
        repeat (100) @(negedge clk);
        glyphs(g);
        check("display shows ---- before the first read", g[0] === 7'h3F && g[1] === 7'h3F && g[2] === 7'h3F && g[3] === 7'h3F);

        // press: held past the 2^20-clock debounce
        btn0 = 1; repeat (1_100_000) @(negedge clk); btn0 = 0;
        fork
            wait (led[7] || led[6]);
            repeat (30_000_000) @(negedge clk);
        join_any
        disable fork;
        repeat (10) @(negedge clk);

        check($sformatf("LEDs %h, expected %h", led, EXP_LED), led === EXP_LED);
        check($sformatf("command order \"%s\", expected \"%s\"", cmds_str(), EXP_CMDS), cmds_str() == EXP_CMDS);
        check($sformatf("%0d SCLK rises with CS and MOSI high before CMD0", card.pre_clocks),
              card.pre_clocks >= 74 && !card.pre_mosi_low);
        check($sformatf("SCLK period %0d clocks (<= 400 kHz needs >= 125)", min_period), min_period >= 125);
        check($sformatf("card model saw %0d protocol errors", card.errors), card.errors == 0);
        check("CS high when finished", cs === 1'b1);

        if (EXP_ERR == 0) begin
            int bad = 0;
            for (int k = 0; k < 4; k++) begin
                automatic int s = (k == 3) ? 255 : k * 85;
                automatic logic [7:0] e0 = card.data[2*s];
                automatic logic [7:0] e1 = card.data[2*s+1];
                sw = 8'(s);
                glyphs(g);
                if (g[0] !== HEX[e0[7:4]] || g[1] !== HEX[e0[3:0]] || g[2] !== HEX[e1[7:4]] || g[3] !== HEX[e1[3:0]]) begin
                    bad++; $display("  %s SW=%0d shows %h %h %h %h, expected bytes %h %h", NAME, s, g[0], g[1], g[2], g[3], e0, e1);
                end
            end
            check($sformatf("display shows the block bytes picked by SW (%0d of 4 wrong)", bad), bad == 0);
        end else begin
            glyphs(g);
            check($sformatf("display shows Err%0d (%h %h %h %h)", EXP_ERR, g[0], g[1], g[2], g[3]),
                  g[0] === 7'h06 && g[1] === 7'h2F && g[2] === 7'h2F && g[3] === HEX[EXP_ERR]);
        end

        if (fails == 0) $display("[PASS] %s: %s", NAME, (EXP_ERR == 0) ? "block 0 read" : $sformatf("Err%0d as expected", EXP_ERR));
        done = 1;
    end
endmodule

module sd_reader_tb;
    logic [5:0] d;
    int f [6];
    sd_reader_cfg_tb #(.NAME("C1 SDHC"), .EXP_LED(8'h9E), .EXP_CMDS("0 8 55 41 55 41 55 41 58 17")) c1 (.done(d[0]), .fails(f[0]));
    sd_reader_cfg_tb #(.NAME("C2 SDSC v2"), .CCS(0), .EXP_LED(8'h8E), .EXP_CMDS("0 8 55 41 55 41 55 41 58 17")) c2 (.done(d[1]), .fails(f[1]));
    sd_reader_cfg_tb #(.NAME("C3 SD v1"), .V2(0), .CCS(0), .EXP_LED(8'h86), .EXP_CMDS("0 8 55 41 55 41 55 41 16 17")) c3 (.done(d[2]), .fails(f[2]));
    sd_reader_cfg_tb #(.NAME("C4 no card"), .PRESENT(0), .EXP_LED(8'h41), .EXP_ERR(1), .EXP_CMDS("")) c4 (.done(d[3]), .fails(f[3]));
    sd_reader_cfg_tb #(.NAME("C5 error token"), .BAD_TOKEN(1), .EXP_LED(8'h5E), .EXP_ERR(6), .EXP_CMDS("0 8 55 41 55 41 55 41 58 17")) c5 (.done(d[4]), .fails(f[4]));
    sd_reader_cfg_tb #(.NAME("C6 bad CMD8 echo"), .BAD_ECHO(1), .EXP_LED(8'h4A), .EXP_ERR(2), .EXP_CMDS("0 8")) c6 (.done(d[5]), .fails(f[5]));

    initial begin
        int total = 0;
        wait (&d);
        foreach (f[i]) total += f[i];
        if (total == 0) $display("[sd_reader_tb] SIMULATION PASS");
        else begin
            $display("[sd_reader_tb] SIMULATION FAIL");
            $fatal(1, "sd_reader_tb: %0d checks failed", total);
        end
        $finish;
    end
endmodule

`default_nettype wire
