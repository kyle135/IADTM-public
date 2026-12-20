//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_sci_tb.sv
//  Module:      s32x_sci_tb
//  Description:
//      hit_sh2_sci against HM section 13, with two SCIs wired as the 32X wires its SH-2s
//      (A's TxD to B's RxD and back, SCK shared). The bench decodes TxD itself at the
//      bit times HM 13.2.8 gives, and drives RxD itself for the receiver's errors:
//        RESET   initial values (table 13.2)
//        FMT     the 12 asynchronous formats at three bit rates: A's TxD decoded by the
//                bench, received by B; the bit period from BRR and CKS
//        RXERR   parity, framing (stop bit 0) and overrun errors, alone and together
//                (table 13.14); receiving stops while one is set
//        MP      multiprocessor format: MPIE drops frames until one has MPB = 1
//        SYNC    clocked synchronous: A's internal clock, B external, both ways at once;
//                SCK's period; continuous frames; TEND; SCK high when idle
//        RXONLY  receiving alone on the internal clock: SCK runs until ORER sets
//        EXT     asynchronous: A's bit rate clock output (CKE0 = 1); B on a 16x clock
//                from the bench (CKE1 = 1)
//        FLAGS   a flag clears only after it was read as 1; TEND and MPB ignore writes;
//                DMAC accesses clear TDRE and RDRF; TXI, RXI, ERI and TEI
//      i_ce comes on CE_ON of every CE_OF clocks.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module s32x_sci_tb;
    parameter int CE_OF = 3;                    // i_ce on 1 of every CE_OF clocks
    logic clk = 1'b0, rst_n = 1'b0, ce;
    always #5 clk = !clk;
    int   cnt = 0;
    always @(posedge clk) cnt <= (cnt == CE_OF - 1) ? 0 : cnt + 1;
    assign ce = (cnt == 0);
    longint phi = 0;                            // SH-2 clocks so far
    always @(posedge clk) if (ce) phi <= phi + 1;

    // Two SCIs
    logic        req [2], we [2], dma [2];
    logic [8:0]  adr [2];
    logic [3:0]  be  [2];
    logic [31:0] wdat [2], rdat [2];
    logic        txd [2], sck_o [2], sck_oe [2], eri [2], rxi [2], txi [2], tei [2];
    logic        b_rxd_bench, use_bench_rxd;     // the bench drives B's RxD
    logic        bench_sck, use_bench_sck;       // the bench drives SCK
    wire         sck = use_bench_sck ? bench_sck :
                       (sck_oe[0] && sck_oe[1]) ? (sck_o[0] & sck_o[1]) :
                       sck_oe[0] ? sck_o[0] : sck_oe[1] ? sck_o[1] : 1'b1;
    wire         rxd_b = use_bench_rxd ? b_rxd_bench : txd[0];

    for (genvar k = 0; k < 2; k++) begin : g_sci
        hit_sh2_sci u (
            .i_clk ( clk ), .i_ce ( ce ), .i_rst_n ( rst_n ),
            .i_pb_req ( req[k] ), .i_pb_adr ( adr[k] ), .i_pb_we ( we[k] ), .i_pb_be ( be[k] ),
            .i_pb_wdat ( wdat[k] ), .i_pb_dma ( dma[k] ), .o_pb_rdat ( rdat[k] ),
            .i_rxd ( k == 0 ? txd[1] : rxd_b ), .i_sck ( sck ),
            .o_txd ( txd[k] ), .o_sck ( sck_o[k] ), .o_sck_oe ( sck_oe[k] ),
            .o_eri ( eri[k] ), .o_rxi ( rxi[k] ), .o_txi ( txi[k] ), .o_tei ( tei[k] ));
    end

    localparam int SMR = 0, BRR = 1, SCR = 2, TDR = 3, SSR = 4, RDR = 5;
    int errors = 0;
    task automatic fail(string s);
        $display("FAIL: %s (SH-2 clock %0d)", s, phi);
        errors++;
        if (errors > 20) $fatal(1, "too many failures");
    endtask

    task automatic tick(int n = 1);
        repeat (n) @(posedge clk iff ce);
    endtask

    // One byte access in an i_ce cycle (ce is high for the cycle that ends at the edge);
    // one task at a time per SCI
    semaphore sem [2];
    initial begin sem[0] = new(1); sem[1] = new(1); end
    task automatic acc(int k, int a, bit w, logic [7:0] d, output logic [7:0] q, input bit is_dma = 0);
        sem[k].get(1);
        @(negedge clk);
        while (cnt != 0) @(negedge clk);
        req[k] = 1; we[k] = w; dma[k] = is_dma; adr[k] = 9'(a);
        be[k] = 4'b1000 >> (a % 4); wdat[k] = {4{d}};
        #1 q = 8'(rdat[k] >> (8 * (3 - a % 4)));
        @(negedge clk);
        req[k] = 0; we[k] = 0; dma[k] = 0;
        sem[k].put(1);
    endtask
    task automatic wr(int k, int a, logic [7:0] d, bit is_dma = 0);
        logic [7:0] q; acc(k, a, 1, d, q, is_dma);
    endtask
    task automatic rd(int k, int a, output logic [7:0] q, input bit is_dma = 0);
        acc(k, a, 0, 8'h00, q, is_dma);
    endtask
    task automatic expect8(string what, logic [7:0] got, logic [7:0] want);
        if (got !== want) fail($sformatf("%s: %02h, expected %02h", what, got, want));
    endtask
    // Clear SSR flags the way software does: read, then write 0 in those bits
    task automatic clear_flags(int k, logic [7:0] mask);
        logic [7:0] s;
        rd(k, SSR, s);
        wr(k, SSR, s & ~mask);
    endtask
    task automatic wait_flag(int k, int bitn, bit val, int limit, string what);
        logic [7:0] s;
        for (int i = 0; ; i++) begin
            rd(k, SSR, s);
            if (s[bitn] === val) break;
            if (i > limit) begin fail($sformatf("%s: SSR bit %0d never %0d", what, bitn, val)); break; end
            tick(4);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The bench's own decoder of A's TxD (asynchronous): bit period in SH-2 clocks
    //-----------------------------------------------------------------------------------
    task automatic decode_async(input int period, input int nd, input bit par, input bit two,
                                output logic [7:0] data, output bit pbit, output bit stop_ok,
                                output longint start_at);
        while (txd[0] !== 1'b0) tick();
        start_at = phi;
        tick(period / 2);
        if (txd[0] !== 1'b0) fail("decoder: start bit not low at its middle");
        data = 0;
        for (int i = 0; i < nd; i++) begin tick(period); data[i] = txd[0]; end
        pbit = 0;
        if (par) begin tick(period); pbit = txd[0]; end
        tick(period); stop_ok = txd[0];
        if (two) begin tick(period); stop_ok &= txd[0]; end
    endtask

    // The bench drives B's RxD: one asynchronous frame
    task automatic drive_async(int period, int nd, logic [7:0] d, bit par_en, bit pbit, bit stop);
        b_rxd_bench = 0; tick(period);
        for (int i = 0; i < nd; i++) begin b_rxd_bench = d[i]; tick(period); end
        if (par_en) begin b_rxd_bench = pbit; tick(period); end
        b_rxd_bench = stop; tick(period);
        b_rxd_bench = 1; tick(period);
    endtask

    function automatic int async_period(int n, int brr);
        return 256 * (1 << (2 * n)) / 2 * (brr + 1);      // 256 x 2^(2n-1) x (N + 1)
    endfunction
    function automatic int sync_period(int n, int brr);
        return 32 * (1 << (2 * n)) / 2 * (brr + 1);
    endfunction

    // Set both SCIs up (HM figure 13.4/13.16): TE = RE = 0, SMR, BRR, SCR, a bit's wait, TE/RE
    task automatic setup(int k, logic [7:0] smr, logic [7:0] brr, logic [7:0] scr_clk, logic [7:0] scr_on);
        wr(k, SCR, 8'h00);
        wr(k, SMR, smr);
        wr(k, BRR, brr);
        wr(k, SCR, scr_clk);
        tick(sync_period(smr[1:0], brr) * 9);
        wr(k, SCR, scr_clk | scr_on);
    endtask

    // Send one byte from A: wait for TDRE, write TDR, clear TDRE
    task automatic send(int k, logic [7:0] d);
        wait_flag(k, 7, 1, 100000, "send");
        wr(k, TDR, d);
        clear_flags(k, 8'h80);
    endtask
    task automatic recv(int k, output logic [7:0] d, input int limit = 200000);
        wait_flag(k, 6, 1, limit, "recv");
        rd(k, RDR, d);
        clear_flags(k, 8'h40);
    endtask

    //-----------------------------------------------------------------------------------
    // Tests
    //-----------------------------------------------------------------------------------
    initial begin
        logic [7:0] q, d, got;
        bit pbit, stop_ok;
        longint t0, t1;
        for (int k = 0; k < 2; k++) begin req[k] = 0; we[k] = 0; dma[k] = 0; adr[k] = 0; be[k] = 0; wdat[k] = 0; end
        use_bench_rxd = 0; b_rxd_bench = 1; use_bench_sck = 0; bench_sck = 1;
        repeat (10) @(posedge clk);
        rst_n = 1;
        tick(4);

        //----------------------------------------------------------------------- RESET
        rd(0, SMR, q); expect8("RESET SMR", q, 8'h00);
        rd(0, BRR, q); expect8("RESET BRR", q, 8'hFF);
        rd(0, SCR, q); expect8("RESET SCR", q, 8'h00);
        rd(0, TDR, q); expect8("RESET TDR", q, 8'hFF);
        rd(0, SSR, q); expect8("RESET SSR", q, 8'h84);
        rd(0, RDR, q); expect8("RESET RDR", q, 8'h00);
        if (txd[0] !== 1'b1 || sck_oe[0] !== 1'b0) fail("RESET pins");

        //----------------------------------------------------------------------- FMT
        // SMR bits: CHR 6, PE 5, O/E 4, STOP 3, MP 2
        for (int rate = 0; rate < 3; rate++) begin
            int n, brr, per;
            n   = (rate == 2) ? 1 : 0;
            brr = (rate == 0) ? 0 : (rate == 1) ? 3 : 1;
            per = async_period(n, brr);
            for (int f = 0; f < 16; f++) begin
                logic [7:0] smr;
                bit chr, pe, oe, two, mp;
                int nd;
                chr = f[0]; pe = f[1]; oe = f[2]; two = f[3]; mp = 0;
                if (!pe && oe) begin mp = 1; end        // the four MP formats in place of O/E without parity
                smr = {1'b0, chr, pe && !mp, oe && !mp, two, mp, 2'(n)};
                nd = chr ? 7 : 8;
                setup(0, smr, 8'(brr), 8'h00, 8'h20);
                setup(1, smr, 8'(brr), 8'h00, 8'h10);
                for (int j = 0; j < 3; j++) begin
                    logic [7:0] tx, want;
                    tx = 8'($urandom);
                    if (mp) wr(0, SSR, {7'h7C, j[0]});    // MPBT; 1s keep the flags (only 0 clears)
                    fork
                        send(0, tx);
                        decode_async(per, nd, pe || mp, two, d, pbit, stop_ok, t0);
                    join
                    want = chr ? {1'b0, tx[6:0]} : tx;
                    if (d !== want) fail($sformatf("FMT %0d/%0d: decoded %02h, sent %02h", rate, f, d, want));
                    if (!stop_ok) fail($sformatf("FMT %0d/%0d: stop bit", rate, f));
                    if (pe && !mp && pbit !== (oe ^ (^want))) fail($sformatf("FMT %0d/%0d: parity bit", rate, f));
                    if (mp && pbit !== j[0]) fail($sformatf("FMT %0d/%0d: MP bit", rate, f));
                    recv(1, got);
                    if (got !== want) fail($sformatf("FMT %0d/%0d: B received %02h, sent %02h", rate, f, got, want));
                    if (mp) begin rd(1, SSR, q); if (q[1] !== j[0]) fail("FMT: MPB"); end
                end
                // the period: two frames back to back, start bit to start bit
                fork
                    begin send(0, 8'h55); send(0, 8'h55); end
                    begin
                        decode_async(per, nd, pe || mp, two, d, pbit, stop_ok, t0);
                        decode_async(per, nd, pe || mp, two, d, pbit, stop_ok, t1);
                    end
                    begin recv(1, got); recv(1, got); end
                join
                if (t1 - t0 != longint'(per * (1 + nd + (pe || mp) + 1 + two)))
                    fail($sformatf("FMT %0d/%0d: frame %0d clocks, expected %0d", rate, f, t1 - t0,
                                   per * (1 + nd + (pe || mp) + 1 + two)));
                wait_flag(0, 2, 1, 100000, "FMT TEND");
            end
        end
        $display("[s32x_sci_tb] FMT: 16 formats x 3 bit rates, decoded and received");

        //----------------------------------------------------------------------- RXERR
        begin
            int per;
            per = async_period(0, 1);
            use_bench_rxd = 1;
            setup(1, 8'h20, 8'h01, 8'h00, 8'h10);               // 8 bits, even parity
            drive_async(per, 8, 8'hA5, 1, 1, 1);                // parity of A5 is 0: 1 is wrong
            rd(1, SSR, q);
            if (q[3] !== 1 || q[6] !== 0) fail($sformatf("RXERR parity: SSR %02h", q));
            rd(1, RDR, q); expect8("RXERR parity RDR", q, 8'hA5);
            drive_async(per, 8, 8'h11, 1, 0, 1);                // a good frame, ignored while PER is set
            rd(1, RDR, q); expect8("RXERR receiver stopped", q, 8'hA5);
            clear_flags(1, 8'h08);
            drive_async(per, 8, 8'h3C, 1, 0, 0);                // stop bit 0
            rd(1, SSR, q);
            if (q[4] !== 1 || q[6] !== 0) fail($sformatf("RXERR framing: SSR %02h", q));
            rd(1, RDR, q); expect8("RXERR framing RDR", q, 8'h3C);
            clear_flags(1, 8'h10);
            drive_async(per, 8, 8'h01, 1, 1, 1);                // good
            drive_async(per, 8, 8'h02, 1, 1, 0);                // overrun and framing (parity right)
            rd(1, SSR, q);
            if (q[6] !== 1 || q[5] !== 1 || q[4] !== 1 || q[3] !== 0) fail($sformatf("RXERR overrun+framing: SSR %02h", q));
            rd(1, RDR, q); expect8("RXERR overrun keeps RDR", q, 8'h01);
            clear_flags(1, 8'h70);
            drive_async(per, 8, 8'h77, 1, 0, 1);
            recv(1, q); expect8("RXERR after clearing", q, 8'h77);
            // ERI and RXI
            wr(1, SCR, 8'h50);
            drive_async(per, 8, 8'h77, 1, 1, 1);
            if (!eri[1] || rxi[1]) fail("RXERR: ERI without RXI");
            clear_flags(1, 8'h08);
            if (eri[1]) fail("RXERR: ERI after clearing");
            drive_async(per, 8, 8'h76, 1, 1, 1);
            if (!rxi[1] || eri[1]) fail("RXERR: RXI");
            recv(1, q);
            if (rxi[1]) fail("RXERR: RXI after reading");
            use_bench_rxd = 0;
        end
        $display("[s32x_sci_tb] RXERR: parity, framing, overrun, ERI, RXI");

        //----------------------------------------------------------------------- MP
        begin
            int per;
            per = async_period(0, 1);
            use_bench_rxd = 1;
            setup(1, 8'h04, 8'h01, 8'h00, 8'h18);               // MP format, RE, MPIE
            drive_async(per, 8, 8'h10, 1, 0, 1);                // MPB 0: dropped
            rd(1, SSR, q); if (q[6] !== 0) fail("MP: a frame with MPB 0 was taken");
            drive_async(per, 8, 8'h20, 1, 1, 1);                // MPB 1: taken, MPIE cleared
            rd(1, SSR, q); if (q[6] !== 1 || q[1] !== 1) fail($sformatf("MP: SSR %02h", q));
            rd(1, SCR, q); if (q[3] !== 0) fail("MP: MPIE not cleared");
            recv(1, q); expect8("MP data", q, 8'h20);
            drive_async(per, 8, 8'h30, 1, 0, 1);                // now taken
            recv(1, q); expect8("MP after MPIE", q, 8'h30);
            rd(1, SSR, q); if (q[1] !== 0) fail("MP: MPB");
            use_bench_rxd = 0;
        end
        $display("[s32x_sci_tb] MP: MPIE drops frames until MPB = 1");

        //----------------------------------------------------------------------- SYNC
        for (int rate = 0; rate < 2; rate++) begin
            int n, brr, per;
            logic [7:0] a_tx [6], b_tx [6], a_rx [6], b_rx [6];
            n = rate; brr = rate ? 0 : 2;
            per = sync_period(n, brr);
            setup(1, 8'h80, 8'h00, 8'h02, 8'h30);               // B: external clock
            setup(0, 8'h80 | 8'(n), 8'(brr), 8'h00, 8'h30);     // A: internal clock
            if (!sck_oe[0] || sck_oe[1] || sck !== 1'b1) fail("SYNC: SCK idle");
            for (int i = 0; i < 6; i++) begin a_tx[i] = 8'($urandom); b_tx[i] = 8'($urandom); end
            // B must have its byte ready before A's clock starts
            wr(1, TDR, b_tx[0]); clear_flags(1, 8'h80);
            fork
                for (int i = 0; i < 6; i++) send(0, a_tx[i]);
                for (int i = 1; i < 6; i++) send(1, b_tx[i]);
                for (int i = 0; i < 6; i++) recv(1, b_rx[i]);
                for (int i = 0; i < 6; i++) recv(0, a_rx[i]);
                begin                                       // SCK's period while it runs
                    longint f0, f1;
                    @(negedge sck); f0 = phi; @(negedge sck); f1 = phi;
                    if (f1 - f0 != longint'(per)) fail($sformatf("SYNC %0d: SCK period %0d, expected %0d", rate, f1 - f0, per));
                end
            join
            for (int i = 0; i < 6; i++) begin
                if (b_rx[i] !== a_tx[i]) fail($sformatf("SYNC %0d: B got %02h, A sent %02h", rate, b_rx[i], a_tx[i]));
                if (a_rx[i] !== b_tx[i]) fail($sformatf("SYNC %0d: A got %02h, B sent %02h", rate, a_rx[i], b_tx[i]));
            end
            wait_flag(0, 2, 1, 100000, "SYNC TEND");
            tick(per * 2);
            if (sck !== 1'b1) fail("SYNC: SCK not high after the last frame");
            wr(0, SCR, 8'h00); wr(1, SCR, 8'h00);
        end
        $display("[s32x_sci_tb] SYNC: both ways at once, A's clock, continuous frames");

        //----------------------------------------------------------------------- RXONLY
        begin
            int per, falls;
            per = sync_period(0, 3);
            setup(1, 8'h80, 8'h03, 8'h00, 8'h10);               // B receives alone, its own clock
            falls = 0;
            fork
                begin
                    wait_flag(1, 5, 1, 100000, "RXONLY ORER");
                end
                begin
                    repeat (40) begin @(negedge sck); falls++; end
                end
            join_any
            disable fork;
            if (falls < 16) fail($sformatf("RXONLY: only %0d SCK cycles before ORER", falls));
            rd(1, SSR, q); if (q[5] !== 1 || q[6] !== 1) fail($sformatf("RXONLY: SSR %02h", q));
            rd(1, RDR, q); expect8("RXONLY: first byte (A's TxD high)", q, 8'hFF);
            tick(per * 4);
            begin
                fork
                    begin @(negedge sck); fail("RXONLY: SCK runs after ORER"); end
                    tick(per * 8);
                join_any
                disable fork;
            end
            wr(1, SCR, 8'h00);
            clear_flags(1, 8'h60);
        end
        $display("[s32x_sci_tb] RXONLY: the internal clock runs until ORER");

        //----------------------------------------------------------------------- EXT
        begin
            int per;
            // A: async with its bit rate clock out (CKE0); B: async on a 16x bench clock that
            // matches A's bit rate
            per = async_period(0, 1);
            setup(0, 8'h00, 8'h01, 8'h01, 8'h20);
            if (!sck_oe[0]) fail("EXT: CKE0 does not drive SCK");
            begin
                longint f0, f1;
                @(negedge sck); f0 = phi; @(negedge sck); f1 = phi;
                if (f1 - f0 != longint'(per)) fail($sformatf("EXT: CKE0 clock period %0d, expected %0d", f1 - f0, per));
            end
            wr(0, SCR, 8'h00);
            use_bench_sck = 1;
            setup(1, 8'h00, 8'hFF, 8'h02, 8'h10);
            setup(0, 8'h00, 8'h01, 8'h00, 8'h20);
            fork
                begin : clk16
                    forever begin bench_sck = 0; tick(per / 32); bench_sck = 1; tick(per / 32); end
                end
                begin
                    send(0, 8'hC3);
                    recv(1, q);
                    expect8("EXT: B on an external 16x clock", q, 8'hC3);
                end
            join_any
            disable fork;
            use_bench_sck = 0; bench_sck = 1;
            wr(0, SCR, 8'h00); wr(1, SCR, 8'h00);
        end
        $display("[s32x_sci_tb] EXT: the asynchronous clock output and an external 16x clock");

        //----------------------------------------------------------------------- FLAGS
        begin
            setup(0, 8'h00, 8'h01, 8'h00, 8'h00);
            rd(0, SSR, q); expect8("FLAGS: SSR with TE = 0", q, 8'h84);
            wr(0, SSR, 8'h00);                                  // not read as 1 since the last write
            rd(0, SSR, q); expect8("FLAGS: a write without a read clears nothing", q, 8'h84);
            wr(0, SCR, 8'h20);                                  // TE
            rd(0, SSR, q); wr(0, SSR, 8'h7F);                   // TDRE read as 1, written 0: TDR goes out
            wait_flag(0, 7, 1, 100000, "FLAGS: TDRE back");
            wait_flag(0, 2, 1, 100000, "FLAGS: TEND");
            wr(0, SSR, 8'h83);                                  // TEND, MPB: read only; MPBT 1
            rd(0, SSR, q); if (q[2] !== 1 || q[1] !== 0 || q[0] !== 1) fail($sformatf("FLAGS: SSR %02h", q));
            // TXI and TEI
            wr(0, SCR, 8'hA4);                                  // TIE TE TEIE
            if (!txi[0] || !tei[0]) fail("FLAGS: TXI, TEI");
            // a DMAC write to TDR clears TDRE and TEND
            wr(0, TDR, 8'h5A, 1);
            if (txi[0] || tei[0]) fail("FLAGS: the DMAC's write did not clear TDRE and TEND");
            wait_flag(0, 7, 1, 100000, "FLAGS: TDRE after the DMAC's byte");
            if (!txi[0]) fail("FLAGS: TXI after the load");
            wait_flag(0, 2, 1, 100000, "FLAGS: TEND after the DMAC's byte");
            // a DMAC read of RDR clears RDRF
            setup(1, 8'h00, 8'h01, 8'h00, 8'h50);
            send(0, 8'h99);
            wait_flag(1, 6, 1, 100000, "FLAGS: RDRF");
            wr(1, SSR, 8'hFF);                                  // forgets the read (1s clear nothing)
            wr(1, SSR, 8'h00);                                  // 0 without a read: RDRF stays
            rd(1, SSR, q); if (q[6] !== 1) fail("FLAGS: RDRF cleared without being read as 1");
            rd(1, RDR, q, 1);
            expect8("FLAGS: the DMAC's read", q, 8'h99);
            rd(1, SSR, q); if (q[6] !== 0 || rxi[1]) fail("FLAGS: the DMAC's read did not clear RDRF");
            // TE = 0 sets TDRE and TEND
            wr(0, SCR, 8'h00);
            rd(0, SSR, q); if (q[7] !== 1 || q[2] !== 1) fail("FLAGS: TE = 0");
        end
        $display("[s32x_sci_tb] FLAGS: read-then-clear, read-only bits, the DMAC, interrupts");

        if (errors != 0) $fatal(1, "[s32x_sci_tb] %0d failures", errors);
        $display("[s32x_sci_tb] PASS");
        $finish;
    end

    initial begin
        #2s $fatal(1, "[s32x_sci_tb] timeout");
    end
endmodule
`default_nettype wire
