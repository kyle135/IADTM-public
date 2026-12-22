//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_nvram_tb.sv
//  Module:      ip4_nvram_tb
//  Description:
//      Replays tools/nvram_vectors.py's vectors, made by the reference model, on
//      ip4_nvram: every read's byte. A K line holds the 100 Hz tick high for 100 clocks a second. Also checks that
//      the other byte lanes read 0 and are not written.
//      +VECTORS=<file>; the image and start time come from the generated files.
//
//  Date:        2026-12-21
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ip4_nvram_tb;
    `include "ip4_nvram_params.svh"

    logic        clk = 1'b0, rst_n = 1'b0, tick = 1'b0;
    logic        wr = 1'b0, rd = 1'b0;
    logic [10:0] adr = '0;
    logic [3:0]  be = 4'b0001;
    logic [31:0] wdat = '0, rdat;
    int          errors = 0, reads = 0, seconds = 0;

    always #5 clk = ~clk;

    ip4_nvram #(.INIT_FILE("nvram.hex"), .INIT_TIME(TB_INIT_TIME)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_tick_100hz(tick),
        .i_wr(wr), .i_rd(rd), .i_adr(adr), .i_be(be), .i_wdat(wdat), .o_rdat(rdat));

    task automatic fail(input string what);
        errors++;
        if (errors <= 10) $display("FAIL: %s", what);
    endtask

    task automatic access(input logic write, input int n, input logic [7:0] v, input logic [3:0] lanes);
        adr = n[10:0]; be = lanes; wr = write; rd = !write;
        wdat = {v, v, v, v};
        @(posedge clk); #1;
        wr = 1'b0; rd = 1'b0;
    endtask

    initial begin
        string path, kind;
        int    fd, a1, a2;
        if (!$value$plusargs("VECTORS=%s", path)) $fatal(1, "+VECTORS=<file> missing");
        fd = $fopen(path, "r");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        repeat (2) @(posedge clk);
        #1 rst_n = 1'b1;
        while ($fscanf(fd, "%s", kind) == 1) begin
            case (kind)
                "W": begin void'($fscanf(fd, "%h %h", a1, a2)); access(1'b1, a1, 8'(a2), 4'b0001); end
                "R": begin
                    void'($fscanf(fd, "%h %h", a1, a2));
                    access(1'b0, a1, 8'h00, 4'b0001);
                    reads++;
                    if (rdat !== {8'(a2), 24'd0})
                        fail($sformatf("read %03x: %08x, model %02x", a1, rdat, 8'(a2)));
                end
                "K": begin
                    void'($fscanf(fd, "%h", a1));
                    seconds += a1;
                    tick = 1'b1; repeat (100 * a1) @(posedge clk); #1 tick = 1'b0;
                end
                default: $fatal(1, "bad vector line '%s'", kind);
            endcase
        end
        $fclose(fd);

        // Lanes 1-3: read 0, written nowhere
        access(1'b0, 'h123, 8'h00, 4'b0001);
        a1 = rdat;
        access(1'b1, 'h123, 8'h5A, 4'b1110);
        access(1'b0, 'h123, 8'h00, 4'b1110);
        if (rdat !== 32'd0) fail($sformatf("lanes 1-3 read %08x", rdat));
        access(1'b0, 'h123, 8'h00, 4'b0001);
        if (rdat !== a1) fail("a write of lanes 1-3 changed the byte");

        if (errors == 0)
            $display("[ip4_nvram_tb] RESULT: PASS %0d reads checked against ip4sim.py, %0d seconds run",
                     reads, seconds);
        else
            $display("[ip4_nvram_tb] RESULT: FAIL %0d error(s)", errors);
        $finish;
    end
endmodule
`default_nettype wire
