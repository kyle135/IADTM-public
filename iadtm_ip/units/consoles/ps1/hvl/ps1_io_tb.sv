//---------------------------------------------------------------------------------------
// File Name: ps1_io_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: Bench for the controller port: ps1_io with a ps1_digital_pad on each port
//      The bus side holds an access until it is acknowledged, as ps1_cpu does. Scans both
//      pads the way a game does (a byte, then /ACK through the interrupt) with random
//      buttons, and checks: the ID and button bytes, the 250 kHz clock, LSB first with the
//      data changing on the falling edge, /ACK after every byte but the last, an empty
//      port, a memory-card byte the pad must ignore, the FIFO (previews, a word read, an
//      overrun), the holding register, RXEN, the receive and transmit interrupts, and
//      the reset bit in the middle of a byte.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_io_tb;

    logic        clk, rst_n;
    logic        sel, we, re, ack, irq, irq_sio1;
    logic [ 4:2] adr;
    logic [31:0] wdat, rdat;
    logic [ 3:0] be;
    logic [ 1:0] att_n, sck, cmd, dat, ack_n;
    logic [15:0] btn [0:1];
    logic [ 1:0] present;
    int          checks, errors;

    always #5 clk = ~clk;

    ps1_io dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( sel ), .i_adr ( adr ), .i_wdat ( wdat ), .i_byte_en ( be ), .i_we ( we ), .i_re ( re ),
        .o_rdat ( rdat ), .o_ack ( ack ),
        .o_ctl1_cmd ( cmd[0] ), .i_ctl1_dat ( dat[0] ), .o_ctl1_att_n ( att_n[0] ),
        .o_ctl1_clk ( sck[0] ), .i_ctl1_ack_n ( ack_n[0] ),
        .o_ctl2_cmd ( cmd[1] ), .i_ctl2_dat ( dat[1] ), .o_ctl2_att_n ( att_n[1] ),
        .o_ctl2_clk ( sck[1] ), .i_ctl2_ack_n ( ack_n[1] ),
        .o_sio1_tx ( ), .i_sio1_rx ( 1'b1 ), .o_irq_pad ( irq ), .o_irq_sio1 ( irq_sio1 ));

    for (genvar g = 0; g < 2; g++) begin : g_pad
        ps1_digital_pad u_pad (
            .i_clk ( clk ), .i_rst_n ( rst_n ), .i_present ( present[g] ), .i_buttons ( btn[g] ),
            .i_att_n ( att_n[g] ), .i_sck ( sck[g] ), .i_cmd ( cmd[g] ),
            .o_dat ( dat[g] ), .o_ack_n ( ack_n[g] ));
    end

    // The line: clock edges counted and timed, the byte on the command line, /ACK pulses
    int          cycle, n_fall, n_ack, t_fall, t_rise, period_bad, half_want;
    logic [ 7:0] seen;
    logic        sck_q, ack_q, cmd_q;
    always @(posedge clk) begin
        cycle <= cycle + 1;
        sck_q <= sck[0];
        cmd_q <= cmd[0];
        ack_q <= &ack_n;
        if (rst_n && sck_q && !sck[0]) begin
            n_fall <= n_fall + 1;
            if (n_fall % 8 != 0 && cycle - t_rise != half_want) period_bad <= period_bad + 1;
            t_fall <= cycle;
        end
        if (rst_n && !sck_q && sck[0]) begin
            if (cycle - t_fall != half_want) period_bad <= period_bad + 1;
            t_rise <= cycle;
            seen   <= {cmd[0], seen[7:1]};
            if (cmd[0] != cmd_q) period_bad <= period_bad + 1;      // Changed at the rising edge
        end
        if (ack_q && !(&ack_n)) n_ack <= n_ack + 1;
        if (sck[0] != sck[1] || cmd[0] != cmd[1]) period_bad <= period_bad + 1;
    end

    task automatic check(input string what, input logic [31:0] got, input logic [31:0] want);
        checks++;
        if (got !== want) begin
            errors++;
            $display("FAIL: %s: %h, expected %h", what, got, want);
        end
    endtask

    task automatic access(input logic [7:0] off, input logic w, input logic [3:0] lanes,
                          input logic [31:0] d, output logic [31:0] q);
        @(negedge clk);
        sel = 1'b1; adr = off[4:2]; be = lanes; wdat = d; we = w; re = !w;
        do @(negedge clk); while (!ack);
        q = rdat;
        sel = 1'b0; we = 1'b0; re = 1'b0;
        @(negedge clk);
    endtask

    logic [31:0] q;
    task automatic wr16(input logic [7:0] off, input logic [15:0] d);
        access(off, 1'b1, off[1] ? 4'b1100 : 4'b0011, {d, d}, q);
    endtask
    task automatic wr8(input logic [7:0] off, input logic [7:0] d);
        access(off, 1'b1, 4'b0001 << off[1:0], {4{d}}, q);
    endtask
    task automatic rd16(input logic [7:0] off, output logic [15:0] d);
        access(off, 1'b0, off[1] ? 4'b1100 : 4'b0011, '0, q);
        d = off[1] ? q[31:16] : q[15:0];
    endtask
    task automatic rd8(output logic [7:0] d);
        access(8'h40, 1'b0, 4'b0001, '0, q);
        d = q[7:0];
    endtask

    // One byte the way a game sends it: write, wait for the answer, then for /ACK's interrupt
    task automatic xfer(input logic [7:0] d, output logic [7:0] r, output logic acked);
        logic [15:0] st;
        int          n;
        wr8(8'h40, d);
        n = 0;
        do begin rd16(8'h44, st); n++; end while (!st[1] && n < 4000);
        if (n == 4000) begin errors++; $display("FAIL: no byte received"); end
        rd8(r);
        acked = 1'b0;
        for (n = 0; n < 1200 && !acked; n++) begin rd16(8'h44, st); acked = st[9]; end
        do begin rd16(8'h44, st); end while (st[7]);                // /ACK high again
        wr16(8'h4A, r_ctrl | 16'h0010);                             // Clear the interrupt
        check("command byte on the wire", 32'(seen), 32'(d));
    endtask

    logic [15:0] r_ctrl;
    task automatic scan(input int port, input logic there);
        logic [7:0]  b [0:4];
        logic        a [0:4];
        logic [15:0] want;
        int          acks;
        want   = btn[port];
        acks   = n_ack;
        r_ctrl = port == 1 ? 16'h3003 : 16'h1003;                   // TXEN, select, /ACK interrupt
        wr16(8'h4A, r_ctrl);
        repeat (300) @(posedge clk);
        check("attention lines", 32'(att_n), port == 1 ? 32'b01 : 32'b10);
        xfer(8'h01, b[0], a[0]);
        check("first byte", 32'(b[0]), 32'hFF);
        check("first /ACK", 32'(a[0]), 32'(there));
        if (there) begin
            btn[port] = 16'($urandom);                              // Must not change this scan
            xfer(8'h42, b[1], a[1]);
            xfer(8'h00, b[2], a[2]);
            xfer(8'h00, b[3], a[3]);
            xfer(8'h00, b[4], a[4]);
            check("ID", {16'd0, b[2], b[1]}, 32'h5A41);
            check("buttons", {16'd0, b[4], b[3]}, 32'({~want}) & 32'hFFFF);
            check("/ACK after bytes 2-4, not 5", {28'd0, a[1], a[2], a[3], a[4]}, 32'b1110);
            check("/ACK pulses", 32'(n_ack - acks), 32'd4);
        end
        r_ctrl = 16'h0000;
        wr16(8'h4A, r_ctrl);
        repeat (50) @(posedge clk);
        check("attention released", 32'(att_n), 32'b11);
    endtask

    logic [15:0] h;
    logic [ 7:0] x;
    logic        a0;
    initial begin
        clk = 1'b0; rst_n = 1'b0; sel = 1'b0; we = 1'b0; re = 1'b0; adr = '0; be = '0; wdat = '0;
        checks = 0; errors = 0; cycle = 0; n_fall = 0; n_ack = 0; period_bad = 0; half_want = 68;
        t_fall = 0; t_rise = 0; seen = '0; sck_q = 1'b1; ack_q = 1'b1; cmd_q = 1'b1; r_ctrl = '0;
        btn[0] = 16'h0000; btn[1] = 16'hFFFF; present = 2'b11;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // Reset values, and the registers' bits
        access(8'h44, 1'b0, 4'hF, '0, q); check("JOY_STAT after reset", q, 32'h5);
        access(8'h40, 1'b0, 4'hF, '0, q); check("JOY_DATA after reset", q, 32'h0);
        wr16(8'h4A, 16'h0040);
        wr16(8'h48, 16'h000D);
        wr16(8'h4E, 16'h0088);
        access(8'h48, 1'b0, 4'hF, '0, q); check("JOY_MODE and JOY_CTRL", q, 32'h0000_000D);
        access(8'h4C, 1'b0, 4'hF, '0, q); check("JOY_BAUD", q, 32'h0088_0000);
        wr16(8'h5A, 16'hFFFF);
        access(8'h58, 1'b0, 4'hF, '0, q); check("SIO1 reads 0", q, 32'h0);

        // Scans: all released, all pressed, each button, random; both ports
        scan(0, 1'b1);
        scan(1, 1'b1);
        for (int i = 0; i < 16; i++) begin btn[i % 2] = 16'(1 << i); scan(i % 2, 1'b1); end
        for (int i = 0; i < 20; i++) begin
            btn[0] = 16'($urandom); btn[1] = 16'($urandom);
            scan(int'($urandom_range(1)), 1'b1);
        end
        present = 2'b10; scan(0, 1'b0); scan(1, 1'b1);
        present = 2'b01; scan(1, 1'b0); scan(0, 1'b1);
        present = 2'b11;

        // The memory card's address: the pad stays out of it, then answers the next scan
        r_ctrl = 16'h1003; wr16(8'h4A, r_ctrl);
        xfer(8'h81, x, a0); check("81: no data", 32'(x), 32'hFF); check("81: no /ACK", 32'(a0), 32'd0);
        xfer(8'h42, x, a0); check("81 42: no data", 32'(x), 32'hFF); check("81 42: no /ACK", 32'(a0), 32'd0);
        wr16(8'h4A, 16'h0000);
        scan(0, 1'b1);

        // Not selected: the clock runs but nothing is received, unless bit 2 asks for a byte
        wr16(8'h4A, 16'h0001); wr8(8'h40, 8'hA5); repeat (1300) @(posedge clk);
        rd16(8'h44, h); check("no select, no byte", {22'd0, h[9:0]}, 32'h005);
        check("the byte still goes out", 32'(seen), 32'hA5);
        wr16(8'h4A, 16'h0005); wr8(8'h40, 8'h5A); repeat (1300) @(posedge clk);
        rd16(8'h44, h); check("RXEN receives one", {22'd0, h[9:0]}, 32'h007);
        rd16(8'h4A, h); check("and clears itself", 32'(h), 32'h0001);
        rd8(x);

        // A byte written with TXEN off waits; the holding register takes one while another goes
        wr16(8'h4A, 16'h0002); wr8(8'h40, 8'h11);
        repeat (1300) @(posedge clk);
        rd16(8'h44, h); check("held without TXEN", {22'd0, h[9:0]}, 32'h000);
        wr16(8'h4A, 16'h0003); repeat (20) @(posedge clk); wr8(8'h40, 8'h22);
        rd16(8'h44, h); check("one going, one held", {22'd0, h[9:0]}, 32'h000);
        repeat (1300) @(posedge clk);
        rd16(8'h44, h); check("second going", {22'd0, h[9:0]}, 32'h003);
        repeat (1300) @(posedge clk);
        rd16(8'h44, h); check("both gone", {22'd0, h[9:0]}, 32'h007);
        rd8(x); rd8(x);
        rd16(8'h44, h); check("FIFO empty", {22'd0, h[9:0]}, 32'h005);
        wr16(8'h4A, 16'h0000);

        // The FIFO: nine bytes of a scan's answers and more, the receive interrupt after four
        btn[0] = 16'h1234;
        wr16(8'h4A, 16'h0A03);                                      // RX interrupt, 4 bytes
        for (int i = 0; i < 5; i++) begin
            wr8(8'h40, i == 0 ? 8'h01 : i == 1 ? 8'h42 : 8'h00);
            repeat (1500) @(posedge clk);
            check("receive interrupt", 32'(irq), 32'(i >= 3));
        end
        access(8'h40, 1'b0, 4'hF, '0, q); check("a word takes four", q, 32'hCB5A_41FF);
        rd16(8'h44, h); check("one left", {22'd0, h[9:0]}, 32'h207);
        rd8(x); check("the fifth", 32'(x), 32'hED);
        wr16(8'h4A, 16'h0013); check("acknowledged", 32'(irq), 32'd0);
        wr16(8'h4A, 16'h0000);

        // The transmit interrupt, then the reset bit in the middle of a byte
        wr16(8'h4A, 16'h0403); repeat (3) @(posedge clk); check("transmit interrupt", 32'(irq), 32'd1);
        wr16(8'h4A, 16'h0413); wr8(8'h40, 8'h01); repeat (300) @(posedge clk);
        check("clock running", 32'(dut.r_busy), 32'd1);
        half_want = 1000000;                                        // Edges cut short from here
        wr16(8'h4A, 16'h0040);
        repeat (20) @(posedge clk);
        check("reset: idle lines", {26'd0, att_n, sck, cmd}, 32'h3F);
        access(8'h44, 1'b0, 4'hF, '0, q); check("reset: JOY_STAT", q, 32'h5);
        access(8'h48, 1'b0, 4'hF, '0, q); check("reset: JOY_CTRL", q, 32'h0);
        access(8'h4C, 1'b0, 4'hF, '0, q); check("reset: JOY_BAUD", q, 32'h0);
        half_want = 68; n_fall = 0;
        period_bad = period_bad - (period_bad > 0 ? 1 : 0);         // The edge the reset made
        wr16(8'h48, 16'h000D); wr16(8'h4E, 16'h0088);
        scan(0, 1'b1);

        check("clock edges out of place", 32'(period_bad), 32'd0);
        if (errors == 0) $display("PASS: ps1_io_tb: %0d checks", checks);
        else             $display("FAIL: ps1_io_tb: %0d of %0d checks", errors, checks);
        if (errors != 0) $fatal(1);
        $finish;
    end

    initial begin #400ms; $fatal(1, "FAIL: ps1_io_tb: timeout"); end

endmodule : ps1_io_tb
`default_nettype wire
