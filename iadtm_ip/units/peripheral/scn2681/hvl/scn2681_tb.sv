//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        scn2681_tb.sv
//  Module:      scn2681_tb
//  Description:
//      Self-checking bench for scn2681. A serial line model of its own, timed in
//      nanoseconds, sends to and receives from the pins, so a wrong baud rate or frame
//      cannot cancel out. Covers the character formats, rates, FIFO and overrun, errors,
//      breaks, the loopback modes, flow control, the counter/timer, both ports, and the
//      SGI 4D/70's wiring of OP3 to IP5 and IP6.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module scn2681_tb;

    localparam logic [3:0] MRA = 0, SRA = 1, CRA = 2, RHA = 3, ACR = 4, ISR = 5, CTU = 6,
                           CTL = 7, MRB = 8, SRB = 9, CRB = 10, RHB = 11, IPR = 13,
                           START = 14, STOP = 15;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        x1_en = 1'b0;
    logic [13:0] acc = '0;
    logic        wr = 1'b0, rd = 1'b0;
    logic [3:0]  adr = '0;
    logic [7:0]  wdat = '0;
    wire  [7:0]  rdat;
    wire         irq_n;
    logic        rxd_a = 1'b1, rxd_b = 1'b1;
    wire         txd_a, txd_b;
    logic [6:0]  ip = 7'h00;
    logic        sgi_loop = 1'b0;              // OP3 drives IP5 and IP6
    logic        wire_b = 1'b0;                // TxDB drives RxDB
    wire  [6:0]  ip_pins;
    wire  [7:0]  op;
    int          pass_count = 0, fail_count = 0;

    // 25 MHz, with a 3.6864 MHz enable (2304 / 15625).
    always #20 clk = ~clk;
    always_ff @(posedge clk) begin
        x1_en <= (acc >= 14'd13321);
        acc   <= (acc >= 14'd13321) ? acc - 14'd13321 : acc + 14'd2304;
    end
    assign ip_pins = sgi_loop ? {op[3], op[3], ip[4:0]} : ip;

    scn2681 dut (.i_clk(clk), .i_rst_n(rst_n), .i_x1_en(x1_en), .i_wr(wr), .i_rd(rd),
                 .i_adr(adr), .i_wdat(wdat), .o_rdat(rdat), .o_irq_n(irq_n),
                 .i_rxd_a(rxd_a), .o_txd_a(txd_a), .i_rxd_b(wire_b ? txd_b : rxd_b),
                 .o_txd_b(txd_b), .i_ip(ip_pins), .o_op(op));

    task automatic check(input string name, input int got, input int want);
        if (got === want) pass_count++;
        else begin
            fail_count++;
            $display("[scn2681_tb] MISMATCH %s: got %0h, want %0h", name, got, want);
        end
    endtask

    task automatic near(input string name, input real got, input real want);
        if ((got > want * 0.99) && (got < want * 1.01)) pass_count++;
        else begin
            fail_count++;
            $display("[scn2681_tb] MISMATCH %s: got %0f, want %0f", name, got, want);
        end
    endtask

    task automatic write(input logic [3:0] a, input logic [7:0] d);
        @(negedge clk); wr = 1'b1; adr = a; wdat = d;
        @(negedge clk); wr = 1'b0;
    endtask

    task automatic read(input logic [3:0] a, output logic [7:0] d);
        @(negedge clk); rd = 1'b1; adr = a;
        #1 d = rdat;
        @(negedge clk); rd = 1'b0;
    endtask

    task automatic expect_reg(input string name, input logic [3:0] a, input logic [7:0] d);
        logic [7:0] got;
        read(a, got);
        check(name, got, d);
    endtask

    // Wait for bits of a register, as software polls.
    task automatic poll(input string name, input logic [3:0] a, input logic [7:0] mask);
        logic [7:0] got = '0;
        int         tries = 0;
        while (((got & mask) != mask) && (tries < 40000)) begin
            read(a, got);
            repeat (4) @(negedge clk);
            tries++;
        end
        check(name, got & mask, mask);
    endtask

    // The line model: "extra" is the ninth bit, sent when nine is set.
    task automatic line_send(input int ch, input logic [7:0] d, input int bits, input real t,
                             input logic nine, input logic extra, input logic stop);
        logic [11:0] f;
        int          n;
        f = '1; f[0] = 1'b0; n = 1;
        for (int i = 0; i < bits; i++) f[n++] = d[i];
        if (nine) f[n++] = extra;
        f[n++] = stop;
        for (int i = 0; i < n; i++) begin
            if (ch == 0) rxd_a = f[i]; else rxd_b = f[i];
            #(t);
        end
        if (ch == 0) rxd_a = 1'b1; else rxd_b = 1'b1;
    endtask

    task automatic line_get(input int ch, input int bits, input real t, output logic [9:0] d);
        logic [9:0] got = '0;
        fork : GET
            begin
                if (ch == 0) @(negedge txd_a); else @(negedge txd_b);
                #(t * 0.5) check("start bit", (ch == 0) ? txd_a : txd_b, 0);
                for (int i = 0; i < bits; i++)
                    #(t) got[i] = (ch == 0) ? txd_a : txd_b;
                #(t) check("stop bit", (ch == 0) ? txd_a : txd_b, 1);
            end
            begin
                #(t * 40.0) check("a character came out", 0, 1);
            end
        join_any
        disable GET;
        d = got;
    endtask

    task automatic setup(input int ch, input logic [7:0] mr1, input logic [7:0] mr2,
                         input logic [7:0] csr);
        automatic logic [3:0] b = (ch == 0) ? 4'd0 : 4'd8;
        write(b + CRA, 8'h2A); write(b + CRA, 8'h3A); write(b + CRA, 8'h4A);
        write(b + CRA, 8'h1A);
        write(b + MRA, mr1); write(b + MRA, mr2); write(b + SRA, csr);
        write(b + CRA, 8'h05);
    endtask

    localparam real T9600 = 1.0e9 / 9600.0, T38K = 1.0e9 / 38400.0, T19K = 1.0e9 / 19200.0;
    localparam string TEXT = "Hello, IRIS";
    logic [7:0] b;
    logic [9:0] c;
    realtime    t0, t1;

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (400) @(negedge clk);

        // Reset state.
        expect_reg("SRA after reset", SRA, 8'h00);
        expect_reg("ISR after reset", ISR, 8'h00);
        expect_reg("IP reads bit 7 high", IPR, 8'h80);
        check("pins after reset", {txd_a, txd_b, irq_n, op}, 11'h7FF);

        // Mode register pointer.
        write(MRA, 8'h13); write(MRA, 8'h07);
        expect_reg("pointer stays at MR2", MRA, 8'h07);
        write(CRA, 8'h10);
        expect_reg("MR1", MRA, 8'h13); expect_reg("MR2", MRA, 8'h07);

        // 9600 8N1 on both channels, both ways, and the FIFO.
        setup(0, 8'h13, 8'h07, 8'hBB); setup(1, 8'h13, 8'h07, 8'hBB);
        expect_reg("SRA enabled", SRA, 8'h0C);
        fork
            write(RHA, 8'hA5);
            line_get(0, 8, T9600, c);
        join
        check("9600 8N1 A sent", c, 8'hA5);
        fork
            begin write(RHB, 8'h3C); poll("TxRDYB again", SRB, 8'h04); write(RHB, 8'hC1);
                  expect_reg("SRB with one waiting", SRB, 8'h00); end
            begin line_get(1, 8, T9600, c); check("B sent, first", c, 8'h3C);
                  line_get(1, 8, T9600, c); check("B sent, second", c, 8'hC1); end
        join
        #(T9600) expect_reg("TxEMT at the end", SRB, 8'h0C);
        line_send(0, 8'h81, 8, T9600 * 1.02, 0, 0, 1);     // 2% off is still good
        line_send(0, 8'h7E, 8, T9600 * 0.98, 0, 0, 1);
        expect_reg("RxRDY", SRA, 8'h0D);
        line_send(0, 8'h33, 8, T9600, 0, 0, 1); #(T9600);
        expect_reg("FFULL", SRA, 8'h0F);
        line_send(0, 8'h44, 8, T9600, 0, 0, 1); #(T9600);
        expect_reg("a fourth waits", SRA, 8'h0F);
        line_send(0, 8'h55, 8, T9600, 0, 0, 1); #(T9600);
        expect_reg("a fifth overruns", SRA, 8'h1F);
        expect_reg("FIFO 1", RHA, 8'h81); expect_reg("FIFO 2", RHA, 8'h7E);
        expect_reg("FIFO 3", RHA, 8'h33); expect_reg("the last one waiting", RHA, 8'h55);
        expect_reg("FIFO empty, overrun stays", SRA, 8'h1C);
        write(CRA, 8'h40); expect_reg("error reset", SRA, 8'h0C);

        // Formats: 7E1, 7O2, 5N1, forced parity; the frame on the wire.
        setup(0, 8'h02, 8'h07, 8'hCC);                     // 7 bits, even, 38400
        fork write(RHA, 8'hD7); line_get(0, 8, T38K, c); join
        check("7E1 sent", c, {1'b1, 7'h57});
        line_send(0, 8'h57, 7, T38K, 1, 1, 1); line_send(0, 8'h57, 7, T38K, 1, 0, 1);
        #(T38K);
        expect_reg("7E1 good", SRA, 8'h0D); expect_reg("7E1 data", RHA, 8'h57);
        expect_reg("7E1 parity error", SRA, 8'h2D); expect_reg("... data", RHA, 8'h57);
        setup(0, 8'h06, 8'h0F, 8'hCC);                     // 7 bits, odd, 2 stop bits
        fork
            begin write(RHA, 8'h57); poll("TxRDYA", SRA, 8'h04); write(RHA, 8'h01); end
            begin @(negedge txd_a); t0 = $realtime; #(T38K * 9.5) @(negedge txd_a);
                  t1 = $realtime; end
        join
        near("7O2 character time", (t1 - t0) / T38K, 11.0);
        #(T38K * 12);
        setup(0, 8'h10, 8'h00, 8'hCC);                     // 5 bits, 1.063 stop bits
        fork write(RHA, 8'hF5); line_get(0, 5, T38K, c); join
        check("5N1 sent", c, 8'h15);
        line_send(0, 8'h0A, 5, T38K, 0, 0, 1); #(T38K);
        expect_reg("5N1 received", RHA, 8'h0A);
        setup(0, 8'h0F, 8'h07, 8'hCC);                     // 8 bits, parity forced to 1
        fork write(RHA, 8'h00); line_get(0, 9, T38K, c); join
        check("forced parity", c, 10'h100);

        // Framing error, then a break.
        setup(0, 8'h13, 8'h07, 8'hCC);
        line_send(0, 8'h42, 8, T38K, 0, 0, 0); #(T38K * 12);
        expect_reg("framing error", SRA, 8'h4D); expect_reg("... data", RHA, 8'h42);
        write(CRA, 8'h2A); write(CRA, 8'h50); write(CRA, 8'h05);
        rxd_a = 1'b0; #(T38K * 30);
        expect_reg("break", SRA, 8'hCD); expect_reg("break data", RHA, 8'h00);
        expect_reg("one character for it", SRA, 8'h0C);
        read(ISR, b); check("break began", b & 8'h04, 8'h04);
        write(CRA, 8'h50); read(ISR, b); check("break interrupt reset", b & 8'h04, 0);
        rxd_a = 1'b1; #(T38K * 2);
        read(ISR, b); check("break ended", b & 8'h04, 8'h04);
        write(CRA, 8'h50);
        line_send(0, 8'h99, 8, T38K, 0, 0, 1); #(T38K);
        expect_reg("good after a break", RHA, 8'h99);

        // Block error mode keeps the error until it is reset.
        setup(0, 8'h33, 8'h07, 8'hCC);
        line_send(0, 8'h42, 8, T38K, 0, 0, 0); #(T38K * 2);
        line_send(0, 8'h43, 8, T38K, 0, 0, 1); #(T38K);
        read(RHA, b); expect_reg("block mode", SRA, 8'h4D); read(RHA, b);
        expect_reg("block mode, empty", SRA, 8'h4C);
        write(CRA, 8'h40); expect_reg("block mode, reset", SRA, 8'h0C);

        // Sending a break.
        write(CRA, 8'h60); #(T38K * 20) check("break sent", txd_a, 0);
        write(CRA, 8'h70); #(T38K * 2)  check("break stopped", txd_a, 1);

        // Local loopback: all bytes, receiver not enabled, pin marking, line ignored.
        setup(0, 8'h13, 8'h87, 8'hBB); write(CRA, 8'h0A); write(CRA, 8'h04);
        write(SRA, 8'hCC); rxd_a = 1'b0;
        begin
            automatic int bad = 0, low = 0;
            fork : LOOP
                begin
                    for (int i = 0; i < 256; i++) begin
                        do read(SRA, b); while (!b[2]);
                        write(RHA, i[7:0]);
                        do read(SRA, b); while (!b[0]);
                        read(RHA, b);
                        if (b !== i[7:0]) bad++;
                    end
                end
                forever begin @(negedge clk); if (!txd_a) low++; end
                begin #(100_000_000) bad = 999; end
            join_any
            disable LOOP;
            check("loopback, 256 bytes wrong", bad, 0);
            check("loopback, pin low", low, 0);
        end
        rxd_a = 1'b1;

        // Automatic echo and remote loopback.
        setup(1, 8'h13, 8'h47, 8'hCC);
        fork line_send(1, 8'h5A, 8, T38K, 0, 0, 1); line_get(1, 8, T38K, c); join
        check("echo on the pin", c, 8'h5A); expect_reg("echo status", SRB, 8'h01);
        expect_reg("echo to the CPU", RHB, 8'h5A);
        setup(1, 8'h13, 8'hC7, 8'hCC);
        fork line_send(1, 8'hA7, 8, T38K, 0, 0, 1); line_get(1, 8, T38K, c); join
        check("remote loopback on the pin", c, 8'hA7);
        #(T38K) expect_reg("remote loopback, no CPU data", SRB, 8'h00);

        // Disabling the transmitter lets it finish; TxRTS then drops RTS.
        setup(1, 8'h13, 8'h27, 8'hCC); write(START, 8'h02); check("RTSB low", op[1], 0);
        fork
            begin write(RHB, 8'h12); poll("TxRDYB", SRB, 8'h04); write(RHB, 8'h34);
                  write(CRB, 8'h08); expect_reg("disabled status", SRB, 8'h00); end
            begin line_get(1, 8, T38K, c); check("finishes", c, 8'h12);
                  line_get(1, 8, T38K, c); check("... and the next", c, 8'h34);
                  check("RTSB still low", op[1], 0); end
        join
        #(T38K * 2) check("RTSB dropped by itself", op[1], 1);
        write(RHB, 8'h56); #(T38K * 3) check("disabled sends nothing", txd_b, 1);

        // CTS holds the transmitter.
        setup(1, 8'h13, 8'h17, 8'hCC); ip[1] = 1'b1; #1000;
        write(RHB, 8'h77); #(T38K * 5) check("CTS high holds", txd_b, 1);
        fork ip[1] = 1'b0; line_get(1, 8, T38K, c); join
        check("CTS low sends", c, 8'h77);

        // RxRTS: high from the start bit after the FIFO filled... until there is room.
        setup(1, 8'h93, 8'h07, 8'hCC); write(START, 8'h02);
        for (int i = 0; i < 3; i++) line_send(1, i[7:0], 8, T38K, 0, 0, 1);
        check("RTSB low, FIFO full", op[1], 0);
        fork line_send(1, 8'h03, 8, T38K, 0, 0, 1); #(T38K * 2) check("RTSB high", op[1], 1); join
        read(RHB, b); #200 check("RTSB low with room", op[1], 0);
        write(STOP, 8'h02);

        // Multidrop: a disabled receiver takes only address characters.
        setup(1, 8'h1F, 8'h07, 8'hCC); write(CRB, 8'h02);
        line_send(1, 8'h11, 8, T38K, 1, 0, 1); #(T38K);
        expect_reg("data character ignored", SRB, 8'h0C);
        line_send(1, 8'h22, 8, T38K, 1, 1, 1); #(T38K);
        expect_reg("address character taken", SRB, 8'h2D);
        expect_reg("... data", RHB, 8'h22);

        // Interrupts and the output port's copies of them.
        write(CRA, 8'h2A); write(CRA, 8'h3A); write(CRB, 8'h2A); write(CRB, 8'h3A);
        write(CRA, 8'h50); write(CRB, 8'h50);
        write(ISR, 8'h20); check("no interrupt yet", irq_n, 1);
        setup(1, 8'h13, 8'h07, 8'hCC); check("TxRDY is masked", irq_n, 1);
        write(IPR, 8'hA0);
        line_send(1, 8'h22, 8, T38K, 0, 0, 1); #(T38K);
        check("receive interrupt", {irq_n, op[7], op[5]}, 3'b000);
        read(RHB, b); check("... cleared by the read", {irq_n, op[5]}, 2'b11);
        write(ISR, 8'h10); check("transmit interrupt", irq_n, 0);
        write(ISR, 8'h20); write(CRB, 8'h10); write(MRB, 8'h53);
        line_send(1, 8'h01, 8, T38K, 0, 0, 1); line_send(1, 8'h02, 8, T38K, 0, 0, 1);
        #(T38K) check("MR1[6]: not until full", irq_n, 1);
        line_send(1, 8'h03, 8, T38K, 0, 0, 1); #(T38K) check("... full", irq_n, 0);
        write(ISR, 8'h00); write(IPR, 8'h00); write(CRB, 8'h2A);

        // Output port bits; input port changes, with a glitch.
        write(START, 8'hA5); check("OPR set", op, 8'h5A);
        write(STOP, 8'h21); check("OPR reset", op, 8'h7B); write(STOP, 8'hFF);
        read(ACR, b);                                      // Forget the CTS test's changes
        ip = 7'h55; #100_000 expect_reg("input port", IPR, 8'hD5);
        expect_reg("IPCR", ACR, 8'h55); expect_reg("IPCR, read once", ACR, 8'h05);
        ip[3] = 1'b1; #15_000 ip[3] = 1'b0; #100_000 expect_reg("glitch ignored", ACR, 8'h05);
        write(ACR, 8'h02); write(ISR, 8'h80);
        ip[0] = 1'b0; #100_000 check("IP0 change not enabled", irq_n, 1);
        ip[1] = 1'b1; #100_000 check("IP1 change interrupt", irq_n, 0);
        read(ACR, b); check("... cleared by the read", irq_n, 1);
        write(ISR, 8'h00); ip = 7'h00;

        // Timer mode: 3.6864 MHz / (2 x 192) = 9600 Hz on OP3, ISR[3] once a cycle.
        write(ACR, 8'h60); write(CTU, 8'h00); write(CTL, 8'hC0); write(IPR, 8'h04);
        read(START, b); @(posedge op[3]); t0 = $realtime;
        repeat (8) @(posedge op[3]);
        near("timer wave", ($realtime - t0) / 8.0, T9600);
        read(STOP, b); read(ISR, b); check("stop clears ready", b & 8'h08, 0);
        @(negedge op[3]); #200 read(ISR, b); check("not at the half cycle", b & 8'h08, 0);
        @(posedge op[3]); #200 read(ISR, b); check("timer runs on, ready", b & 8'h08, 8'h08);

        // Counter mode: X1 / 16, 100 counts = 434 us.
        write(ACR, 8'h30); write(CTU, 8'h00); write(CTL, 8'd100); read(STOP, b);
        read(START, b); t0 = $realtime; check("counter output high", op[3], 1);
        @(negedge op[3]); near("counter time", ($realtime - t0) / 1000.0, 434.03);
        #10_000 read(ISR, b); check("counter ready", b & 8'h08, 8'h08);
        read(CTU, b); check("counts on past 0", b, 8'hFF);
        read(STOP, b); #100 check("stop returns the output", op[3], 1);
        read(CTL, b); #50_000 expect_reg("stopped", CTL, b);

        // The counter/timer as baud clock, with the 4D/70's OP3 to IP5 and IP6:
        // 3.6864 MHz / (2 x 6) = 16 x 19200.
        write(ACR, 8'h60); write(CTU, 8'h00); write(CTL, 8'd6); read(START, b);
        sgi_loop = 1'b1;
        setup(1, 8'h13, 8'h07, 8'hEE);
        fork write(RHB, 8'h6B); line_get(1, 8, T19K, c); join
        check("19200 through IP5", c, 8'h6B);
        line_send(1, 8'hD2, 8, T19K, 0, 0, 1); #(T19K);
        expect_reg("19200 through IP6", RHB, 8'hD2);
        write(CTL, 8'd192); #(T9600);                      // 1x: OP3 is the bit clock
        setup(1, 8'h13, 8'h07, 8'hFF); wire_b = 1'b1;
        write(RHB, 8'h95); poll("1x clock receives", SRB, 8'h01);
        expect_reg("1x data", RHB, 8'h95);
        wire_b = 1'b0; sgi_loop = 1'b0;

        // The 4D/70 console: DUART 1 channel A, 9600 baud 8N1, polled.
        write(ACR, 8'h80); setup(0, 8'h13, 8'h07, 8'hBB); write(START, 8'h11);
        check("RTS and DTR", {op[4], op[0]}, 2'b00);
        fork
            for (int i = 0; i < TEXT.len(); i++) begin
                do read(SRA, b); while (!b[2]);
                write(RHA, TEXT[i]);
            end
            for (int i = 0; i < TEXT.len(); i++) begin
                line_get(0, 8, T9600, c);
                check("console character", c, TEXT[i]);
            end
        join

        // Each rate of both sets, by the length of a start bit.
        begin
            automatic real rates [26] = '{50, 110, 134.5, 200, 300, 600, 1200, 1050, 2400,
                4800, 7200, 9600, 38400, 75, 110, 134.5, 150, 300, 600, 1200, 2000, 2400,
                4800, 1800, 9600, 19200};
            for (int i = 0; i < 26; i++) begin
                automatic logic [3:0] sel = 4'(i % 13);
                write(ACR, (i < 13) ? 8'h00 : 8'h80);
                setup(0, 8'h13, 8'h07, {sel, sel});
                write(RHA, 8'hFF);
                @(negedge txd_a) t0 = $realtime;
                @(posedge txd_a) near($sformatf("rate %0f", rates[i]),
                                      1.0e9 / ($realtime - t0), rates[i]);
            end
        end

        $display("[scn2681_tb] pass=%0d fail=%0d", pass_count, fail_count);
        if (fail_count == 0) $display("[scn2681_tb] SIMULATION PASS");
        else                 $fatal(1, "[scn2681_tb] SIMULATION FAIL");
        $finish;
    end

    initial begin
        #(2.0e9) $fatal(1, "[scn2681_tb] SIMULATION FAIL: timeout");
    end

endmodule : scn2681_tb
`default_nettype wire
