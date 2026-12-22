//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_vme_tb.sv
//  Module:      ip4_vme_tb
//  Description:
//      Replays tools/vme_vectors.py's vectors, made by the reference model, on ip4_vme with
//      ip4_mem behind it: pipelined AHB transfers with idle gaps, their data, error
//      responses and mailbox pulses, and the RAM at the end. A second DMA master in the
//      SCSI's place writes and reads its own 4 KB at the top of RAM all the while.
//      +VECTORS=<file>
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ip4_vme_tb;
    localparam int RAM = 8 << 20;
    localparam int BG  = RAM - 'h1000;

    logic        clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        HSEL = 1'b0, HWRITE = 1'b0, HREADY, HRESP;
    logic [1:0]  HTRANS = 2'b00;
    logic [2:0]  HSIZE = 3'd0;
    logic [31:0] HADDR = '0, HWDATA = '0, HRDATA;
    logic [3:0]  HWSTRB = '0;
    logic        sla = 1'b0, mail, err;
    logic [31:0] err_adr, err_last = '0;
    logic        s_req = 1'b0, s_we = 1'b0, s_ack;
    logic [27:0] s_adr = '0;
    logic [7:0]  s_wdat = '0, s_rdat;
    logic        d_req, d_we, d_ack;
    logic [27:0] d_adr;
    logic [7:0]  d_wdat, d_rdat;
    logic        mem_req, mem_we, mem_ack = 1'b0;
    logic [22:2] mem_adr;
    logic [3:0]  mem_be;
    logic [31:0] mem_wdat, mem_rdat = '0;

    ip4_vme #(.RAM_BYTES(RAM)) dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_HSEL(HSEL), .i_HADDR(HADDR), .i_HTRANS(HTRANS), .i_HWRITE(HWRITE), .i_HSIZE(HSIZE),
        .i_HWDATA(HWDATA), .i_HWSTRB(HWSTRB), .i_HREADY(HREADY),
        .o_HRDATA(HRDATA), .o_HREADYOUT(HREADY), .o_HRESP(HRESP),
        .i_cfg_sla(sla), .o_mail(mail), .o_err(err), .o_err_adr(err_adr),
        .i_scsi_req(s_req), .i_scsi_we(s_we), .i_scsi_adr(s_adr), .i_scsi_wdat(s_wdat),
        .o_scsi_ack(s_ack), .o_scsi_rdat(s_rdat),
        .o_dma_req(d_req), .o_dma_we(d_we), .o_dma_adr(d_adr), .o_dma_wdat(d_wdat),
        .i_dma_ack(d_ack), .i_dma_rdat(d_rdat));

    ip4_mem #(.RAM_BYTES(RAM)) u_mem (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_HSEL(1'b0), .i_HADDR(32'd0), .i_HTRANS(2'b00), .i_HWRITE(1'b0), .i_HSIZE(3'd0),
        .i_HWDATA(32'd0), .i_HWSTRB(4'd0), .i_HREADY(HREADY),
        .o_HRDATA(), .o_HREADYOUT(), .o_HRESP(),
        .i_cfg_bad(1'b0), .i_cfg_rpar(1'b0), .o_par_err(), .o_par_bits(), .o_par_adr(),
        .i_dma_req(d_req), .i_dma_we(d_we), .i_dma_adr(d_adr), .i_dma_wdat(d_wdat),
        .o_dma_ack(d_ack), .o_dma_rdat(d_rdat),
        .o_mem_req(mem_req), .o_mem_we(mem_we), .o_mem_adr(mem_adr), .o_mem_be(mem_be),
        .o_mem_wdat(mem_wdat), .o_mem_wbad(),
        .i_mem_ack(mem_ack), .i_mem_rdat(mem_rdat), .i_mem_rbad(4'd0));

    int errors = 0;
    task automatic fail(input string what);
        errors++;
        if (errors <= 10) $display("FAIL @%0t: %s", $time, what);
    endtask

    // Memory: zero at power-on, answers 1-4 clocks after a request
    logic [31:0] mem_d [0:RAM/4-1];
    int          wait_n = 0;
    initial foreach (mem_d[i]) mem_d[i] = '0;
    always @(posedge clk) begin
        if (mem_ack) mem_ack <= 1'b0;
        else if (mem_req) begin
            if (wait_n == 0) begin
                for (int n = 0; n < 4; n++)
                    if (mem_we && mem_be[n]) mem_d[mem_adr][8*n +: 8] <= mem_wdat[8*n +: 8];
                mem_rdat <= mem_d[mem_adr];
                mem_ack  <= 1'b1;
                wait_n    = $urandom_range(0, 3);
            end else wait_n--;
        end
    end

    typedef struct { string k; logic [31:0] adr; int size; logic [31:0] data; } op_t;
    op_t ops[$], finals[$];
    int  reads = 0, writes = 0, berrs = 0, mails = 0, bg_checks = 0, pulses = 0;
    int  werrs = 0, err_pulses = 0;

    initial begin
        string path, k;
        int fd, a, b, c;
        if (!$value$plusargs("VECTORS=%s", path)) $fatal(1, "+VECTORS=<file> missing");
        fd = $fopen(path, "r");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        while ($fscanf(fd, "%s", k) == 1) begin
            op_t o;
            o.k = k; o.size = 4; o.data = 0;
            case (k)
                "C":                begin void'($fscanf(fd, "%h", a)); o.adr = a; end
                "F":                begin void'($fscanf(fd, "%h %h", a, b)); o.adr = a; o.data = b; end
                "W", "R", "B", "X", "E": begin void'($fscanf(fd, "%h %h %h", a, b, c)); o.adr = a; o.size = b; o.data = c; end
                default:            $fatal(1, "bad vector line '%s'", k);
            endcase
            if (k == "F") finals.push_back(o); else ops.push_back(o);
        end
        $fclose(fd);
    end

    function automatic int shift_of(input op_t o);
        return 8 * (4 - o.size - int'(o.adr[1:0]));
    endfunction
    function automatic logic is_write(input op_t o);
        return o.k == "W" || o.k == "B" || o.k == "E";
    endfunction

    int   ip = 0;
    op_t  apo, dpo;
    logic ap_v = 1'b0, dp_v = 1'b0, done = 1'b0;
    logic prev_ready = 1'b1, prev_resp = 1'b0;
    logic [7:0] bg_val [int];

    always @(posedge clk) if (rst_n && !done) begin
        if (mail) pulses++;
        if (err) begin err_pulses++; err_last = err_adr; end
        if (HREADY) begin
            if (dp_v) begin
                if (dpo.k == "X") begin
                    if (!(HRESP && prev_resp && !prev_ready))
                        fail($sformatf("%08x: no two-clock error response", dpo.adr));
                    berrs++;
                end else if (HRESP) fail($sformatf("%s %08x: error response", dpo.k, dpo.adr));
                if (dpo.k == "R") begin
                    automatic logic [31:0] v = (HRDATA >> shift_of(dpo)) &
                                     ((dpo.size == 4) ? 32'hFFFF_FFFF : (32'd1 << (8 * dpo.size)) - 1);
                    if (v !== dpo.data) fail($sformatf("read %08x size %0d: %08x, model %08x", dpo.adr, dpo.size, v, dpo.data));
                    reads++;
                end
                if (dpo.k == "W") writes++;
                if (dpo.k == "B") mails++;
                if (pulses != int'(dpo.k == "B")) fail($sformatf("%s %08x: %0d mailbox pulses", dpo.k, dpo.adr, pulses));
                if (err_pulses != int'(dpo.k == "E")) fail($sformatf("%s %08x: %0d write error pulses", dpo.k, dpo.adr, err_pulses));
                if (dpo.k == "E") begin
                    if (err_last !== {dpo.adr[31:2], 2'b00}) fail($sformatf("write error at %08x: address %08x", dpo.adr, err_last));
                    werrs++;
                end
                pulses     = 0;
                err_pulses = 0;
            end
            dp_v = ap_v;
            dpo  = apo;
            HWDATA <= (dp_v && is_write(dpo)) ? (dpo.data << shift_of(dpo)) : 32'hDEAD_BEEF;
            HWSTRB <= (dp_v && is_write(dpo)) ? (4'((1 << dpo.size) - 1) << (shift_of(dpo) / 8)) : 4'b0000;
            ap_v = 1'b0;
            if (ip < ops.size() && ops[ip].k != "C" && $urandom_range(0, 3) != 0) begin
                apo  = ops[ip++];
                ap_v = 1'b1;
            end else if (ip < ops.size() && ops[ip].k == "C" && !dp_v) begin
                sla <= ops[ip++].adr[0];
            end
            // While idle, the select or the transfer type may still be active, not both
            HSEL   <= ap_v || ($urandom_range(0, 1) == 0);
            HTRANS <= ap_v ? 2'b10 : 2'b00;
            HADDR  <= !ap_v ? $urandom : (apo.size == 3) ? {apo.adr[31:2], 2'b00} : apo.adr;
            HWRITE <= ap_v && is_write(apo);
            HSIZE  <= (apo.size >= 3) ? 3'd2 : (apo.size == 2) ? 3'd1 : 3'd0;
        end
        prev_ready = HREADY;
        prev_resp  = HRESP;

        // The SCSI's side
        if (s_req && s_ack) begin
            if (!s_we) begin
                if (s_rdat !== bg_val[int'(s_adr)]) fail($sformatf("SCSI DMA read %07x", s_adr));
                bg_checks++;
            end
            s_req <= 1'b0;
        end else if (!s_req && $urandom_range(0, 2) == 0) begin
            automatic int adr = BG + $urandom_range(0, 255);
            s_req <= 1'b1;
            s_adr <= 28'(adr);
            s_we  <= 1'b0;
            if (!bg_val.exists(adr) || $urandom_range(0, 1) == 0) begin
                bg_val[adr] = 8'($urandom);
                s_we   <= 1'b1;
                s_wdat <= bg_val[adr];
            end
        end
        if (ip >= ops.size() && !ap_v && !dp_v) done = 1'b1;
    end

    initial begin
        repeat (3) @(posedge clk);
        #1 rst_n = 1'b1;
        fork
            wait (done);
            begin repeat (5_000_000) @(posedge clk); fail("timed out"); end
        join_any
        repeat (20) @(posedge clk);
        foreach (finals[i])
            if (mem_d[finals[i].adr[22:2]] !== finals[i].data)
                fail($sformatf("RAM %07x: %08x, model %08x", finals[i].adr, mem_d[finals[i].adr[22:2]], finals[i].data));
        if (reads == 0 || writes == 0 || berrs == 0 || werrs == 0 || mails == 0 || bg_checks == 0) fail("a kind of access never ran");
        if (errors == 0)
            $display("[ip4_vme_tb] RESULT: PASS %0d reads, %0d writes, %0d read bus errors, %0d write errors, %0d mailbox writes, %0d RAM words checked against ip4sim.py; %0d SCSI DMA reads",
                     reads, writes, berrs, werrs, mails, finals.size(), bg_checks);
        else
            $display("[ip4_vme_tb] RESULT: FAIL %0d error(s)", errors);
        $finish;
    end
endmodule
`default_nettype wire
