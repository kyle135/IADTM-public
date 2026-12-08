//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tang_sdram_tb.sv
//  Module:      tang_sdram_tb
//  Target:      tang_sdram (Sipeed TANG SDRAM V1.1 wrapper)
//
//  Description:
//      Directed bench for tang_sdram against sdram_model, the behavioral SDRAM with
//      protocol and timing checks from the GX150 board benches
//      (iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/hvl/sdram_model.sv), at 50 MHz,
//      CAS 2, BURST_LEN 1. It checks:
//        - JEDEC init completes;
//        - write and read back at the first and last halfword, and one address in each
//          bank;
//        - the die select: two addresses that differ only in column bit 9 hold separate
//          data, and the column command drives that bit on o_sdram_a[9] with
//          auto-precharge (o_sdram_a[10]) set;
//        - a byte-masked write changes only its byte, and drives o_sdram_ldm/o_sdram_udm;
//        - the data is still there after 40 us of AUTO REFRESH;
//        - the model saw no protocol or timing violation.
//      The bench prints one [PASS]/[FAIL] line per check and RESULT: PASS or FAIL.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module tang_sdram_tb;

    localparam int  CLK_HZ = 50_000_000;
    localparam real PERIOD = 1.0e9 / CLK_HZ;

    logic clk   = 1'b0;  always #(PERIOD / 2.0) clk = ~clk;
    logic rst_n = 1'b0;

    logic        i_cmd_valid = 1'b0, i_cmd_write = 1'b0;
    logic [24:0] i_cmd_addr  = '0;
    logic [15:0] i_cmd_wdata = '0;
    logic [ 1:0] i_cmd_wstrb = 2'b11;
    wire         o_cmd_ready, o_rsp_valid, o_rd_valid, o_init_done, o_busy;
    wire  [ 0:0] o_wr_beat, o_rd_beat;
    wire  [15:0] o_rsp_rdata, o_rd_data;

    wire         sd_clk, sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n, sd_ldm, sd_udm;
    wire  [ 1:0] sd_ba;
    wire  [12:0] sd_a;
    wire  [15:0] sd_d;
    wire  [15:0] m_dq;
    wire         m_oe;

    assign sd_d = m_oe ? m_dq : 16'bz;

    tang_sdram #(.CLK_HZ(CLK_HZ)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_cmd_valid(i_cmd_valid), .i_cmd_write(i_cmd_write), .i_cmd_addr(i_cmd_addr),
        .i_cmd_wdata(i_cmd_wdata), .i_cmd_wstrb(i_cmd_wstrb), .i_cmd_len(1'b0),
        .o_cmd_ready(o_cmd_ready), .o_wr_beat(o_wr_beat),
        .o_rsp_valid(o_rsp_valid), .o_rsp_rdata(o_rsp_rdata),
        .o_rd_valid(o_rd_valid), .o_rd_beat(o_rd_beat), .o_rd_data(o_rd_data),
        .o_init_done(o_init_done), .o_busy(o_busy),
        .o_sdram_clk(sd_clk), .o_sdram_cs0_n(sd_cs_n), .o_sdram_ras_n(sd_ras_n),
        .o_sdram_cas_n(sd_cas_n), .o_sdram_we_n(sd_we_n), .o_sdram_ldm(sd_ldm),
        .o_sdram_udm(sd_udm), .o_sdram_ba(sd_ba), .o_sdram_a(sd_a), .io_sdram_d(sd_d));

    // The module ties CKE high. The model times its power-up wait from a CKE rising edge,
    // so raise it as the supply comes up rather than holding a constant.
    logic cke = 1'b0;
    initial #1 cke = 1'b1;

    int n_viol, n_act, n_read, n_write, n_ref, n_wbeat;
    sdram_model #(.COL_BITS(10), .NAME("tang_sdram")) u_sdram (
        .clk(sd_clk), .cke(cke), .cs_n(sd_cs_n), .ras_n(sd_ras_n), .cas_n(sd_cas_n),
        .we_n(sd_we_n), .ldqm(sd_ldm), .udqm(sd_udm), .ba(sd_ba), .a(sd_a),
        .dq_in(sd_d), .ctl_oe(u_dut.u_ctrl.r_dq_oe), .dq_out(m_dq), .dq_oe(m_oe),
        .n_viol(n_viol), .n_act(n_act), .n_read(n_read), .n_write(n_write), .n_ref(n_ref),
        .n_wbeat(n_wbeat));

    //-----------------------------------------------------------------------------------
    // Pin monitor: the A bus and DQM at the last READ/WRITE (CS, CAS low; RAS high)
    //-----------------------------------------------------------------------------------
    logic [12:0] col_a;
    logic [ 1:0] col_dqm;
    always @(posedge sd_clk)
        if (!sd_cs_n && sd_ras_n && !sd_cas_n) begin
            col_a   <= sd_a;
            col_dqm <= {sd_udm, sd_ldm};
        end

    //-----------------------------------------------------------------------------------
    // Checks
    //-----------------------------------------------------------------------------------
    int n_pass = 0, n_fail = 0;

    task automatic chk(input string name, input logic ok);
        if (ok) begin n_pass++; $display("[PASS] %s", name); end
        else    begin n_fail++; $display("[FAIL] %s", name); end
    endtask

    // One command; returns the read data (or 0 for a write).
    task automatic access(input logic wr, input logic [24:0] adr, input logic [15:0] wdata,
                          input logic [1:0] strb, output logic [15:0] rdata);
        int g;
        while (!o_cmd_ready) @(negedge clk);
        i_cmd_valid = 1'b1;
        i_cmd_write = wr;
        i_cmd_addr  = adr;
        i_cmd_wdata = wdata;
        i_cmd_wstrb = strb;
        @(negedge clk);
        i_cmd_valid = 1'b0;
        g = 0;
        while (!o_rsp_valid && g < 10_000) begin @(negedge clk); g++; end
        rdata = o_rsp_rdata;
        if (g >= 10_000) $display("[INFO] access %h: no response", adr);
        @(negedge clk);
    endtask

    task automatic wr16(input logic [24:0] adr, input logic [15:0] d, input logic [1:0] strb = 2'b11);
        logic [15:0] unused;
        access(1'b1, adr, d, strb, unused);
    endtask

    task automatic rd16(input logic [24:0] adr, output logic [15:0] d);
        access(1'b0, adr, 16'h0000, 2'b11, d);
    endtask

    // {bank, row, col}: addr[24:23], addr[22:10], addr[9:0]
    function automatic logic [24:0] mk(input logic [1:0] ba, input logic [12:0] row,
                                       input logic [9:0] col);
        return {ba, row, col};
    endfunction

    logic [15:0] r0, r1;
    logic [24:0] die0, die1;

    initial begin
        repeat (10) @(negedge clk);
        rst_n = 1'b1;

        // Init (200 us power-up wait at 50 MHz)
        begin
            int g = 0;
            while (!o_init_done && g < 20_000) begin @(negedge clk); g++; end
        end
        chk("JEDEC init completes", o_init_done);

        // First and last halfword
        wr16(25'h000_0000, 16'hA5A5);
        wr16(25'h1FF_FFFF, 16'h5A5A);
        rd16(25'h000_0000, r0);
        rd16(25'h1FF_FFFF, r1);
        chk("first halfword read back", r0 == 16'hA5A5);
        chk("last halfword read back",  r1 == 16'h5A5A);

        // One address in each bank
        for (int b = 0; b < 4; b++) wr16(mk(2'(b), 13'h0ABC, 10'h055), 16'hB000 | 16'(b));
        begin
            logic ok = 1'b1;
            for (int b = 0; b < 4; b++) begin
                rd16(mk(2'(b), 13'h0ABC, 10'h055), r0);
                if (r0 != (16'hB000 | 16'(b))) ok = 1'b0;
            end
            chk("each bank holds its own word", ok);
        end

        // Die select: same bank, row and A[8:0]; A9 differs
        die0 = mk(2'd1, 13'h1234, 10'h0F3);
        die1 = mk(2'd1, 13'h1234, 10'h2F3);
        wr16(die0, 16'hD1E0);
        chk("die 0 column command: A9 low, auto-precharge (A10) high",
            col_a[9] == 1'b0 && col_a[10] == 1'b1 && col_a[8:0] == 9'h0F3);
        wr16(die1, 16'hD1E1);
        chk("die 1 column command: A9 high, auto-precharge (A10) high",
            col_a[9] == 1'b1 && col_a[10] == 1'b1 && col_a[8:0] == 9'h0F3);
        rd16(die0, r0);
        rd16(die1, r1);
        chk("die 0 keeps its word after a die 1 write", r0 == 16'hD1E0);
        chk("die 1 holds its own word",                 r1 == 16'hD1E1);

        // Byte masks
        wr16(die0, 16'hFF77, 2'b01);
        chk("low-byte write drives UDM high, LDM low", col_dqm == 2'b10);
        rd16(die0, r0);
        chk("low-byte write changes only DQ[7:0]", r0 == 16'hD177);
        wr16(die0, 16'h33FF, 2'b10);
        chk("high-byte write drives LDM high, UDM low", col_dqm == 2'b01);
        rd16(die0, r0);
        chk("high-byte write changes only DQ[15:8]", r0 == 16'h3377);

        // Idle across several AUTO REFRESHes (tREFI 7.8 us), then read everything back
        repeat (CLK_HZ / 1_000_000 * 40) @(negedge clk);
        begin
            logic ok = 1'b1;
            rd16(25'h000_0000, r0); if (r0 != 16'hA5A5) ok = 1'b0;
            rd16(25'h1FF_FFFF, r0); if (r0 != 16'h5A5A) ok = 1'b0;
            rd16(die0, r0);         if (r0 != 16'h3377) ok = 1'b0;
            rd16(die1, r0);         if (r0 != 16'hD1E1) ok = 1'b0;
            chk("data survives refresh", ok);
        end

        chk($sformatf("sdram_model: no protocol or timing violations (%0d ACT, %0d RD, %0d WR, %0d REF)",
                      n_act, n_read, n_write, n_ref), n_viol == 0 && n_ref > 0);

        $display("tang_sdram_tb: %0d passed, %0d failed", n_pass, n_fail);
        if (n_fail == 0) $display("RESULT: PASS");
        else             $fatal(1, "RESULT: FAIL");
        $finish;
    end

endmodule
`default_nettype wire
