// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_cpu_map. It drives 68000 bus cycles state by state,
//  one bus state per i_ce pulse, with i_ce in md_clkgen's pattern (two per 7 MCLK, 3
//  and 4 apart): FC and address in S0-S1, /AS from S2, write data from S3, write
//  strobes from S4, read data sampled at the end of S6. Every cycle is compared with
//  a reference decode written from the memory map table with plain address
//  comparisons (md_map_ref.svh), independent of the RTL's bit slicing. Every cycle
//  checks: region code, device select, device offset, cartridge and work RAM word
//  address, read data through the mux, /DTACK in exactly the state the ready inputs
//  allow and then held, one strobe pulse of the right kind lasting one MCLK, byte enables, and the
//  data-bus drive.
//  Named checks:
//    map_reset       outputs idle out of reset
//    map_decode      every 64 KiB page of the 16 MiB space at 12 offsets, as word
//                    reads, plus byte reads, then writes, against the reference
//    map_boundaries  both sides of every region edge
//    map_mirror      work RAM over $E00000-$FFFFFF and the BUSREQ/RESET registers over
//                    their $100 bytes fold onto one copy
//    map_ready       cartridge reads wait for i_cart_ready and device cycles for
//                    i_dev_ready, 0 to 9 bus states late; cartridge writes, work RAM
//                    and unmapped space never wait
//    map_dma         a DMA read with /AS high: cartridge, work RAM ($800000 up) or $FFFF,
//                    /CART read and ready only for the cartridge, no 68000 cycle seen
//    map_exp         the expansion port's two ranges, with each enable on and off: reads
//                    and writes in every page and at each edge, 0 to 9 states of wait for
//                    both, one write pulse as the port becomes ready even if it is ready
//                    for one state only, and DMA reads
//    map_tas         TAS's read-modify-write in every region, at both lanes and with the
//                    ready inputs 0 to 9 states late: the write has its own waits, one
//                    strobe pulse in each half, nothing driven or strobed between them, and
//                    no write pulse to work RAM
//    map_iack        FC = 111 gets /VPA, no /DTACK, no select and no strobe
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_cpu_map_tb;

    `include "md_map_ref.svh"

    //-----------------------------------------------------------------------------------
    // DUT signals
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        as_n = 1'b1, rd_wr_n = 1'b1, uds_n = 1'b1, lds_n = 1'b1;
    logic [23:1] adr = '0;
    logic [ 2:0] fc = 3'b101;
    logic        dtack_n, vpa_n, dat_oe;
    logic [15:0] dat;
    logic [ 3:0] region;
    logic        cart_rd, cart_wr, wram_wr;
    logic [21:1] cart_adr;
    logic [15:1] wram_adr;
    logic [ 4:0] dev_sel;
    logic        dev_rd, dev_wr;
    logic [15:1] dev_adr;
    logic [ 1:0] be;
    logic [15:0] cart_dat, wram_dat, z80_dat, io_dat, ctrl_dat, time_dat, vdp_dat;
    logic        cart_ready, dev_ready;
    logic        dma_rd = 1'b0, dma_ready;
    logic [15:0] dma_dat;
    logic        exp_mem = 1'b0, exp_reg = 1'b0, exp_rd, exp_wr, exp_ready;
    logic [15:0] exp_dat;

    always #9.312 clk = ~clk;                   // 53.693175 MHz

    // i_ce: md_clkgen's 68000 pattern, phases 0 and 3 of 7.
    int   p7 = 0;
    logic ce;
    assign ce = rst_n && (p7 == 0 || p7 == 3);
    always @(posedge clk) p7 <= rst_n ? ((p7 == 6) ? 0 : p7 + 1) : 0;

    // Ready inputs: high once /AS has been low for cart_delay (dev_delay) bus states.
    int   cart_delay = 0, dev_delay = 0, as_states = 0;
    always @(posedge clk) if (ce) as_states <= (as_n || (rd_wr_n && uds_n && lds_n)) ? 0 : as_states + 1;
    assign cart_ready = (as_states >= cart_delay);
    assign dev_ready  = (as_states >= dev_delay);
    int   exp_delay = 0;
    bit   exp_blip = 0;                         // Ready for one bus state only
    assign exp_ready  = exp_blip ? (as_states == exp_delay) : (as_states >= exp_delay);

    // Device models answer from the address the map gives them, so a wrong address
    // shows up as wrong data as well as in the address checks.
    assign cart_dat = pattern({11'd0, cart_adr});
    assign wram_dat = {1'b0, wram_adr} ^ 16'h3C3C;
    assign z80_dat  = stub_dat(R_Z80, dev_adr);
    assign io_dat   = stub_dat(R_IO, dev_adr);
    assign ctrl_dat = stub_dat(R_CTRL, dev_adr);
    assign time_dat = stub_dat(R_TIME, dev_adr);
    assign vdp_dat  = stub_dat(R_VDP, dev_adr);
    assign exp_dat  = adr[16:1] ^ {adr[23:17], 9'h0A5};

    md_cpu_map dut (
        .i_clk       ( clk       ), .i_rst_n     ( rst_n     ), .i_ce ( ce ),
        .i_as_n      ( as_n      ), .i_rd_wr_n   ( rd_wr_n   ),
        .i_uds_n     ( uds_n     ), .i_lds_n     ( lds_n     ),
        .i_adr       ( adr       ), .i_fc        ( fc        ),
        .o_dtack_n   ( dtack_n   ), .o_vpa_n     ( vpa_n     ),
        .o_dat       ( dat       ), .o_dat_oe    ( dat_oe    ),
        .o_region    ( region    ),
        .i_dma_rd    ( dma_rd    ), .o_dma_ready ( dma_ready ), .o_dma_dat ( dma_dat ),
        .o_cart_rd   ( cart_rd   ), .o_cart_wr   ( cart_wr   ), .o_cart_adr ( cart_adr ),
        .i_cart_dat  ( cart_dat  ), .i_cart_ready ( cart_ready ),
        .o_wram_adr  ( wram_adr  ), .o_wram_wr   ( wram_wr   ), .i_wram_dat ( wram_dat ),
        .o_dev_sel   ( dev_sel   ), .o_dev_rd    ( dev_rd    ), .o_dev_wr   ( dev_wr   ),
        .o_dev_adr   ( dev_adr   ), .o_be        ( be        ), .i_dev_ready ( dev_ready ),
        .i_z80_dat   ( z80_dat   ), .i_io_dat    ( io_dat    ), .i_ctrl_dat ( ctrl_dat ),
        .i_time_dat  ( time_dat  ), .i_vdp_dat   ( vdp_dat   ),
        .i_exp_mem_en ( exp_mem  ), .i_exp_reg_en ( exp_reg  ),
        .o_exp_rd    ( exp_rd    ), .o_exp_wr    ( exp_wr    ),
        .i_exp_dat   ( exp_dat   ), .i_exp_ready ( exp_ready )
    );

    // The reference, with the expansion port's enables as they are.
    function automatic exp_t ref_map(input int a);
        ref_map = ref_decode(a);
        if (ref_exp(a, exp_mem, exp_reg)) begin
            ref_map.region = R_EXP;
            ref_map.off = a & 'hFFFFFE;
        end
    endfunction

    // Expected read data from this bench's device models.
    function automatic logic [15:0] exp_rdat(input exp_t e);
        case (e.region)
            R_EXP:   exp_rdat = 16'((e.off / 2) % 'h10000) ^ 16'(((e.off / 'h20000) * 'h200) + 'h0A5);
            R_CART:  exp_rdat = pattern(e.off >> 1);
            R_WRAM:  exp_rdat = 16'((e.off >> 1) ^ 'h3C3C);
            default: exp_rdat = stub_dat(e.region, e.dadr);
        endcase
    endfunction

    // The bus state /DTACK should arrive in, counted from the first state with /AS low.
    function automatic int exp_dtack(input exp_t e, input bit rd);
        int d;
        d = 0;
        if (e.region == R_CART && rd) d = cart_delay;
        if (e.sel != 0) d = dev_delay;
        if (e.region == R_EXP) d = exp_delay;
        exp_dtack = (d > 2) ? d : 2;
    endfunction

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int failures = 0;
    int n_cycles = 0;
    int n_dec_rd [NREG];
    int n_dec_wr [NREG];
    int n_mirror [NREG];
    int n_late   [NREG];                        // Cycles that waited for a ready input

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_cpu_map_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // The next bus-state boundary: an MCLK edge with i_ce.
    task automatic next_state();
        do @(posedge clk); while (!ce);
        #1;
    endtask

    bit tas = 0;                                // TAS: /AS stays low from a read to the next write

    //-----------------------------------------------------------------------------------
    // One bus cycle. be is {even, odd}. Checks everything against ref_decode.
    //-----------------------------------------------------------------------------------
    task automatic bus(input int a, input bit rd, input logic [1:0] be_in,
                       input logic [2:0] fc_in, input string name);
        exp_t        e;
        int          k, dt, want, n_rdp, n_wrp, n_wram, n_cart_wr, n_cart_rd, n_wide,
                     n_exp_rd, n_exp_wr, exp_at;
        bit          sel_ok, adr_ok, oe_ok, held;
        logic [15:0] got;
        string       where;
        e = ref_map(a);
        want = exp_dtack(e, rd);
        where = $sformatf("%s $%06h %s be=%b", RNAME[e.region], a & 'hFFFFFE, rd ? "rd" : "wr", be_in);
        if (tas && !rd) repeat (4) begin         // S8-S11: /AS low, no strobe, no drive
            next_state();
            check(!as_n && dtack_n && !dat_oe && !dev_rd && !dev_wr && !wram_wr && !cart_rd && !cart_wr && !exp_rd && !exp_wr, name, {where, ": not idle between TAS's halves"});
        end
        next_state();                            // S0
        fc = fc_in; adr = 23'(a >> 1); rd_wr_n = 1'b1;
        next_state();                            // S1
        next_state();                            // S2
        as_n = 1'b0;
        if (rd) {uds_n, lds_n} = ~be_in; else rd_wr_n = 1'b0;
        k = 0; dt = -1; n_rdp = 0; n_wrp = 0; n_wram = 0; n_cart_wr = 0; n_cart_rd = 0;
        n_exp_rd = 0; n_exp_wr = 0; exp_at = -1;
        n_wide = 0; held = 1; sel_ok = 1; adr_ok = 1; oe_ok = 1; got = 'x;
        forever begin
            // Every MCLK of state k: strobes are one-MCLK pulses at the enabled edge.
            @(posedge clk);
            n_rdp += dev_rd; n_wrp += dev_wr; n_wram += wram_wr; n_cart_wr += cart_wr;
            n_exp_wr += exp_wr;
            if (exp_wr) exp_at = k;
            if ((dev_rd || dev_wr || wram_wr || cart_wr || exp_wr) && !ce) n_wide++;
            if (!ce) continue;
            // End of state k after /AS.
            if (!dtack_n && dt < 0) dt = k;
            if (dtack_n && dt >= 0) held = 0;
            n_cart_rd += cart_rd;
            n_exp_rd += exp_rd;
            if (fc_in != 3'b111) begin
                if (region != 4'(e.region)) sel_ok = 0;
                if (dev_sel != e.sel) sel_ok = 0;
                if (e.sel != 0 && dev_adr != e.dadr) adr_ok = 0;
                if (e.region == R_CART && cart_adr != 21'(e.off >> 1)) adr_ok = 0;
                if (e.region == R_WRAM && wram_adr != 15'(e.off >> 1)) adr_ok = 0;
                if (dat_oe != rd) oe_ok = 0;
                if (be != (k >= 2 || rd ? be_in : 2'b00)) oe_ok = 0;
            end else begin
                if (region != 4'(R_IACK) || dev_sel != 0 || vpa_n || dat_oe) sel_ok = 0;
            end
            if (dt >= 0 && k == dt + 2) got = dat;   // End of S6
            if (dt >= 0 && k == dt + 2) break;
            if (k > 30) break;                   // No /DTACK
            #1;
            k++;
            if (!rd && k == 2) {uds_n, lds_n} = ~be_in;   // S4
        end
        #1;                                      // S7
        as_n = !(tas && rd); uds_n = 1'b1; lds_n = 1'b1; rd_wr_n = 1'b1;
        n_cycles++;

        if (fc_in == 3'b111) begin
            check(dt < 0, "map_iack", {where, ": /DTACK on interrupt acknowledge"});
            check(sel_ok, "map_iack", {where, ": IACK must assert /VPA only"});
            check(n_rdp + n_wrp + n_wram + n_cart_wr + n_exp_rd + n_exp_wr == 0, "map_iack", {where, ": strobe on IACK"});
            return;
        end
        check(vpa_n, name, {where, ": /VPA on a memory cycle"});
        check(sel_ok, name, $sformatf("%s: region/select wrong (region %0d sel %b)", where,
                                      region, dev_sel));
        check(adr_ok, name, $sformatf("%s: device, cartridge or RAM address wrong", where));
        check(oe_ok, name, {where, ": data-bus drive or byte enables wrong"});
        check(n_wide == 0, name, {where, ": a strobe high outside the enabled MCLK"});
        check(dt == want, (want > 2) ? "map_ready" : name,
              $sformatf("%s: /DTACK %0d states after /AS, want %0d", where, dt, want));
        check(held, name, {where, ": /DTACK let go before the end of the cycle"});
        if (want > 2) n_late[e.region]++;
        // EXP: the read level through the whole cycle, or one write pulse with /DTACK.
        check(n_exp_rd == ((rd && e.region == R_EXP) ? dt + 3 : 0), name,
              $sformatf("%s: expansion read high for %0d states", where, n_exp_rd));
        check(n_exp_wr == (!rd && e.region == R_EXP) && (n_exp_wr == 0 || exp_at == want), name,
              $sformatf("%s: %0d expansion write pulses, the last in state %0d", where, n_exp_wr, exp_at));
        if (rd) begin
            check(got === exp_rdat(e), name, $sformatf("%s: read %h, want %h", where, got, exp_rdat(e)));
            check(n_rdp == (e.sel != 0) && n_wrp == 0 && n_wram == 0 && n_cart_wr == 0, name,
                  $sformatf("%s: strobes rd %0d wr %0d wram %0d cart %0d", where, n_rdp, n_wrp,
                            n_wram, n_cart_wr));
            check((n_cart_rd > 0) == (e.region == R_CART), name, {where, ": cartridge read select"});
            n_dec_rd[e.region]++;
        end else begin
            check(n_wrp == (e.sel != 0) && n_rdp == 0 && n_wram == (e.region == R_WRAM && !tas) &&
                  n_cart_wr == (e.region == R_CART) && n_cart_rd == 0, name,
                  $sformatf("%s: strobes rd %0d wr %0d wram %0d cart %0d", where, n_rdp, n_wrp,
                            n_wram, n_cart_wr));
            n_dec_wr[e.region]++;
        end
        if (e.mirror) n_mirror[e.region]++;
    endtask

    task automatic rd16(input int a, input string name); bus(a, 1, 2'b11, 3'b101, name); endtask
    task automatic wr16(input int a, input string name); bus(a, 0, 2'b11, 3'b101, name); endtask
    task automatic rd8 (input int a, input string name);
        bus(a, 1, (a & 1) ? 2'b01 : 2'b10, 3'b101, name);
    endtask
    task automatic wr8 (input int a, input string name);
        bus(a, 0, (a & 1) ? 2'b01 : 2'b10, 3'b101, name);
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    int offs [12] = '{'h0000, 'h0002, 'h000E, 'h0010, 'h001E, 'h0020, 'h00FE, 'h0100,
                      'h1100, 'h1200, 'h30F0, 'hFFFE};
    int edges [36] = '{'h000000, 'h3FFFFE, 'h400000, 'h9FFFFE, 'hA00000, 'hA0FFFE, 'hA10000,
                     'hA1001E, 'hA10020, 'hA10FFE, 'hA11000, 'hA110FE, 'hA11100, 'hA111FE,
                     'hA11200, 'hA112FE, 'hA11300, 'hA12FFE, 'hA13000, 'hA130F0, 'hA130FE,
                     'hA13100, 'hA14000, 'hA14100, 'hBFFFFE, 'hC00000, 'hC0001E, 'hC00020,
                     'hC0FFFE, 'hC10000, 'hDFFFFE, 'hE00000, 'hEFFFFE, 'hFEFFFE, 'hFF0000,
                     'hFFFFFE};
    int tas_addr [9] = '{'h000100, 'h800010, 'hA00000, 'hA10002, 'hA11100, 'hA130F0, 'hC00004,
                         'hFF0000, 'hA15100};
    int ready_addr [8] = '{'h000100, 'h3FFFFE, 'hA00000, 'hA10002, 'hA11100, 'hA130F0,
                           'hC00004, 'hFF0000};

    initial begin
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
        check(dtack_n && vpa_n && !dat_oe && region == 0 && dev_sel == 0, "map_reset",
              "bus outputs busy at idle");
        $display("[md_cpu_map_tb] check map_reset done");

        for (int p = 0; p < 256; p++)
            foreach (offs[i]) rd16((p << 16) | offs[i], "map_decode");
        for (int p = 0; p < 256; p++) begin
            rd8((p << 16) | 'h0101, "map_decode");
            rd8((p << 16) | 'h1100, "map_decode");
            wr16((p << 16) | 'h0010, "map_decode");
            wr8((p << 16) | 'h1201, "map_decode");
        end
        $display("[md_cpu_map_tb] check map_decode done: %0d cycles", n_cycles);

        foreach (edges[i]) begin
            rd16(edges[i], "map_boundaries");
            rd8(edges[i] + 1, "map_boundaries");
            wr16(edges[i], "map_boundaries");
        end
        $display("[md_cpu_map_tb] check map_boundaries done");

        for (int c = 0; c < 32; c++) begin
            rd16('hE00000 + c * 'h10000 + 'h1234, "map_mirror");
            wr8('hE00000 + c * 'h10000 + 'hFFFF, "map_mirror");
        end
        for (int r = 0; r < 3; r++)
            for (int o = 0; o < 'h100; o += 'h2E) begin
                rd16('hA11000 + r * 'h100 + o, "map_mirror");
                wr16('hA11000 + r * 'h100 + o, "map_mirror");
            end
        $display("[md_cpu_map_tb] check map_mirror done");

        for (int d = 0; d < 10; d++) begin
            cart_delay = d; dev_delay = 9 - d;
            foreach (ready_addr[i]) begin
                rd16(ready_addr[i], "map_ready");
                wr8(ready_addr[i] + 1, "map_ready");
            end
            rd16('h400000, "map_ready");         // Unmapped: never waits
        end
        cart_delay = 0; dev_delay = 0;
        $display("[md_cpu_map_tb] check map_ready done");

        // DMA reads: the 68000 is off the bus, /AS high.
        next_state();
        for (int p = 0; p < 256; p++)
            foreach (offs[i]) begin
                logic [15:0] want;
                int          a;
                a = (p << 16) | offs[i];
                adr = 23'(a >> 1);
                @(negedge clk);
                check(!cart_rd, "map_dma", $sformatf("$%06h: cartridge read before the DMA read", a));
                dma_rd = 1'b1;
                cart_delay = 1000;               // The cartridge is not ready
                @(negedge clk);
                want = (a < 'h400000) ? pattern(a >> 1) :
                       (a >= 'h800000) ? 16'(((a & 'hFFFF) >> 1) ^ 'h3C3C) : 16'hFFFF;
                check(dma_dat == want, "map_dma", $sformatf("$%06h: %h, want %h", a, dma_dat, want));
                check(cart_rd == (a < 'h400000), "map_dma", $sformatf("$%06h: cartridge read %0d", a, cart_rd));
                check(dma_ready == (a >= 'h400000), "map_dma", $sformatf("$%06h: ready %0d, cartridge not", a, dma_ready));
                cart_delay = 0;
                #1 check(dma_ready, "map_dma", $sformatf("$%06h: not ready", a));
                check(region == 0 && dev_sel == 0 && dtack_n && !dat_oe && !dev_rd && !dev_wr &&
                      !wram_wr && !cart_wr, "map_dma", $sformatf("$%06h: a 68000 cycle seen", a));
                dma_rd = 1'b0;
            end
        $display("[md_cpu_map_tb] check map_dma done");

        // The expansion port, with each of the four settings of its enables.
        for (int s = 0; s < 4; s++) begin
            int lim [8];
            {exp_reg, exp_mem} = 2'(s);
            for (int p = 'h7F; p < 'hC1; p++) begin
                foreach (offs[i]) rd16((p << 16) | offs[i], "map_exp");
                rd8((p << 16) | 'h5101, "map_exp");
                wr16((p << 16) | 'h5200, "map_exp");
                wr8((p << 16) | 'h53FF, "map_exp");
            end
            lim = '{'h7FFFFE, 'h800000, 'h9FFFFE, 'hA00000, 'hA150FE, 'hA15100, 'hA153FE, 'hA15400};
            foreach (lim[i]) begin
                rd16(lim[i], "map_exp");
                wr16(lim[i], "map_exp");
                wr8(lim[i] + 1, "map_exp");
            end
            for (int d = 0; d < 10; d++) begin
                exp_delay = d;
                rd16('h880200, "map_exp"); wr16('h840000 + d, "map_exp");
                rd8('hA15106, "map_exp");  wr8('hA15107, "map_exp");
                exp_blip = (d >= 2);
                wr16('h860000 + d, "map_exp"); wr8('hA15200 + d, "map_exp");
                exp_blip = 0;
            end
            exp_delay = 0;
        end
        next_state();
        for (int p = 'h7F; p < 'hC1; p++)        // Both enables still on
            for (int o = 'h50FE; o <= 'h5400; o += 'h102) begin
                int          a;
                bit          in_exp;
                logic [15:0] want;
                a = (p << 16) | (o & 'hFFFE);
                in_exp = ref_exp(a, 1, 1);
                adr = 23'(a >> 1);
                @(negedge clk);
                check(!exp_rd, "map_exp", $sformatf("$%06h: expansion read before the DMA read", a));
                dma_rd = 1'b1;
                exp_delay = 1000;
                @(negedge clk);
                want = in_exp ? exp_rdat(ref_map(a)) :
                       (a >= 'h800000) ? 16'(((a & 'hFFFF) >> 1) ^ 'h3C3C) : 16'hFFFF;
                check(dma_dat == want, "map_exp", $sformatf("DMA $%06h: %h, want %h", a, dma_dat, want));
                check(exp_rd == in_exp && dma_ready == !in_exp, "map_exp",
                      $sformatf("DMA $%06h: read %0d ready %0d", a, exp_rd, dma_ready));
                exp_delay = 0;
                #1 check(dma_ready && !exp_wr && !cart_rd, "map_exp", $sformatf("DMA $%06h: not ready", a));
                dma_rd = 1'b0;
            end
        $display("[md_cpu_map_tb] check map_exp done");

        tas = 1;
        for (int d = 0; d < 10; d += 3) begin
            cart_delay = d; dev_delay = d; exp_delay = d;
            exp_mem = 1; exp_reg = 1;
            foreach (tas_addr[i]) for (int lane = 0; lane < 2; lane++) begin
                rd8(tas_addr[i] + lane, "map_tas");
                wr8(tas_addr[i] + lane, "map_tas");
            end
        end
        tas = 0; cart_delay = 0; dev_delay = 0; exp_delay = 0; exp_mem = 0; exp_reg = 0;
        $display("[md_cpu_map_tb] check map_tas done");

        // Interrupt acknowledge, at the address the 68000 puts out for level 1-7.
        for (int l = 1; l < 8; l++) bus('hFFFFF0 | (l << 1), 1, 2'b01, 3'b111, "map_iack");
        $display("[md_cpu_map_tb] check map_iack done");

        for (int r = R_CART; r <= R_EXP; r++) begin
            if (r == R_IACK) continue;
            check(n_dec_rd[r] > 0 && n_dec_wr[r] > 0, "map_decode",
                  $sformatf("region %s not covered (rd %0d wr %0d)", RNAME[r], n_dec_rd[r], n_dec_wr[r]));
            $display("[md_cpu_map_tb]   %-5s reads %5d writes %5d mirror copies %4d waited %3d",
                     RNAME[r], n_dec_rd[r], n_dec_wr[r], n_mirror[r], n_late[r]);
        end
        check(n_mirror[R_WRAM] > 0 && n_mirror[R_CTRL] > 0, "map_mirror", "a mirror was not exercised");
        for (int r = R_CART; r <= R_VDP; r++)
            check(n_late[r] > 0, "map_ready", {RNAME[r], " never waited for its ready input"});
        check(n_late[R_EXP] > 0, "map_exp", "EXP never waited for its ready input");
        check(n_late[R_WRAM] == 0 && n_late[R_NONE] == 0, "map_ready", "work RAM or NONE waited");

        if (failures != 0) $fatal(1, "[md_cpu_map_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_cpu_map_tb] PASS: map_reset, map_decode, map_boundaries, map_mirror, map_ready, map_dma, map_exp, map_tas, map_iack (%0d bus cycles)",
                 n_cycles);
        $finish;
    end

    initial begin
        #100ms;
        $fatal(1, "[md_cpu_map_tb] FAIL: timeout");
    end

endmodule : md_cpu_map_tb
`default_nettype wire
