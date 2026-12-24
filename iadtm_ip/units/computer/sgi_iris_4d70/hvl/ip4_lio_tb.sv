//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_lio_tb.sv
//  Module:      ip4_lio_tb
//  Description:
//      Replays tools/lio_vectors.py's vectors, made by the reference model, on ip4_lio:
//      every read's value, the CPU config and the CPU interrupt lines after each step.
//      Then a directed check of interrupt 5 from i_err, which the vectors raise only with a VME write.
//      +VECTORS=<file>; the PROM contents come from the generated `ip4_lio_params.svh`.
//
//  Date:        2026-12-21
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ip4_lio_tb;
    `include "ip4_lio_params.svh"

    logic        clk = 1'b0, rst_n = 1'b0, soft_rst = 1'b0;
    logic        wr = 1'b0, rd = 1'b0;
    logic [21:2] adr = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0, rdat;
    logic [2:0]  duart_n = 3'b111;
    logic        scsi = 1'b1, mail = 1'b0, acfail_n = 1'b1;
    logic [1:0]  timer = 2'b00;
    logic        par_err = 1'b0, err = 1'b0;
    logic [7:0]  par_bits = '0;
    logic [31:0] par_adr = '0, err_adr = '0;
    logic [5:0]  hw;
    logic [15:0] cpucfg;
    logic        sysreset, scsi_rst;
    int          errors = 0, steps = 0, reads = 0;

    always #5 clk = ~clk;

    ip4_lio #(.SYSID_PROM(TB_SYSID_PROM), .ID_PROM(TB_ID_PROM)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_soft_rst(soft_rst),
        .i_wr(wr), .i_rd(rd), .i_adr(adr), .i_be(be), .i_wdat(wdat), .o_rdat(rdat),
        .i_duart_irq_n(duart_n), .i_scsi_irq(scsi), .i_mail(mail), .i_acfail_n(acfail_n),
        .i_timer_out(timer), .i_par_err(par_err), .i_par_bits(par_bits), .i_par_adr(par_adr),
        .i_err(err), .i_err_adr(err_adr), .i_no_fpu(TB_NO_FPU), .i_switches(TB_SWITCHES),
        .o_hw_irq(hw), .o_cpucfg(cpucfg), .o_sysreset(sysreset), .o_scsi_rst(scsi_rst));

    function automatic logic [3:0] lanes(input int o, input int size);
        return (size == 4) ? 4'b1111 : (size == 2) ? (4'b0011 << o) : (4'b0001 << o);
    endfunction

    // big-endian: the value of an access of `size` bytes at offset o
    function automatic logic [31:0] extract(input logic [31:0] w, input int o, input int size);
        return (size == 4) ? w : (size == 2) ? 32'(w[31 - 8 * o -: 16]) : 32'(w[31 - 8 * o -: 8]);
    endfunction

    function automatic logic [31:0] place(input logic [31:0] v, input int o, input int size);
        return (size == 4) ? v : (size == 2) ? (v[15:0] << (16 - 8 * o)) : (v[7:0] << (24 - 8 * o));
    endfunction

    task automatic fail(input string what);
        errors++;
        if (errors <= 10) $display("FAIL step %0d: %s", steps, what);
    endtask

    task automatic access(input logic write, input int off, input int size, input logic [31:0] v);
        adr  = off[21:2];
        be   = lanes(off & 3, size);
        wdat = place(v, off & 3, size);
        wr   = write;
        rd   = !write;
        #1;
        if (!write) begin
            reads++;
            if (extract(rdat, off & 3, size) !== v)
                fail($sformatf("read %06x size %0d: %08x, model %08x", off, size,
                               extract(rdat, off & 3, size), v));
        end
        @(posedge clk); #1;
        wr = 1'b0; rd = 1'b0;
        if (!write && (off == 'h280004) && !scsi_rst) fail("no SCSI reset after its read");
    endtask

    initial begin
        string path, kind;
        int    fd, a1, a2, a3;
        if (!$value$plusargs("VECTORS=%s", path)) $fatal(1, "+VECTORS=<file> missing");
        fd = $fopen(path, "r");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        repeat (2) @(posedge clk);
        #1 rst_n = 1'b1;
        while ($fscanf(fd, "%s", kind) == 1) begin
            case (kind)
                "W", "R": begin
                    void'($fscanf(fd, "%h %h %h", a1, a2, a3));
                    access(kind == "W", a1, a2, a3);
                    if (sysreset) begin                  // SIN: the model's next line is S
                        void'($fscanf(fd, "%s", kind));
                        if (kind != "S") fail("o_sysreset without SIN in the model");
                        soft_rst = 1'b1; @(posedge clk); #1 soft_rst = 1'b0;
                        continue;
                    end
                end
                "S": fail("the model reset the board, ip4_lio gave no o_sysreset");
                "D": begin
                    void'($fscanf(fd, "%h %h %h", a1, a2, a3));
                    duart_n = a1; scsi = a2; acfail_n = a3; #1;
                end
                "T": begin
                    void'($fscanf(fd, "%h", a1));
                    timer[a1] = 1'b1; @(posedge clk); #1 timer[a1] = 1'b0; @(posedge clk); #1;
                end
                "E": begin
                    void'($fscanf(fd, "%h", a1));
                    err = 1'b1; err_adr = a1; @(posedge clk); #1 err = 1'b0;
                end
                "M": begin mail = 1'b1; @(posedge clk); #1 mail = 1'b0; end
                "P": begin
                    void'($fscanf(fd, "%h %h", a1, a2));
                    par_bits = a1; par_adr = a2; par_err = 1'b1;
                    @(posedge clk); #1 par_err = 1'b0;
                end
                "C": begin
                    void'($fscanf(fd, "%h %h", a1, a2));
                    steps++;
                    if (hw !== 6'(a1)) fail($sformatf("interrupts %b, model %b", hw, 6'(a1)));
                    if (cpucfg !== 16'(a2)) fail($sformatf("cpucfg %04x, model %04x", cpucfg, 16'(a2)));
                end
                default: $fatal(1, "bad vector line '%s'", kind);
            endcase
        end
        $fclose(fd);

        // Interrupt 5: i_err latches it and the address. Any read of the error address
        // acknowledges it (as the model does); only a word read returns the address.
        err_adr = 32'h1234_5678; err = 1'b1; @(posedge clk); #1 err = 1'b0;
        if (!hw[5]) fail("i_err did not raise interrupt 5");
        access(1'b0, 'h240000, 2, 0);
        if (hw[5]) fail("a halfword read did not acknowledge interrupt 5");
        err = 1'b1; @(posedge clk); #1 err = 1'b0;
        access(1'b0, 'h240000, 4, 32'h1234_5678);
        if (hw[5]) fail("the word read did not acknowledge interrupt 5");

        if (errors == 0)
            $display("[ip4_lio_tb] RESULT: PASS %0d steps, %0d reads checked against ip4sim.py", steps, reads);
        else
            $display("[ip4_lio_tb] RESULT: FAIL %0d error(s)", errors);
        $finish;
    end
endmodule
`default_nettype wire
