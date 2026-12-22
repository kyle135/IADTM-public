//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_iris_4d70_top_tb.sv
//  Module:      sgi_iris_4d70_top_tb
//  Description:
//      The board image from its pins: a PROM runs on sgi_iris_4d70_top with an SDRAM that
//      powers up full of noise and, with +DISK, a microSD card. What serial port 0 sends at
//      9600 baud (+BAUD) is printed with the clock and goes to +CONSOLE.
//
//      +SCRIPT=<file> types on serial port 0: each line is a text to wait for, a tab and what
//      to type then, ended by a carriage return. A line without a tab ends the run once its
//      text is seen. The run also ends after +MAX=<clocks>.
//      +DISK=<hex, a byte a line>, +DISK_OUT=<hex> writes the card back at the end.
//      The PROM and NVRAM images are parameters of the top (PROM_FILE, NVRAM_FILE).
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sgi_iris_4d70_top_tb;
    int            BIT    = 25_000_000 / 9600;  // Clocks a bit
    localparam int BLOCKS = 4096;

    logic        clk50 = 1'b0, key_n = 1'b0, rxd = 1'b1;
    always #20 clk50 = ~clk50;                  // The PLL model passes it on as the 25 MHz
    wire         clk = dut.w_clk;

    wire         txd, cs_n, sclk, mosi, miso, sd_clk, sd_cke, sd_cs_n, ras_n, cas_n, we_n, ldqm, udqm;
    wire  [1:0]  bs, leds;
    wire  [12:0] a;
    wire  [15:0] dq;

    sgi_iris_4d70_top dut (
        .I_CLK(clk50), .I_RST_N(key_n), .I_UART_RXD(rxd), .O_UART_TXD(txd),
        .I_UART1_RXD(1'b1), .O_UART1_TXD(), .O_UART1_GND(),
        .O_CARD_CS_N(cs_n), .O_CARD_CLK(sclk), .O_CARD_MOSI(mosi), .I_CARD_MISO(miso),
        .O_SD_CLK(sd_clk), .O_SD_CKE(sd_cke), .O_SD_CS_N(sd_cs_n), .O_SD_RAS_N(ras_n), .O_SD_CAS_N(cas_n),
        .O_SD_WE_N(we_n), .O_SD_LDQM(ldqm), .O_SD_UDQM(udqm), .O_SD_BS(bs), .O_SD_A(a), .T_SD_DQ(dq),
        .O_LEDS(leds));

    sgi_sd_card_model #(.BLOCKS(BLOCKS)) card (.i_cs_n(cs_n), .i_sclk(sclk), .i_mosi(mosi), .o_miso(miso));

    //-----------------------------------------------------------------------------------
    // The SDRAM, for speed without the checks of ../hvl/sdram_model.sv (sdram_check has them):
    // CAS latency 2, bursts of four, auto-precharge
    //-----------------------------------------------------------------------------------
    logic [15:0] sd [0:(1<<24)-1];
    logic [12:0] row [0:3];
    logic [23:0] ba = '0;
    logic [15:0] q = '0, q1 = '0;
    int          wn = 4, rn = 4;
    logic        oe1 = 1'b0, oe = 1'b0;
    function automatic logic [23:0] beat(input logic [23:0] b, input int k);
        return {b[23:2], b[1:0] + 2'(k)};
    endfunction
    assign dq = oe ? q : 16'hzzzz;
    always @(posedge sd_clk) begin : p_sdram
        q <= q1; oe <= oe1;
        if (!sd_cs_n && ras_n && !cas_n) begin
            ba = {bs, row[bs], a[8:0]};
            if (we_n) rn = 0; else wn = 0;
        end
        if (!sd_cs_n && !ras_n && cas_n && we_n) row[bs] <= a;
        if (wn < 4) begin
            if (!ldqm) sd[beat(ba, wn)][7:0]  <= dq[7:0];
            if (!udqm) sd[beat(ba, wn)][15:8] <= dq[15:8];
            wn++;
        end
        oe1 <= rn < 4;
        if (rn < 4) begin q1 <= sd[beat(ba, rn)]; rn++; end
    end

    //-----------------------------------------------------------------------------------
    // Serial port 0: receive, print, match
    //-----------------------------------------------------------------------------------
    string      expect_q[$], type_q[$], since = "", line = "";
    logic       last_q[$];
    logic       match = 1'b0, seen = 1'b0;
    int         fd = 0, chars = 0, rc = 0, rb = -1, frame = 0;
    longint     n = 0;
    logic [7:0] rs = '0;

    function automatic logic ends_with(input string t, input string e);
        return t.len() >= e.len() && t.substr(t.len() - e.len(), t.len() - 1) == e;
    endfunction

    always @(posedge clk) begin : p_rx
        n <= n + 1;
        if (rb < 0) begin
            if (!txd) begin rb = 0; rc = BIT + BIT / 2; end
        end else if (rc != 0) rc--;
        else begin
            rc = BIT - 1;
            if (rb < 8) begin rs[rb] = txd; rb++; end
            else begin
                automatic string c = string'(rs);
                rb = -1;
                if (!txd) frame++;
                chars++;
                if (fd != 0) $fwrite(fd, "%s", c);
                since = {since, c};
                if (since.len() > 200) since = since.substr(since.len() - 100, since.len() - 1);
                match = expect_q.size() != 0 && ends_with(since, expect_q[0]);
                if (c == "\n") begin $display("%0d: %s", n, line); $fflush(); line = ""; end
                else if (c != "\015") line = {line, c};
            end
        end
    end

    // The keyboard
    task automatic key(input logic [7:0] c);
        rxd = 1'b0; repeat (BIT) @(posedge clk);
        for (int b = 0; b < 8; b++) begin rxd = c[b]; repeat (BIT) @(posedge clk); end
        rxd = 1'b1; repeat (3 * BIT) @(posedge clk);
    endtask
    initial begin : p_type
        automatic string t;
        wait (key_n);
        while (expect_q.size() != 0) begin
            wait (match);
            repeat (30 * BIT) @(posedge clk);   // The rest of the line, if any
            if (last_q[0]) begin seen = 1'b1; break; end
            since = "";
            match = 1'b0;
            t = type_q[0];
            void'(expect_q.pop_front()); void'(type_q.pop_front()); void'(last_q.pop_front());
            for (int i = 0; i < t.len(); i++) key(t[i]);
            key(8'h0D);
        end
    end

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : p_run
        automatic string  s, l;
        automatic longint max_clocks = 2_000_000_000;
        automatic int     f, k;
        if ($value$plusargs("BAUD=%d", k)) BIT = 25_000_000 / k;
        void'($value$plusargs("MAX=%d", max_clocks));
        if ($value$plusargs("CONSOLE=%s", s)) fd = $fopen(s, "w");
        foreach (sd[i]) sd[i] = 16'((i * 32'h9E3779B1) >> 13);
        foreach (card.mem[i]) card.mem[i] = 8'h00;
        if ($value$plusargs("DISK=%s", s)) $readmemh(s, card.mem);
        else card.pulled = 1'b1;
        if ($value$plusargs("SCRIPT=%s", s)) begin
            f = $fopen(s, "r");
            if (f == 0) $fatal(1, "cannot open %s", s);
            while ($fgets(l, f) != 0) begin
                if (l.len() != 0 && l[l.len() - 1] == "\n") l = l.substr(0, l.len() - 2);
                for (k = 0; k < l.len() && l[k] != "\t"; k++) ;
                expect_q.push_back(l.substr(0, k - 1));
                type_q.push_back(k + 1 < l.len() ? l.substr(k + 1, l.len() - 1) : "");
                last_q.push_back(k == l.len());
            end
            $fclose(f);
        end
        #1000 key_n = 1'b1;
        while (!seen && n < max_clocks) @(posedge clk);
        if (line.len() != 0) $display("%0d: %s", n, line);
        if (fd != 0) $fclose(fd);
        if ($value$plusargs("DISK_OUT=%s", s)) $writememh(s, card.mem);
        $display("[sgi_iris_4d70_top_tb] %s after %0d clocks, %0d characters, %0d framing errors, card: %0d read, %0d written, %0d errors",
                 seen ? "SCRIPT done" : "TIMEOUT", n, chars, frame, card.n_read, card.n_write, card.n_err);
        $display("RESULT: %s", (seen && frame == 0 && card.n_err == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule

// ../hdl/sys_pll.v's ports, with its input passed on as c2: this bench drives it at 25 MHz
module sys_pll (
    input  wire areset, inclk0,
    output wire c0, c1, c2, locked
);
    logic [3:0] r_lock = '0;
    always @(posedge inclk0 or posedge areset) if (areset) r_lock <= '0; else if (!locked) r_lock <= r_lock + 4'd1;
    assign locked = &r_lock;
    assign {c0, c1, c2} = {2'b00, inclk0};
endmodule
`default_nettype wire
