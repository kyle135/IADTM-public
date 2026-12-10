//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  Self-checking testbench for md_vdp's DMA (Gate 7). The bench stands in for the 68000
//  (md_cpu_map's handshake, /BG after /BR) and for the memory the VDP reads, and keeps
//  its own model of VRAM, CRAM, VSRAM and the SAT cache. Named checks:
//    dma_bus       68000-bus transfers to VRAM, CRAM and VSRAM: every address read, in
//                  order; the source's wrap within 128 KiB; odd destinations and every
//                  increment; length 0 (65,536 words); slow memory; the registers after
//    dma_hold      the write that starts a transfer is held until the 68000 is granted
//                  away, and a write that starts none is not
//    dma_fill      VRAM fills (even and odd addresses, increments), CRAM and VSRAM fills
//                  (the word of four writes ago), an invalid code (writes nothing), and
//                  a fill with data writes in the middle of it
//    dma_copy      VRAM copies, overlapping ones too; with CD4 clear nothing moves
//    dma_off       with M1 clear, a command with CD5 starts nothing
//    dma_busy      the status DMA bit: set from the command (a fill's before its data
//                  write) to the last unit
//    dma_rate      units in whole lines, H32 and H40, active and blanked: bus to VRAM
//                  8/9 and 83/102 words, bus to CRAM 16/18 and 161/198, fill 16/18 and
//                  166/204 bytes, copy 8/9 and 83/102
//    dma_time      for random lengths, the bus is given back, or the busy bit falls, at
//                  the external slot the lengths call for, counted at the slot outputs
//    dma_sat       fills, copies and transfers into the sprite table reach the SAT cache
//  Every test ends with the whole of VRAM, CRAM, VSRAM compared with the model.
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_vdp_dma_tb;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        sel = 1'b0, rw = 1'b1, rd = 1'b0, wr = 1'b0;
    logic [4:1]  adr = 4'd0;
    logic [1:0]  be = 2'b11;
    logic [15:0] wdat = 16'h0000;
    logic [15:0] rdat;
    logic        ready;
    logic [8:0]  hcnt, vcnt;
    logic        slot, slot_ext, h40;
    logic        ce_68k;
    logic        br_n, bgack_n, own, dma_rd, dma_ready, hold_ok = 1'b0, granted;
    logic [23:1] dma_adr;
    logic [15:0] dma_dat;

    int     failures = 0;
    longint mclk = 0;
    string  phase = "start";

    always #9.312 clk = ~clk;
    always @(posedge clk) mclk <= mclk + 1;

    int p7 = 0;
    always @(posedge clk) p7 <= (p7 == 6) ? 0 : p7 + 1;
    assign ce_68k = (p7 == 0) || (p7 == 3);

    md_vdp dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_sel ( sel ), .i_rd_wr_n ( rw ), .i_rd ( rd ), .i_wr ( wr ), .i_adr ( adr ),
        .i_be ( be ), .i_dat ( wdat ), .o_dat ( rdat ), .o_ready ( ready ),
        .i_ce_68k ( ce_68k ), .o_br_n ( br_n ), .i_hold_ok ( hold_ok ), .i_granted ( granted ),
        .o_bgack_n ( bgack_n ), .o_dma_own ( own ), .o_dma_rd ( dma_rd ),
        .o_dma_adr ( dma_adr ), .i_dma_ready ( dma_ready ), .i_dma_dat ( dma_dat ),
        .o_vint ( ), .o_hint ( ), .o_ie ( ), .i_vint_pend ( 1'b0 ),
        .i_hl ( 1'b0 ), .o_z80_int_n ( ), .o_psg_wr ( ), .o_psg_dat ( ),
        .o_pix_ce ( ), .o_hsync_n ( ), .o_vsync_n ( ), .o_de ( ),
        .o_h40 ( h40 ), .o_r ( ), .o_g ( ), .o_b ( ), .o_hcnt ( hcnt ), .o_vcnt ( vcnt ),
        .o_slot ( slot ), .o_slot_ext ( slot_ext )
    );

    always @(posedge clk)
        if (mclk > 64'd90_000_000) $fatal(1, "[md_vdp_dma_tb] timeout in %s", phase);

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_vdp_dma_tb] FAIL %s: %s (%s, t=%0t)", name, msg, phase, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The 68000's grant: /BG some clocks after /BR, its bus free once the cycle is over
    //-----------------------------------------------------------------------------------
    int bg_cnt = 0, bg_delay = 12;
    always @(posedge clk) begin
        if (br_n) begin bg_cnt <= 0; if (bgack_n) hold_ok <= 1'b0; end
        else begin
            bg_cnt <= bg_cnt + 1;
            if (bg_cnt >= bg_delay) hold_ok <= 1'b1;
        end
    end
    assign granted = hold_ok && !sel;

    //-----------------------------------------------------------------------------------
    // The memory: a hash of the address, only valid when the read has been held long
    // enough, or when ready (slow mode: 8 to 40 clocks, at random)
    //-----------------------------------------------------------------------------------
    function automatic logic [15:0] src_word(input logic [23:1] a);
        return 16'((32'(a) * 32'h9E3779B1) >> 13) ^ a[16:1];
    endfunction

    bit          slow = 0;
    int          rd_len = 0, rd_need = 0, rd_gap = 99;
    logic [23:1] rd_q;
    logic [23:1] reads [$];
    int          n_rd_short = 0, n_rd_moved = 0;
    assign dma_ready = !slow || (rd_len >= rd_need);
    assign dma_dat   = (dma_rd && rd_len >= (slow ? rd_need : 7)) ? src_word(dma_adr) : 16'hDEAD;
    always @(posedge clk) begin : READS
        if (dma_rd) begin
            if (rd_len == 0) begin
                reads.push_back(dma_adr);
                rd_q = dma_adr;
                if (rd_gap < 2) n_rd_short++;
            end
            else if (dma_adr != rd_q) n_rd_moved++;
            rd_len <= rd_len + 1;
            rd_gap = 0;
        end
        else begin
            if (rd_len != 0 && rd_len < 8) n_rd_short++;
            rd_len  <= 0;
            rd_gap++;
            rd_need <= $urandom_range(8, 40);
        end
    end : READS

    //-----------------------------------------------------------------------------------
    // 68000 port
    //-----------------------------------------------------------------------------------
    longint last_wait;
    task automatic cpu_wr(input int a, input logic [15:0] d, input logic [1:0] b = 2'b11);
        longint t0;
        @(negedge clk);
        sel = 1'b1; rw = 1'b0; adr = 4'(a >> 1); be = b; wdat = d;
        repeat (2) @(negedge clk);
        wr = 1'b1;
        t0 = mclk;
        if (!ready) begin
            @(negedge clk); wr = 1'b0;
            while (!ready) @(negedge clk);
        end
        else begin @(negedge clk); wr = 1'b0; end
        last_wait = mclk - t0 - 1;
        @(negedge clk);
        sel = 1'b0;
        repeat (2) @(negedge clk);
        while (own) @(negedge clk);             // Off the bus during a transfer
    endtask

    task automatic cpu_rd(input int a, output logic [15:0] d);
        @(negedge clk);
        sel = 1'b1; rw = 1'b1; adr = 4'(a >> 1); be = 2'b11;
        @(negedge clk); rd = 1'b1;
        @(negedge clk); rd = 1'b0;
        while (!ready) @(negedge clk);
        d = rdat;
        @(negedge clk);
        sel = 1'b0;
        @(negedge clk);
    endtask

    task automatic set_reg(input int r, input int v);
        cpu_wr(4, 16'h8000 | 16'((r & 31) << 8) | 16'(v & 255));
    endtask

    task automatic set_cmd(input logic [5:0] code, input logic [16:0] a);
        cpu_wr(4, {code[1:0], a[13:0]});
        cpu_wr(4, {8'h00, code[5:2], 1'b0, a[16:14]});
    endtask

    // Registers 19-23: length, source (a word address, or a byte one for a copy), mode.
    task automatic set_dma(input int len, input int src, input logic [7:0] r23);
        set_reg(19, len); set_reg(20, len >> 8);
        set_reg(21, src); set_reg(22, src >> 8);
        set_reg(23, int'(r23));
    endtask

    task automatic check_regs(input int len, input int src, input string name);
        int e;
        e = (src + len) & 'hFFFF;
        check({dut.r_reg[20], dut.r_reg[19]} == 16'h0000, name,
              $sformatf("length registers %h after the DMA", {dut.r_reg[20], dut.r_reg[19]}));
        check({dut.r_reg[22], dut.r_reg[21]} == 16'(e), name,
              $sformatf("source registers %h after the DMA, want %h", {dut.r_reg[22], dut.r_reg[21]}, e));
    endtask

    task automatic wait_idle();
        int n;
        n = 0;
        while ((dut.r_dma != 0 || own || dut.r_fcnt != 0) && n < 4000000) begin @(negedge clk); n++; end
        check(n < 4000000, "dma_busy", "a DMA never ended");
        repeat (4) @(negedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // Model
    //-----------------------------------------------------------------------------------
    logic [7:0]  vb [0:65535];                  // VRAM by byte address
    logic [8:0]  cm [0:63];
    logic [10:0] sm [0:39];
    logic [7:0]  sat [0:79][0:3];               // First two words of each entry
    int          sat_base = 'h10000, sat_n = 0; // Off until a test sets it

    initial begin
        foreach (vb[i]) vb[i] = 8'h00;
        foreach (cm[i]) cm[i] = 9'd0;
        foreach (sm[i]) sm[i] = 11'd0;
        for (int i = 0; i < 80; i++) for (int k = 0; k < 4; k++) sat[i][k] = 8'h00;
    end

    function automatic void m_byte(input int a, input logic [7:0] d);
        int o;
        a = a & 'hFFFF;
        vb[a] = d;
        o = a - sat_base;
        if (o >= 0 && o < sat_n * 8 && (o % 8) < 4) sat[o / 8][o % 8] = d;
    endfunction

    // A data-port word at address a under write code cd3_0.
    function automatic void m_word(input int cd, input int a, input logic [15:0] d);
        a = a & 'hFFFF;
        case (cd)
            1: begin
                m_byte(a, d[15:8]);             // An odd address swaps the bytes
                m_byte(a ^ 1, d[7:0]);
            end
            3: cm[(a >> 1) & 63] = {d[11:9], d[7:5], d[3:1]};
            5: if (((a >> 1) & 63) < 40) sm[(a >> 1) & 63] = d[10:0];
            default: ;
        endcase
    endfunction

    task automatic compare(input string name);
        int bad;
        bad = 0;
        repeat (4) @(negedge clk);
        for (int i = 0; i < 65536; i += 2)
            if (dut.u_vram.mem[i >> 1] !== {vb[i], vb[i + 1]}) begin
                bad++;
                if (bad < 4) check(0, name, $sformatf("VRAM %h: %h, model %h", i, dut.u_vram.mem[i >> 1], {vb[i], vb[i + 1]}));
            end
        check(bad == 0, name, $sformatf("%0d VRAM words differ", bad));
        for (int i = 0; i < 64; i++)
            check(dut.r_cram[i] === cm[i] || $isunknown(dut.r_cram[i]), name,
                  $sformatf("CRAM %0d: %h, model %h", i, dut.r_cram[i], cm[i]));
        for (int i = 0; i < 40; i++)
            check(dut.r_vsram[i] === sm[i] || $isunknown(dut.r_vsram[i]), name,
                  $sformatf("VSRAM %0d: %h, model %h", i, dut.r_vsram[i], sm[i]));
        for (int i = 0; i < sat_n; i++) begin
            check(dut.r_cy[i] === {sat[i][0][0], sat[i][1]}, name,
                  $sformatf("SAT cache %0d: Y %h, model %h", i, dut.r_cy[i], {sat[i][0][0], sat[i][1]}));
            check(dut.r_csl[i] === {sat[i][2][3:0], sat[i][3][6:0]}, name,
                  $sformatf("SAT cache %0d: size and link %h, model %h", i, dut.r_csl[i],
                            {sat[i][2][3:0], sat[i][3][6:0]}));
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Operations: run on the VDP and the model
    //-----------------------------------------------------------------------------------
    task automatic do_bus(input int cd, input int a, input int len, input int inc,
                          input logic [23:1] src);
        logic [23:1] s;
        int          n, d;
        n = (len == 0) ? 65536 : len;
        reads.delete();
        set_reg(15, inc);
        set_dma(len, int'(src[16:1]), {1'b0, src[23:17]});
        set_cmd(6'(32 | cd), 17'(a));
        wait_idle();
        check(reads.size() == n, "dma_bus", $sformatf("%0d reads for %0d words", reads.size(), n));
        s = src;
        d = a;
        for (int i = 0; i < n; i++) begin
            if (i < reads.size() && reads[i] != s) begin
                check(0, "dma_bus", $sformatf("read %0d at %h, want %h", i, {reads[i], 1'b0}, {s, 1'b0}));
                break;
            end
            m_word(cd, d, src_word(s));
            s[16:1] = s[16:1] + 16'd1;          // Within 128 KiB
            d += inc;
        end
        check_regs(n, int'(src[16:1]), "dma_bus");
    endtask

    // cd: 1 VRAM, 3 CRAM, 5 VSRAM. Four known words first, for the CRAM and VSRAM data.
    task automatic do_fill(input int cd, input int a, input int len, input int inc,
                           input logic [15:0] w, input int extra = 0);
        logic [15:0] h [4];
        logic [15:0] s;
        logic [7:0]  fb;
        int          d;
        set_reg(15, 2);
        set_cmd(6'b000001, 17'h0F000);
        for (int i = 0; i < 4; i++) begin
            h[i] = 16'($urandom);
            cpu_wr(0, h[i]);
            m_word(1, 'hF000 + 2 * i, h[i]);
        end
        set_reg(15, inc);
        set_dma(len, 'h1234, 8'h80);
        set_cmd(6'(32 | cd), 17'(a));
        repeat ($urandom_range(0, 400)) @(negedge clk);
        cpu_rd(4, s);
        check(s[1], "dma_busy", "an armed fill is not busy");
        cpu_wr(0, w);
        cpu_rd(4, s);
        check(s[1] || dut.r_dma == 0, "dma_busy", "a running fill is not busy");
        d = a;
        m_word(cd, d, w);
        d += inc;
        fb = w[15:8];
        if (extra == 0) begin
            wait_idle();
            for (int i = 0; i < len; i++) begin
                if (cd == 1) m_byte(d ^ 1, fb);
                else         m_word(cd, d, h[1]);   // h[1..3] and w are the last four
                d += inc;
            end
        end
        cpu_rd(4, s);
        check(!s[1] || extra != 0, "dma_busy", "busy after a fill");
        if (extra == 0) check_regs(len, 'h1234, "dma_fill");
    endtask

    task automatic do_copy(input int src, input int a, input int len, input int inc, input bit cd4 = 1);
        logic [15:0] s;
        set_reg(15, inc);
        set_dma(len, src, 8'hC0);
        set_cmd(cd4 ? 6'b110000 : 6'b100000, 17'(a));
        cpu_rd(4, s);
        check(s[1] || dut.r_dma == 0, "dma_busy", "a running copy is not busy");
        wait_idle();
        if (cd4)
            for (int i = 0; i < len; i++)
                m_byte((a + i * inc) ^ 1, vb[((src + i) ^ 1) & 'hFFFF]);
        cpu_rd(4, s);
        check(!s[1], "dma_busy", "busy after a copy");
        check_regs(len, src, "dma_copy");
    endtask

    //-----------------------------------------------------------------------------------
    // Slot log, for rates and end times
    //-----------------------------------------------------------------------------------
    longint slots [$];                          // External slots
    bit     slots_after_ref [$];                // ...just after a refresh slot
    bit     log_on = 0, ref_q = 0;
    longint t_rd_end = 0, t_rel = 0, t_idle = 0, t_first = 0;
    bit     rd_l = 0, own_l = 0, busy_l = 0;
    int     units_line [0:511];

    always @(posedge clk) begin : LOG
        if (log_on) begin
            if (slot_ext) begin slots.push_back(mclk); slots_after_ref.push_back(ref_q); end
            if (dut.c_pop || dut.c_fill || dut.c_copy_wr) units_line[vcnt]++;
            if (rd_l && !dma_rd && t_first == 0) t_first = mclk;
            if (own_l && !own) t_rel = mclk;
            if (busy_l && dut.r_dma == 0) t_idle = mclk;
        end
        // A refresh slot: on a blanked line, the only kind that isn't external.
        if (slot) ref_q = !slot_ext && (vcnt >= 9'h0E0 || !dut.r_reg[1][6]);
        rd_l = dma_rd; own_l = own; busy_l = (dut.r_dma != 0);
    end : LOG

    task automatic log_start();
        slots.delete(); slots_after_ref.delete();
        t_first = 0; t_rel = 0; t_idle = 0;
        foreach (units_line[i]) units_line[i] = 0;
        log_on = 1;
    endtask

    // Time of the n-th (from 1) usable external slot after t0.
    function automatic longint nth_slot(input longint t0, input int n, input bit lose);
        int k;
        k = 0;
        foreach (slots[i])
            if (slots[i] > t0 && !(lose && slots_after_ref[i])) begin
                k++;
                if (k == n) return slots[i];
            end
        return -1;
    endfunction

    task automatic wait_v(input int v);
        while (vcnt == 9'(v)) @(negedge clk);
        while (vcnt != 9'(v)) @(negedge clk);
    endtask

    task automatic check_rate(input string what, input int v, input int want);
        check(units_line[v] == want, "dma_rate",
              $sformatf("H%0d %s, line %h: %0d units, want %0d", h40 ? 40 : 32, what, v, units_line[v], want));
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    localparam int INCS [6] = '{2, 1, 4, 128, 0, 3};

    initial begin : RUN
        logic [15:0] s;
        int          n_time;
        longint      worst;

        repeat (10) @(negedge clk);
        rst_n = 1'b1;
        repeat (4) @(negedge clk);
        set_reg(1, 8'h14);                      // Display off, M1 on, Mode 5
        sat_n = 0;

        // Known memories: CRAM and VSRAM whole, by DMA.
        phase = "dma_bus";
        do_bus(3, 0, 64, 2, 23'h000100);
        do_bus(5, 0, 64, 2, 23'h7F8000);
        do_bus(1, 'h0000, 2048, 2, 23'h012340);
        compare("dma_bus");
        for (int k = 0; k < 24; k++) begin
            slow = k[0];
            do_bus((k % 6 == 4) ? 3 : (k % 6 == 5) ? 5 : 1, $urandom_range(0, 'hFFFF),
                   $urandom_range(1, 300), INCS[$urandom_range(0, 5)], 23'($urandom));
        end
        slow = 0;
        do_bus(1, 'h8001, 100, 2, 23'h000400);  // Odd destination
        do_bus(1, 'hFFC0, 64, 2, 23'h00FFE0);   // Source wrap at 128 KiB, and VRAM's
        do_bus(0, 'h4000, 20, 2, 23'h000400);   // Not a write code: nothing written
        do_bus(1, 'h4000, 1, 2, 23'h000777);    // One word
        compare("dma_bus");
        do_bus(1, 'h0002, 0, 2, 23'h3A5678);    // 65,536 words
        compare("dma_bus");
        check(n_rd_short == 0 && n_rd_moved == 0, "dma_bus",
              $sformatf("%0d reads too short or close, %0d changed address", n_rd_short, n_rd_moved));
        $display("[md_vdp_dma_tb] check dma_bus done");

        phase = "dma_hold";
        bg_delay = 60;
        set_reg(15, 2);
        set_dma(4, 'h100, 8'h00);
        cpu_wr(4, 16'h4000);
        check(last_wait == 0, "dma_hold", "the first command word waited");
        fork
            cpu_wr(4, 16'h0080);
            begin
                while (br_n) @(negedge clk);
                while (!hold_ok) begin
                    check(sel && !ready, "dma_hold", "the write ended before the grant");
                    @(negedge clk);
                end
            end
        join
        check(last_wait >= 55, "dma_hold", $sformatf("the command waited %0d MCLK", last_wait));
        wait_idle();
        for (int i = 0; i < 4; i++) m_word(1, 2 * i, src_word(23'h100 + 23'(i)));
        set_cmd(6'b000001, 17'h0);
        check(last_wait == 0, "dma_hold", "a plain command waited");
        bg_delay = 12;
        compare("dma_hold");
        $display("[md_vdp_dma_tb] check dma_hold done");

        phase = "dma_fill";
        do_fill(1, 'h2000, 256, 1, 16'hA53C);
        do_fill(1, 'h2101, 33, 1, 16'h17E8);
        compare("dma_fill");
        for (int k = 0; k < 16; k++)
            do_fill(1, $urandom_range(0, 'hEFFF), $urandom_range(1, 400), INCS[$urandom_range(0, 5)], 16'($urandom));
        do_fill(3, 'h0000, 40, 2, 16'h0E0E);
        do_fill(5, 'h0004, 20, 2, 16'h0155);
        do_fill(9, 'h3000, 50, 2, 16'hFFFF);    // Not a write code
        compare("dma_fill");
        // Data writes into a running fill go before the rest of it; each moves the
        // address, and the fill goes on with the last one's high byte.
        begin
            int d, left, len0;
            set_reg(1, 8'h54);
            wait_v(0);
            do_fill(1, 'h5000, 200, 2, 16'h11AA, 1);
            while ({dut.r_reg[20], dut.r_reg[19]} > 16'd150) @(negedge clk);
            @(negedge clk);
            len0 = int'({dut.r_reg[20], dut.r_reg[19]});
            cpu_wr(0, 16'h22BB);
            left = int'({dut.r_reg[20], dut.r_reg[19]});
            check(left == len0, "dma_fill", "a fill byte landed with the data write");
            d = 'h5002;
            for (int i = 0; i < 200 - left; i++) begin m_byte(d ^ 1, 8'h11); d += 2; end
            m_word(1, d, 16'h22BB); d += 2;
            for (int i = 0; i < left; i++) begin m_byte(d ^ 1, 8'h22); d += 2; end
            wait_idle();
            set_reg(1, 8'h14);
        end
        compare("dma_fill");
        $display("[md_vdp_dma_tb] check dma_fill done");

        phase = "dma_copy";
        do_copy('h0000, 'h9000, 512, 1);
        do_copy('h0101, 'hA000, 77, 1);
        do_copy('h9000, 'h9002, 300, 1);        // Overlaps forward: a repeating pattern
        do_copy('hA010, 'hA000, 100, 1);
        do_copy('hFFF0, 'hB000, 64, 2);         // The source wraps
        for (int k = 0; k < 10; k++)
            do_copy($urandom_range(0, 'hFFFF), $urandom_range(0, 'hFFFF), $urandom_range(1, 300), INCS[$urandom_range(0, 5)]);
        do_copy('h0000, 'hC000, 40, 1, 0);      // CD4 clear
        compare("dma_copy");
        $display("[md_vdp_dma_tb] check dma_copy done");

        phase = "dma_off";
        set_reg(1, 8'h04);
        set_reg(15, 2);
        for (int m = 0; m < 4; m++) begin
            set_dma(16, 'h100, 8'(m << 6));
            reads.delete();
            set_cmd(6'b100001, 17'h06000);
            check(last_wait == 0, "dma_off", "the command waited");
            cpu_rd(4, s);
            check(!s[1], "dma_off", "busy with M1 clear");
            cpu_wr(0, 16'h5A00 + 16'(m));
            m_word(1, 'h6000, 16'h5A00 + 16'(m));
            repeat (2000) @(negedge clk);
            check(reads.size() == 0 && {dut.r_reg[20], dut.r_reg[19]} == 16'd16, "dma_off", "a DMA ran");
        end
        set_reg(1, 8'h14);
        compare("dma_off");
        $display("[md_vdp_dma_tb] check dma_off done");

        phase = "dma_rate";
        for (int m = 0; m < 2; m++) begin
            set_reg(12, m ? 8'h81 : 8'h00);
            set_reg(1, 8'h54);
            wait_v('h10);
            // Line $20 is active, line $E4 blanked.
            for (int b = 0; b < 2; b++) begin
                int v, a;
                v = b ? 'hE3 : 'h1F;
                a = b ? 'hE4 : 'h20;
                set_reg(15, 2);
                wait_v(v); log_start(); do_bus(1, 'h1000, b ? 300 : 40, 2, 23'h001000); log_on = 0;
                check_rate("bus to VRAM", a, m ? (b ? 102 : 9) : (b ? 83 : 8));
                wait_v(v); log_start(); do_bus(3, 'h0000, b ? 700 : 70, 2, 23'h002000); log_on = 0;
                check_rate("bus to CRAM", a, m ? (b ? 198 : 18) : (b ? 161 : 16));
                wait_v(v); log_start(); do_bus(5, 'h0000, b ? 700 : 70, 2, 23'h003000); log_on = 0;
                check_rate("bus to VSRAM", a, m ? (b ? 198 : 18) : (b ? 161 : 16));
                wait_v(v - 1); log_start(); do_fill(1, 'h3000, b ? 900 : 90, 1, 16'h6699); log_on = 0;
                check_rate("fill", a, m ? (b ? 204 : 18) : (b ? 166 : 16));
                wait_v(v); log_start(); do_copy('h1000, 'h7000, b ? 400 : 40, 1); log_on = 0;
                check_rate("copy", a, m ? (b ? 102 : 9) : (b ? 83 : 8));
            end
        end
        compare("dma_rate");
        $display("[md_vdp_dma_tb] check dma_rate done");

        // The bus goes back once the last word is pushed: with the FIFO empty to start,
        // at the slot that pops word N - 4 (two slots a VRAM word), or when the last word
        // is read if that is later, and a few clocks more (the push, then the next 68000 bus state). A fill ends at slot 2 + N after its
        // data write, a copy at slot 2N.
        phase = "dma_time";
        n_time = 0;
        worst = 0;
        for (int k = 0; k < 60; k++) begin
            int     len, cd, cost;
            longint t, e;
            if (k % 10 == 0) begin
                set_reg(12, (k % 20) ? 8'h81 : 8'h00);
                set_reg(1, (k % 30) ? 8'h54 : 8'h14);
                wait_v('h0EA);
            end
            repeat ($urandom_range(0, 30000)) @(negedge clk);
            log_start();
            cd   = (k % 3 == 0) ? 3 : (k % 3 == 1) ? 1 : 5;
            len  = $urandom_range(1, 260);
            cost = (cd == 1) ? 2 : 1;
            do_bus(cd, $urandom_range(0, 'hFFFF), len, 2, 23'($urandom));
            t = t_rel;
            e = (len > 4) ? nth_slot(t_first, (len - 4) * cost, cd != 1) : 0;
            if (len > 4) begin
                // A short transfer can end at the pace of its reads, 10 MCLK each.
                if (t_first + 64'(10 * (len - 1)) > e) e = t_first + 64'(10 * (len - 1));
                check(e > 0 && t > e && t - e <= 8, "dma_time",
                      $sformatf("code %0d, %0d words: bus back at %0d, slot at %0d", cd, len, t, e));
                if (t - e > worst) worst = t - e;
                n_time++;
            end
            log_on = 0;
            // A copy.
            log_start();
            len = $urandom_range(1, 120);
            set_reg(15, 1);
            set_dma(len, 'h1000, 8'hC0);
            cpu_wr(4, 16'h2000);
            begin
                longint t0;
                fork
                    cpu_wr(4, 16'h00C2);
                    begin
                        while (dut.r_dma == 0) @(negedge clk);
                        t0 = mclk - 1;
                    end
                join
                wait_idle();
                for (int i = 0; i < len; i++) m_byte(('hA000 + i) ^ 1, vb[('h1000 + i) ^ 1]);
                e = nth_slot(t0, 2 * len, 0);
                check(t_idle == e + 1, "dma_time", $sformatf("copy of %0d: ended at %0d, slot at %0d", len, t_idle, e));
            end
            log_on = 0;
            // A fill.
            log_start();
            len = $urandom_range(1, 200);
            set_dma(len, 0, 8'h80);
            set_cmd(6'b100001, 17'h0D000);
            begin
                longint t0;
                fork
                    cpu_wr(0, 16'h4D00);
                    begin
                        while (dut.r_fcnt == 0) @(negedge clk);
                        t0 = mclk - 1;
                    end
                join
                wait_idle();
                m_word(1, 'hD000, 16'h4D00);
                for (int i = 0; i < len; i++) m_byte(('hD001 + i) ^ 1, 8'h4D);
                e = nth_slot(t0, 2 + len, 0);
                check(t_idle == e + 1, "dma_time", $sformatf("fill of %0d: ended at %0d, slot at %0d", len, t_idle, e));
            end
            log_on = 0;
        end
        check(n_time >= 50, "dma_time", $sformatf("only %0d transfers timed", n_time));
        compare("dma_time");
        $display("[md_vdp_dma_tb] check dma_time: %0d transfers; bus back at most %0d MCLK after its slot", n_time, worst);

        phase = "dma_sat";
        set_reg(1, 8'h14);
        for (int m = 0; m < 2; m++) begin
            set_reg(12, m ? 8'h81 : 8'h00);
            set_reg(5, m ? 8'h5C : 8'h5E);
            sat_base = m ? 'hB800 : 'hBC00;
            sat_n = 0;                          // The cache keeps what the last table left
            begin
                int n;
                n = m ? 80 : 64;
                for (int i = 0; i < 80; i++) begin
                    {sat[i][0][0], sat[i][1]} = dut.r_cy[i];
                    {sat[i][2][3:0], sat[i][3][6:0]} = dut.r_csl[i];
                end
                sat_n = n;
            end
            do_bus(1, sat_base, 4 * sat_n, 2, 23'h005000 + 23'(m));
            compare("dma_sat");
            do_fill(1, sat_base + 'h21, 99, 1, 16'hC3C3);
            do_fill(1, sat_base + 'h100, 10, 8, 16'h3D00);
            compare("dma_sat");
            do_copy('h1000, sat_base + 7, 150, 1);
            do_copy('h1100, sat_base + 3, 40, 8);
            compare("dma_sat");
        end
        $display("[md_vdp_dma_tb] check dma_sat done");

        if (failures != 0) $fatal(1, "[md_vdp_dma_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_vdp_dma_tb] PASS: dma_bus, dma_hold, dma_fill, dma_copy, dma_off, dma_busy, dma_rate, dma_time, dma_sat");
        $finish;
    end : RUN

endmodule : md_vdp_dma_tb
`default_nettype wire
