//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scu_dsp_tb.sv
//  Module:      ss_scu_dsp_tb
//  Description:
//      Trace testbench for the SCU DSP (hdl/ss_scu_dsp.sv, Saturn Gate 4 step 6,
//      doc/SS_GATE4.md). It runs one program and prints a trace that
//      sw/tools/run_scu_dsp_trace.py compares with the reference model
//      (sw/tools/scu_dsp_ref.py) doing the same.
//
//      +STIM=file (written by the runner, hex words): the start address and the most
//      instructions to run; the 256 program words; the 256 data RAM words (M0-M3); the
//      number of CPU events and, for each, the instruction count it comes after and
//      its kind (1 a PPAF read, 2 a PDD read); the number of longwords to put in the
//      external memory first and, for each, its byte address and value.
//
//      The bench loads the program through PPAF (LE) and PPD and the data RAMs through
//      PDA and PDD, starts the DSP with PPAF (EX, LE) and lets it run, with 0 to
//      +CE_GAP idle clocks between i_ce clocks. The D0 port is answered as ss_cbus
//      answers (0 to +LAT clocks, ready held until an i_ce clock takes it) by a byte
//      memory in which a byte never written reads a value made from its address.
//      After each instruction (a DMA's when its transfer ends) it prints:
//        x AAAAAAA S VVVVVVVV   each external write while it ran (byte address, size,
//                               value: a 16-bit B-bus half is size 2)
//        t ...                  the registers (format as the runner's)
//        m N AA VVVVVVVV        each data RAM word that changed
//        p AA VVVVVVVV          each program RAM word that changed
//      An event prints "a VVVVVVVV" (PPAF) or "d VVVVVVVV" (PDD). When the program
//      ends, or after the most instructions (then a PPAF write of 0 stops it), the
//      bench prints "f" with a PPAF read twice (the first clears V and E) and
//      "r N AA VVVVVVVV" for every data RAM word
//      read back through PDD, then "end".
//  Date:        2026-12-17
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_scu_dsp_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int ce_gap = 0, lat = 0;
    logic ce = 1'b0;

    // register port
    logic        req = 1'b0, we = 1'b0;
    logic [1:0]  adr = '0;
    logic [31:0] wdat = '0, rdat, rd_q;
    wire         rready;
    // D0 port
    wire         d_req, d_we;
    wire  [26:0] d_adr;
    wire  [3:0]  d_be;
    wire  [31:0] d_wdat;
    logic        d_rdy = 1'b0;
    logic [31:0] d_rdat = '0;
    wire         eirq;

    ss_scu_dsp dut
    (   .i_clk(clk), .i_ce(ce), .i_rst_n(rst_n),
        .i_reg_req(req), .i_reg_adr(adr), .i_reg_we(we), .i_reg_wdat(wdat),
        .o_reg_ready(rready), .o_reg_rdat(rdat),
        .o_dma_req(d_req), .o_dma_adr(d_adr), .o_dma_we(d_we), .o_dma_be(d_be),
        .o_dma_wdat(d_wdat), .i_dma_ready(d_rdy), .i_dma_rdat(d_rdat),
        .o_end_irq(eirq));

    //-----------------------------------------------------------------------------------
    // External memory: bytes; one never written reads a value made from its address
    //-----------------------------------------------------------------------------------
    logic [7:0] mem [int unsigned];
    function automatic logic [7:0] rd8(input int unsigned a);
        logic [31:0] h;
        if (mem.exists(a)) return mem[a];
        h = a * 32'h9E37_79B1;
        return h[20:13];
    endfunction

    int unsigned m_st = 0, m_cnt = 0;
    always @(posedge clk) begin
        case (m_st)
            0: if (d_req) begin m_cnt <= $urandom_range(0, lat); m_st <= 1; end
            1: if (m_cnt == 0) begin
                   int unsigned a;
                   a = {5'd0, d_adr};
                   if (d_we) begin
                       if (d_be == 4'b1111) begin
                           for (int k = 0; k < 4; k++) mem[a + k] = d_wdat[8*(3-k) +: 8];
                           $display("x %07x 4 %08x", a, d_wdat);
                       end else if (d_be == 4'b1100) begin
                           mem[a] = d_wdat[31:24]; mem[a + 1] = d_wdat[23:16];
                           $display("x %07x 2 %08x", a, {16'd0, d_wdat[31:16]});
                       end else begin
                           mem[a + 2] = d_wdat[15:8]; mem[a + 3] = d_wdat[7:0];
                           $display("x %07x 2 %08x", a + 2, {16'd0, d_wdat[15:0]});
                       end
                   end else
                       d_rdat <= {rd8(a), rd8(a + 1), rd8(a + 2), rd8(a + 3)};
                   d_rdy <= 1'b1; m_st <= 2;
               end else m_cnt <= m_cnt - 1;
            2: if (ce) begin d_rdy <= 1'b0; m_st <= 0; end  // taken at this edge
            default: m_st <= 0;
        endcase
    end

    // the register port's read data, as the clock takes it
    always @(posedge clk) if (req && !we) rd_q <= rdat;
    logic ret_q = 1'b0;
    always @(posedge clk) ret_q <= dut.w_retire;

    task automatic reg_cycle(input logic [1:0] a, input logic w, input logic [31:0] d);
        @(negedge clk); req = 1'b1; adr = a; we = w; wdat = d;
        @(negedge clk); req = 1'b0; we = 1'b0;
    endtask

    //-----------------------------------------------------------------------------------
    // The trace
    //-----------------------------------------------------------------------------------
    logic [31:0] w_md [4][64];                  // the DUT's data RAMs
    for (genvar n = 0; n < 4; n++) begin : g_md
        for (genvar a = 0; a < 64; a++) assign w_md[n][a] = dut.g_md[n].r_m[a];
    end
    logic [31:0] sh_md [4][64];
    logic [31:0] sh_prg [256];

    task automatic print_state();
        $display("t %02x %02x %03x %02x %02x %02x %02x %08x %08x %04x%08x %04x%08x %08x %08x %03x %b%b%b%b %b%b%b %b %s",
                 dut.r_pc, dut.r_top, dut.r_lop, dut.r_ct[0], dut.r_ct[1], dut.r_ct[2],
                 dut.r_ct[3], dut.r_rx, dut.r_ry, dut.r_ph, dut.r_pl, dut.r_ach, dut.r_acl,
                 dut.r_ra0, dut.r_wa0, dut.r_tn0, dut.r_s, dut.r_z, dut.r_c, dut.r_v,
                 dut.r_e, dut.r_t0, dut.r_ex, dut.r_lps,
                 dut.r_jv ? $sformatf("%02x", dut.r_jt) : "--");
        for (int n = 0; n < 4; n++)
            for (int a = 0; a < 64; a++)
                if (w_md[n][a] !== sh_md[n][a]) begin
                    $display("m %0d %02x %08x", n, a, w_md[n][a]);
                    sh_md[n][a] = w_md[n][a];
                end
        for (int a = 0; a < 256; a++)
            if (dut.r_prg[a] !== sh_prg[a]) begin
                $display("p %02x %08x", a, dut.r_prg[a]);
                sh_prg[a] = dut.r_prg[a];
            end
    endtask

    initial begin
        string       stim;
        int          fd, n_ev, count, gap;
        logic [31:0] start, limit, v;
        int          ev_k [$], ev_t [$];
        void'($value$plusargs("CE_GAP=%d", ce_gap));
        void'($value$plusargs("LAT=%d", lat));
        if (!$value$plusargs("STIM=%s", stim)) $fatal(1, "no +STIM");
        fd = $fopen(stim, "r");
        if (fd == 0) $fatal(1, "cannot open %s", stim);
        void'($fscanf(fd, "%h %h", start, limit));
        for (int a = 0; a < 256; a++) begin void'($fscanf(fd, "%h", v)); sh_prg[a] = v; end
        for (int a = 0; a < 256; a++) begin void'($fscanf(fd, "%h", v)); sh_md[a/64][a%64] = v; end
        void'($fscanf(fd, "%h", n_ev));
        for (int i = 0; i < n_ev; i++) begin
            int k, t;
            void'($fscanf(fd, "%h %h", k, t));
            ev_k.push_back(k); ev_t.push_back(t);
        end
        void'($fscanf(fd, "%h", n_ev));
        for (int i = 0; i < n_ev; i++) begin
            int unsigned a;
            void'($fscanf(fd, "%h %h", a, v));
            for (int k = 0; k < 4; k++) mem[a + k] = v[8*(3-k) +: 8];
        end
        $fclose(fd);

        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        // load: the program from 0, then each data RAM
        reg_cycle(2'd0, 1'b1, 32'h0000_8000);
        for (int a = 0; a < 256; a++) reg_cycle(2'd1, 1'b1, sh_prg[a]);
        for (int n = 0; n < 4; n++) begin
            reg_cycle(2'd2, 1'b1, n << 6);
            for (int a = 0; a < 64; a++) reg_cycle(2'd3, 1'b1, sh_md[n][a]);
        end
        reg_cycle(2'd0, 1'b1, 32'h0001_8000 | (start & 32'hFF));

        // run
        count = 0; gap = 0;
        forever begin
            @(negedge clk);
            ce = 1'b0;
            if (ret_q) begin count++; print_state(); end
            if (!dut.r_ex && !dut.r_dbusy) break;
            if (count >= int'(limit)) break;
            while (ev_k.size() != 0 && ev_k[0] <= count) begin
                void'(ev_k.pop_front());
                if (ev_t.pop_front() == 1) begin
                    reg_cycle(2'd0, 1'b0, '0); $display("a %08x", rd_q);
                end else begin
                    reg_cycle(2'd3, 1'b0, '0); $display("d %08x", rd_q);
                end
            end
            if (gap > 0) gap--;
            else begin ce = 1'b1; gap = $urandom_range(0, ce_gap); end
        end
        ce = 1'b0;
        if (dut.r_ex) reg_cycle(2'd0, 1'b1, 32'd0);
        reg_cycle(2'd0, 1'b0, '0); $display("f %08x", rd_q);
        reg_cycle(2'd0, 1'b0, '0); $display("f %08x", rd_q);
        for (int n = 0; n < 4; n++) begin
            reg_cycle(2'd2, 1'b1, n << 6);
            for (int a = 0; a < 64; a++) begin
                reg_cycle(2'd3, 1'b0, '0); $display("r %0d %02x %08x", n, a, rd_q);
            end
        end
        $display("end %0d", count);
        $finish;
    end

    wire unused = &{1'b0, rready, eirq};
endmodule
`default_nettype wire
