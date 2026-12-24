//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
//
// Module Name:     r3000_caches_tb
// Description:     Random test of r3000_caches against a model of both caches and memory:
//                  isolated, cached and uncached loads and stores of every size, fetches,
//                  line port lookups, SwC, PZ and parity errors, and bus errors, with random
//                  wait states. Every read's data, HRESP, SR.CM and parity report is checked,
//                  and memory at the end. In half of the epochs the two ports run at once, on
//                  different words. +SEED=n, +EPOCHS=n (make verilator_r3000_caches_check).
//                  R2000 = 1: partial stores invalidate. ISOLATE_UNCACHED = 0: isolation leaves
//                  uncached loads and stores alone.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module r3000_caches_tb
#(  parameter bit R2000 = 1'b0,
    parameter bit ISOLATE_UNCACHED = 1'b1);
    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic iso = 0, swap = 0, pz = 0, cm_we, cm, perr;
    logic lreq = 0, lhit; logic [31:0] laddr = 0; logic [127:0] ldata;
    logic fsel = 1; logic [1:0] ftr = 0; logic [3:0] fprot = 0; logic [31:0] fa = 0, frd; logic frdy, ferr;
    logic dsel = 1, dwr = 0; logic [1:0] dtr = 0; logic [2:0] dsz = 0; logic [3:0] dprot = 0, dstb = 0;
    logic [31:0] da = 0, dwd = 0, drd; logic drdy, derr;
    logic misel, mdsel, mdwr; logic [1:0] mitr, mdtr; logic [2:0] misz, mdsz; logic [3:0] mipr, mdpr, mdst;
    logic [31:0] mia, mda, mdwd, mird, mdrd; logic mirdy, mdrdy, mierr, mderr;

    r3000_caches #(.R2000(R2000), .ISOLATE_UNCACHED(ISOLATE_UNCACHED)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_isolate(iso), .i_swap(swap), .i_pz(pz),
        .o_cm_we(cm_we), .o_cm(cm), .o_perr(perr),
        .i_iline_req(lreq), .i_iline_addr(laddr), .i_iline_cacheable(1'b1), .o_iline_hit(lhit), .o_iline_data(ldata),
        .i_i_hsel(fsel), .i_i_htrans(ftr), .i_i_hprot(fprot), .i_i_haddr(fa), .o_i_hrdata(frd), .o_i_hready(frdy), .o_i_hresp(ferr),
        .i_d_hsel(dsel), .i_d_hwrite(dwr), .i_d_htrans(dtr), .i_d_hsize(dsz), .i_d_hprot(dprot), .i_d_haddr(da),
        .i_d_hwdata(dwd), .i_d_hwstrb(dstb), .o_d_hrdata(drd), .o_d_hready(drdy), .o_d_hresp(derr),
        .o_mi_hsel(misel), .o_mi_htrans(mitr), .o_mi_hsize(misz), .o_mi_hprot(mipr), .o_mi_haddr(mia),
        .i_mi_hrdata(mird), .i_mi_hready(mirdy), .i_mi_hresp(mierr),
        .o_md_hsel(mdsel), .o_md_hwrite(mdwr), .o_md_htrans(mdtr), .o_md_hsize(mdsz), .o_md_hprot(mdpr), .o_md_haddr(mda),
        .o_md_hwdata(mdwd), .o_md_hwstrb(mdst), .i_md_hrdata(mdrd), .i_md_hready(mdrdy), .i_md_hresp(mderr));

    // Memory: words by address, a bus error where bit 20 is set
    logic [31:0] mem [logic [29:0]];
    logic [31:0] ref_mem [logic [29:0]];
    function automatic logic [31:0] init(input logic [29:0] w); return {w[15:0], ~w[15:0]} ^ {2'b0, w}; endfunction
    function automatic logic [31:0] rd(input logic [29:0] w);     return mem.exists(w) ? mem[w] : init(w); endfunction
    function automatic logic [31:0] ref_rd(input logic [29:0] w); return ref_mem.exists(w) ? ref_mem[w] : init(w); endfunction
    int mdreads = 0, mdwrites = 0;
    logic ib = 0, db = 0; logic [31:0] iad, dad; logic dw_q; int iw, dw;
    assign mirdy = ib ? (iw == 0) : 1'b1;
    assign mdrdy = db ? (dw == 0) : 1'b1;
    assign mierr = ib && iad[20];
    assign mderr = db && dad[20];
    assign mird  = (ib && mirdy) ? (mierr ? 32'hDEAD_BEEF : rd(iad[31:2])) : 32'hBAD0_BAD0;
    assign mdrd  = (db && mdrdy) ? (mderr ? 32'hDEAD_BEEF : rd(dad[31:2])) : 32'hBAD0_BAD0;
    always @(posedge clk) begin
        if (ib) begin if (iw == 0) ib <= 0; else iw <= iw - 1; end
        if (misel && mitr[1] && mirdy) begin ib <= 1; iad <= mia; iw <= $urandom_range(0, 3); end
        if (db) begin
            if (dw == 0) begin
                db <= 0;
                if (dw_q && !dad[20]) begin
                    automatic logic [31:0] v = rd(dad[31:2]);
                    for (int b = 0; b < 4; b++) if (mdst[b]) v[8*b +: 8] = mdwd[8*b +: 8];
                    mem[dad[31:2]] = v;
                end
            end else dw <= dw - 1;
        end
        if (mdsel && mdtr[1] && mdrdy) begin
            db <= 1; dad <= mda; dw_q <= mdwr; dw <= $urandom_range(0, 3);
            if (mdwr) mdwrites++; else mdreads++;
        end
    end

    // Model: [0] the 64 KB I-cache, [1] the 32 KB D-cache
    typedef struct packed {logic tp; logic v; logic [15:0] tag; logic [3:0] dp; logic [31:0] d;} line_t;
    line_t ref_c [0:1][0:16383];
    function automatic logic [3:0] bp(input logic [31:0] d); return {^d[31:24], ^d[23:16], ^d[15:8], ^d[7:0]}; endfunction
    function automatic int idx(input int c, input logic [31:0] a); return c ? int'(a[14:2]) : int'(a[15:2]); endfunction
    // The D-cache's tag is one bit longer: address bit 15 goes in its parity and compare
    logic ref_t15 [0:16383];
    function automatic void look(input int c, input logic [31:0] a, output logic m, output logic bad, output logic [31:0] d);
        automatic line_t l = ref_c[c][idx(c, a)];
        automatic logic t15 = c ? ref_t15[idx(c, a)] : 1'b0;
        m   = l.v && (l.tag == a[31:16]) && (!c || (t15 == a[15]));
        bad = (l.tp != (^{l.v, l.tag, t15})) || (l.dp != bp(l.d));
        d   = l.d;
    endfunction
    task automatic put(input int c, input logic [31:0] a, input logic v, input logic [31:0] d);
        automatic line_t l;
        l.v = v; l.tag = a[31:16]; l.d = d;
        l.dp = pz ? 4'd0 : bp(d);
        l.tp = !pz && ^{v, a[31:16], c ? a[15] : 1'b0};
        ref_c[c][idx(c, a)] = l;
        if (c) ref_t15[idx(c, a)] = a[15];
    endtask

    int checks = 0, fails = 0;
    int n_hit = 0, n_miss = 0, n_iso = 0, n_perr = 0, n_err = 0, n_lhit = 0, n_conc = 0, n_isou = 0;
    task automatic chk(input logic ok, input string s);
        checks++;
        if (!ok) begin
            fails++;
            if (fails < 20) $display("[FAIL] %0t %s (iso %b swap %b pz %b)", $time, s, iso, swap, pz);
        end
    endtask

    // Few indexes and few tags, so lines collide; the ports use different words (bit 8) when
    // they run together
    function automatic logic [31:0] addr(input int port_bit);
        automatic logic [31:0] a = 0;
        a[4:2]   = 3'($urandom);
        a[16:15] = 2'($urandom);
        a[17]    = 1'($urandom);
        a[20]    = ($urandom_range(0, 15) == 0);
        a[8]     = (port_bit < 0) ? 1'($urandom) : port_bit[0];
        return a;
    endfunction

    bit f_perr_seen, d_perr_seen;          // which port may report is known only when one runs
    bit both;
    task automatic fetch(input logic [31:0] a, input logic c);
        automatic int k = swap ? 1 : 0;
        automatic logic m, bad; automatic logic [31:0] d, x; automatic bit pe = 0;
        look(k, a, m, bad, d);
        ftr <= 2'b10; fprot <= {c, 3'b011}; fa <= a;
        do @(posedge clk); while (!frdy);
        ftr <= 0;
        do begin @(posedge clk); pe |= perr; end while (!frdy);

        if (c && m && !bad) begin
            chk(frd === d && !ferr, $sformatf("fetch hit %h: %h, not %h", a, frd, d)); n_hit++;
        end else begin
            x = ref_rd(a[31:2]); n_miss++;
            chk(ferr === a[20], "fetch HRESP");
            if (a[20]) n_err++;
            else begin
                chk(frd === x, $sformatf("fetch %h: %h, not %h", a, frd, x));
                if (c) put(k, a, 1, x);
            end
        end
        if (!both) chk(pe === (c && m && bad), "fetch parity report");
        if (c && m && bad) n_perr++;
    endtask

    task automatic line(input logic [31:0] a);
        automatic logic h = !swap; automatic logic m, bad; automatic logic [127:0] x;
        for (int w = 0; w < 4; w++) begin
            look(0, {a[31:4], 2'(w), 2'b00}, m, bad, x[32*w +: 32]);
            h &= m && !bad;
        end
        lreq <= 1; laddr <= {a[31:4], 4'd0};
        @(posedge clk); lreq <= 0;
        @(posedge clk);
        chk(lhit === h, $sformatf("line hit %h: %b, not %b", a, lhit, h));
        if (h) begin chk(ldata === x, "line data"); n_lhit++; end
    endtask

    task automatic data(input logic [31:0] a0, input logic c, input logic w);
        automatic int k = swap ? 0 : 1;
        automatic logic m, bad; automatic logic [31:0] d, x, wd = $urandom; automatic logic [31:0] a = a0;
        automatic logic [2:0] sz = 3'($urandom_range(0, 2));
        automatic logic [3:0] st = 4'hF; automatic bit pe = 0, cw = 0, cv = 0; automatic int r0, w0;
        if ($urandom_range(0, 1)) sz = 2;
        if (sz == 0) begin a[1:0] = 2'($urandom); st = 4'b1 << a[1:0]; end
        if (sz == 1) begin a[1] = 1'($urandom);   st = 4'b11 << a[1:0]; end
        if (sz == 2 && $urandom_range(0, 3) == 0) st = $urandom_range(0, 1) ? 4'hF >> $urandom_range(0, 3) : 4'hF << $urandom_range(0, 3);
        look(k, a, m, bad, d);
        r0 = mdreads; w0 = mdwrites;
        dtr <= 2'b10; dwr <= w; dsz <= sz; dprot <= {c, 3'b011}; da <= a;
        do @(posedge clk); while (!drdy);
        dtr <= 0; dwd <= wd; dstb <= w ? st : 4'd0;
        do begin @(posedge clk); pe |= perr; if (cm_we) begin cw = 1; cv = cm; end end while (!drdy);
        dstb <= 0;
        if (iso && !c && !ISOLATE_UNCACHED) n_isou++;
        if (iso && (c || ISOLATE_UNCACHED)) begin
            n_iso++;
            chk(!derr, "isolated HRESP");
            if (w) put(k, a, st == 4'hF, wd);
            else begin
                chk(drd === d, $sformatf("isolated load %h: %h, not %h", a, drd, d));
                chk(cw && cv === !m, "isolated load CM");
            end
            chk(mdreads == r0 && mdwrites == w0, "an isolated access reached memory");
            if (!both) chk(pe === (!w && bad), "isolated parity report");
            if (!w && bad) n_perr++;
        end else if (!w) begin
            chk(cw === c, "CM written by cached loads only");
            if (c && m && !bad) begin
                chk(drd === d && !derr && !cv, $sformatf("load hit %h: %h, not %h", a, drd, d)); n_hit++;
            end else begin
                n_miss++;
                x = ref_rd(a[31:2]);
                chk(derr === a[20], "load HRESP");
                if (c) chk(cv === 1'b1, "load miss CM");
                if (a[20]) n_err++;
                else begin
                    chk(drd === x, $sformatf("load %h: %h, not %h", a, drd, x));
                    if (c) put(k, a, 1, x);
                end
            end
            if (!both) chk(pe === (c && m && bad), "load parity report");
        end else begin
            chk(derr === a[20], "store HRESP");
            chk(!cw, "a store wrote CM");
            chk(mdwrites == w0 + 1, "store did not reach memory once");
            for (int b = 0; b < 4; b++) if (!st[b]) wd[8*b +: 8] = d[8*b +: 8];
            if (c && R2000 && st != 4'hF) put(k, a, 0, wd);
            else if (c && (st == 4'hF || (m && !bad))) put(k, a, !a[20], wd);
            x = ref_rd(a[31:2]);
            for (int b = 0; b < 4; b++) if (st[b]) x[8*b +: 8] = wd[8*b +: 8];
            if (!a[20]) ref_mem[a[31:2]] = x;
            if (!both) chk(pe === (c && m && bad), "store parity report");
        end
    endtask

    initial begin
        automatic int seed = 1, epochs = 3000;
        void'($value$plusargs("SEED=%d", seed));
        void'($value$plusargs("EPOCHS=%d", epochs));
        void'($urandom(seed));
        foreach (ref_c[c, i]) ref_c[c][i] = '0;
        foreach (ref_t15[i]) ref_t15[i] = 0;
        repeat (4) @(posedge clk);
        rst_n <= 1;
        @(posedge clk);
        for (int e = 0; e < epochs; e++) begin
            iso  <= ($urandom_range(0, 2) == 0);
            swap <= ($urandom_range(0, 2) == 0);
            pz   <= ($urandom_range(0, 7) == 0);
            both  = 1'($urandom);
            // the first access may come in the clock SR changes
            @(posedge clk); #1;
            if ($urandom_range(0, 1)) @(posedge clk);
            if (both) begin
                n_conc++;
                fork
                    repeat (12) if ($urandom_range(0, 3) == 0) line(addr(1)); else fetch(addr(1), $urandom_range(0, 4) != 0);
                    repeat (12) data(addr(0), $urandom_range(0, 4) != 0, 1'($urandom));
                join
            end else
                repeat (16)
                    case ($urandom_range(0, 4))
                        0:       fetch(addr(-1), $urandom_range(0, 4) != 0);
                        1: begin
                            automatic logic [31:0] a = addr(-1);
                            // half the time bring the line in first, so the lookup hits
                            if ($urandom_range(0, 1)) for (int w = 0; w < 4; w++) fetch({a[31:4], 2'(w), 2'b00}, 1'b1);
                            @(posedge clk); line(a);
                        end
                        default: data(addr(-1), $urandom_range(0, 4) != 0, 1'($urandom));
                    endcase
            @(posedge clk);
        end
        repeat (10) @(posedge clk);
        foreach (ref_mem[w]) chk(rd(w) === ref_mem[w], "memory at the end");
        $display("r3000_caches: %0d checks, %0d failures; hits %0d misses %0d isolated %0d parity %0d bus errors %0d line hits %0d concurrent epochs %0d uncached while isolated %0d",
                 checks, fails, n_hit, n_miss, n_iso, n_perr, n_err, n_lhit, n_conc, n_isou);
        if (fails == 0 && n_hit > 0 && n_miss > 0 && n_iso > 0 && n_perr > 0 && n_err > 0 && n_lhit > 0 && (ISOLATE_UNCACHED || n_isou > 0))
            $display("SIMULATION PASS");
        else $display("SIMULATION FAIL");
        $finish;
    end
    initial begin #200ms; $display("SIMULATION FAIL: timeout"); $finish; end
endmodule
