//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_mem_tb.sv
//  Module:      ip4_mem_tb
//  Description:
//      Replays tools/mem_vectors.py's vectors, made by the reference model, on ip4_mem:
//      CPU loads and stores as pipelined AHB-Lite transfers (address phase of the next in
//      the data phase of the last, with random idle clocks), CPU config changes and DMA
//      bytes. Checks every read's value, every parity error (the two-clock AHB error
//      response and o_par_bits/o_par_adr) and that no other read errs. The memory answers
//      after 1-4 clocks. A background DMA stream writes and reads back its own region,
//      0x7F_0000-0x7F_FFFF, competing with the CPU for the memory. +VECTORS=<file>.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ip4_mem_tb;
    localparam int RAM = 8 << 20;
    localparam int BG  = 32'h7F0000;

    logic        clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // AHB
    logic        HSEL = 1'b0, HWRITE = 1'b0;
    logic [1:0]  HTRANS = 2'b00;
    logic [2:0]  HSIZE = 3'd0;
    logic [31:0] HADDR = '0, HWDATA = '0, HRDATA;
    logic [3:0]  HWSTRB = '0;
    logic        HREADY, HRESP;
    logic        cfg_bad = 1'b0, cfg_rpar = 1'b0;
    logic        par_err;
    logic [7:0]  par_bits;
    logic [31:0] par_adr;
    // DMA
    logic        dma_req = 1'b0, dma_we = 1'b0, dma_ack;
    logic [27:0] dma_adr = '0;
    logic [7:0]  dma_wdat = '0, dma_rdat;
    // Memory
    logic        mem_req, mem_we, mem_ack = 1'b0;
    logic [22:2] mem_adr;
    logic [3:0]  mem_be, mem_wbad, mem_rbad = '0;
    logic [31:0] mem_wdat, mem_rdat = '0;

    ip4_mem #(.RAM_BYTES(RAM)) dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_HSEL(HSEL), .i_HADDR(HADDR), .i_HTRANS(HTRANS), .i_HWRITE(HWRITE), .i_HSIZE(HSIZE),
        .i_HWDATA(HWDATA), .i_HWSTRB(HWSTRB), .i_HREADY(HREADY),
        .o_HRDATA(HRDATA), .o_HREADYOUT(HREADY), .o_HRESP(HRESP),
        .i_cfg_bad(cfg_bad), .i_cfg_rpar(cfg_rpar),
        .o_par_err(par_err), .o_par_bits(par_bits), .o_par_adr(par_adr),
        .i_dma_req(dma_req), .i_dma_we(dma_we), .i_dma_adr(dma_adr), .i_dma_wdat(dma_wdat),
        .o_dma_ack(dma_ack), .o_dma_rdat(dma_rdat),
        .o_mem_req(mem_req), .o_mem_we(mem_we), .o_mem_adr(mem_adr), .o_mem_be(mem_be),
        .o_mem_wdat(mem_wdat), .o_mem_wbad(mem_wbad),
        .i_mem_ack(mem_ack), .i_mem_rdat(mem_rdat), .i_mem_rbad(mem_rbad));

    int errors = 0;
    task automatic fail(input string what);
        errors++;
        if (errors <= 10) $display("FAIL @%0t: %s", $time, what);
    endtask

    //-----------------------------------------------------------------------------------
    // Memory: 36-bit words, zero at power-on, answers 1-4 clocks after a request
    //-----------------------------------------------------------------------------------
    logic [31:0] mem_d [int];
    logic [3:0]  mem_b [int];
    int          wait_n = 0;
    always @(posedge clk) begin
        if (mem_ack) begin
            mem_ack <= 1'b0;
        end else if (mem_req) begin
            if (wait_n == 0) begin
                automatic int w = int'(mem_adr);
                automatic logic [31:0] d = mem_d.exists(w) ? mem_d[w] : 32'd0;
                automatic logic [3:0]  b = mem_b.exists(w) ? mem_b[w] : 4'd0;
                if (mem_we) begin
                    for (int n = 0; n < 4; n++)
                        if (mem_be[n]) begin
                            d[8*n +: 8] = mem_wdat[8*n +: 8];
                            b[n]        = mem_wbad[n];
                        end
                    mem_d[w] = d;
                    mem_b[w] = b;
                end
                mem_rdat <= d;
                mem_rbad <= b;
                mem_ack  <= 1'b1;
                wait_n    = $urandom_range(0, 3);
            end else begin
                wait_n--;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Vectors
    //-----------------------------------------------------------------------------------
    typedef struct { string k; int adr; int size; int data; int bits; int eadr; } op_t;
    op_t ops[$];
    int  reads = 0, perrs = 0, dmas = 0, bg_checks = 0;

    initial begin
        string path, k;
        int fd, a, b, c, d;
        if (!$value$plusargs("VECTORS=%s", path)) $fatal(1, "+VECTORS=<file> missing");
        fd = $fopen(path, "r");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        while ($fscanf(fd, "%s", k) == 1) begin
            op_t o;
            o.k = k; o.adr = 0; o.size = 0; o.data = 0; o.bits = 0; o.eadr = 0;
            case (k)
                "W", "R": begin void'($fscanf(fd, "%h %h %h", a, b, c)); o.adr = a; o.size = b; o.data = c; end
                "E":      begin void'($fscanf(fd, "%h %h %h %h", a, b, c, d)); o.adr = a; o.size = b; o.bits = c; o.eadr = d; end
                "C":      begin void'($fscanf(fd, "%h %h", a, b)); o.adr = a; o.size = b; end
                "DW", "DR": begin void'($fscanf(fd, "%h %h", a, b)); o.adr = a; o.data = b; end
                default:  $fatal(1, "bad vector line '%s'", k);
            endcase
            ops.push_back(o);
        end
        $fclose(fd);
    end

    function automatic int shift_of(input op_t o);
        return 8 * (4 - o.size - (o.adr & 3));
    endfunction
    function automatic logic [3:0] strb_of(input op_t o);
        logic [3:0] s = (o.size == 1) ? 4'b0001 : (o.size == 2) ? 4'b0011 : 4'b1111;
        return s << (shift_of(o) / 8);
    endfunction
    function automatic logic is_ahb(input op_t o);
        return o.k == "W" || o.k == "R" || o.k == "E";
    endfunction

    // Parity reports, in order
    logic [39:0] par_q[$];
    always @(posedge clk) if (par_err) par_q.push_back({par_bits, par_adr});

    //-----------------------------------------------------------------------------------
    // The master: AHB pipeline, config changes and DMA in vector order, background DMA
    //-----------------------------------------------------------------------------------
    int   ip = 0;
    op_t  ap, dp;
    logic ap_v = 1'b0, dp_v = 1'b0;
    logic prev_ready = 1'b1, prev_resp = 1'b0;
    logic fg_dma = 1'b0, bg_dma = 1'b0, done = 1'b0;
    logic [7:0]  bg_val  [int];             // background region: what was written
    int          bg_adr;

    always @(posedge clk) if (rst_n && !done) begin
        // DMA in progress
        if (dma_req && dma_ack) begin
            dma_req <= 1'b0;
            if (fg_dma) begin
                if (ops[ip].k == "DR" && dma_rdat !== 8'(ops[ip].data))
                    fail($sformatf("DMA read %07x: %02x, model %02x", ops[ip].adr, dma_rdat, 8'(ops[ip].data)));
                dmas++;
                ip++;
                fg_dma = 1'b0;
            end else begin
                if (!dma_we) begin
                    if (dma_rdat !== bg_val[bg_adr]) fail($sformatf("background DMA %07x", bg_adr));
                    bg_checks++;
                end
                bg_dma = 1'b0;
            end
        end

        if (HREADY) begin
            // The data phase ends
            if (dp_v) begin
                if (dp.k == "E") begin
                    if (!(HRESP && prev_resp && !prev_ready))
                        fail($sformatf("read %07x: no two-clock error response", dp.adr));
                    if (par_q.size() != 1 || par_q[0] !== {8'(dp.bits), dp.eadr})
                        fail($sformatf("read %07x: parity report %p, model %02x %08x", dp.adr, par_q, 8'(dp.bits), dp.eadr));
                    par_q.delete();
                    perrs++;
                end else begin
                    if (HRESP) fail($sformatf("%s %07x: error response", dp.k, dp.adr));
                    if (par_q.size() != 0) fail($sformatf("%s %07x: parity report", dp.k, dp.adr));
                    if (dp.k == "R") begin
                        automatic logic [31:0] v = (HRDATA >> shift_of(dp)) &
                                         ((dp.size == 4) ? 32'hFFFF_FFFF : (32'd1 << (8 * dp.size)) - 1);
                        if (v !== dp.data) fail($sformatf("read %07x size %0d: %08x, model %08x", dp.adr, dp.size, v, dp.data));
                        reads++;
                    end
                end
            end
            dp_v = ap_v;
            dp   = ap;
            HWDATA <= (dp_v && dp.k == "W") ? (dp.data << shift_of(dp)) : 32'hDEAD_BEEF;
            HWSTRB <= (dp_v && dp.k == "W") ? strb_of(dp) : 4'b0000;
            ap_v = 1'b0;
            if (ip < ops.size() && !fg_dma && is_ahb(ops[ip]) && $urandom_range(0, 3) != 0) begin
                ap   = ops[ip++];
                ap_v = 1'b1;
            end
            HSEL   <= ap_v;
            HTRANS <= ap_v ? 2'b10 : 2'b00;
            HADDR  <= ap_v ? ap.adr : $urandom;
            HWRITE <= ap_v && ap.k == "W";
            HSIZE  <= (ap.size == 4) ? 3'd2 : (ap.size == 2) ? 3'd1 : 3'd0;

            // Config changes and DMA in order: once the pipeline is empty
            if (!ap_v && !dp_v && ip < ops.size() && !is_ahb(ops[ip]) && !fg_dma && !dma_req) begin
                if (ops[ip].k == "C") begin
                    cfg_bad  <= ops[ip].adr[0];
                    cfg_rpar <= ops[ip].size[0];
                    ip++;
                end else begin
                    fg_dma = 1'b1;
                    dma_req  <= 1'b1;
                    dma_we   <= ops[ip].k == "DW";
                    dma_adr  <= ops[ip].adr;
                    dma_wdat <= ops[ip].data;
                end
            end
        end
        // Background DMA, when the port is free
        if (!dma_req && !fg_dma && !bg_dma && $urandom_range(0, 2) == 0 &&
            !(ip < ops.size() && !is_ahb(ops[ip]))) begin
            bg_adr = BG + $urandom_range(0, 255);
            bg_dma = 1'b1;
            dma_req <= 1'b1;
            dma_adr <= bg_adr;
            if (!bg_val.exists(bg_adr) || $urandom_range(0, 1) == 0) begin
                bg_val[bg_adr] = 8'($urandom);
                dma_we   <= 1'b1;
                dma_wdat <= bg_val[bg_adr];
            end else begin
                dma_we <= 1'b0;
            end
        end
        prev_ready = HREADY;
        prev_resp  = HRESP;
        if (ip >= ops.size() && !ap_v && !dp_v && !dma_req) done = 1'b1;
    end

    initial begin
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        fork
            wait (done);
            begin repeat (5_000_000) @(posedge clk); fail("timed out"); end
        join_any
        repeat (4) @(posedge clk);
        if (par_q.size() != 0) fail("parity report left over");
        if (errors == 0)
            $display("[ip4_mem_tb] RESULT: PASS %0d ops, %0d reads, %0d parity errors, %0d DMA bytes checked against ip4sim.py; %0d background DMA reads",
                     ops.size(), reads, perrs, dmas, bg_checks);
        else
            $display("[ip4_mem_tb] RESULT: FAIL %0d error(s)", errors);
        $finish;
    end
endmodule
`default_nettype wire
