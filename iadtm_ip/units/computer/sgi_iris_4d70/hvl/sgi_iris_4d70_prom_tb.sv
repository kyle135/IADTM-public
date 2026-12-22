//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_iris_4d70_prom_tb.sv
//  Module:      sgi_iris_4d70_prom_tb
//  Description:
//      The whole IP4 board running SGI's CPU PROM (make prom_check PROM=<image>), which is not
//      in this repository. Memory and the PROM answer at once unless +WAIT=<max waits>. What
//      the PROM writes to serial port 0's transmitter is printed line by line with the clock,
//      and goes to +CONSOLE. The run ends when +STOP is seen, or after +MAX clocks.
//      +PROM=<hex, a word a line> [+STOP=<text>] [+CONSOLE=<file>] [+WAIT=<n>] [+MAX=<clocks>]
//      [+PCS=<n>: print the PC every n clocks] [+EXC: print each exception]
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sgi_iris_4d70_prom_tb;
    localparam int CLK_HZ = 25_000_000;
    localparam int RAM    = 8 << 20;

    logic clk = 1'b0, rst_n = 1'b0;
    always #20 clk = ~clk;

    logic        rom_req, rom_ack = 1'b0;
    logic [17:2] rom_adr;
    logic [31:0] rom_dat = '0;
    logic        mem_req, mem_we, mem_ack = 1'b0;
    logic [22:2] mem_adr;
    logic [3:0]  mem_be, mem_wbad, mem_rbad = '0;
    logic [31:0] mem_wdat, mem_rdat = '0;

    sgi_iris_4d70 #(
        .CLK_HZ(CLK_HZ), .RAM_BYTES(RAM)
    ) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_switches(16'h0000), .i_acfail_n(1'b1), .o_leds(),
        .i_rxd(6'h3F), .o_txd(), .i_duart_ip(21'd0), .o_duart_op(),
        .o_snd_wr(), .o_snd_a0(), .o_snd_dat(),
        .o_rom_req(rom_req), .o_rom_adr(rom_adr), .i_rom_ack(rom_ack), .i_rom_dat(rom_dat),
        .o_mem_req(mem_req), .o_mem_we(mem_we), .o_mem_adr(mem_adr), .o_mem_be(mem_be),
        .o_mem_wdat(mem_wdat), .o_mem_wbad(mem_wbad),
        .i_mem_ack(mem_ack), .i_mem_rdat(mem_rdat), .i_mem_rbad(mem_rbad),
        .i_present(8'h00), .i_cdrom(8'h00), .i_blocks(256'd0),
        .o_blk_req(), .o_blk_we(), .o_blk_id(), .o_blk_lba(), .i_blk_ack(1'b0), .i_blk_rvalid(1'b0),
        .i_blk_rdata(8'd0), .o_blk_rready(), .o_blk_wvalid(), .o_blk_wdata(), .i_blk_wready(1'b0));

    logic [31:0] prom  [0:65535];
    logic [35:0] ram   [0:RAM/4-1];
    int          rwait = 0, mwait = 0, wait_max = 0;

    always @(posedge clk) begin : p_prom
        rom_ack <= 1'b0;
        if (rom_req && !rom_ack) begin
            if (rwait == 0) begin
                rom_ack <= 1'b1;
                rom_dat <= prom[rom_adr];
                rwait    = $urandom_range(0, wait_max);
            end else rwait--;
        end
    end

    always @(posedge clk) begin : p_ram
        mem_ack <= 1'b0;
        if (mem_req && !mem_ack) begin
            if (mwait == 0) begin
                mem_ack <= 1'b1;
                {mem_rbad, mem_rdat} <= ram[mem_adr];
                for (int n = 0; n < 4; n++)
                    if (mem_we && mem_be[n]) begin
                        ram[mem_adr][8*n +: 8] <= mem_wdat[8*n +: 8];
                        ram[mem_adr][32+n]     <= mem_wbad[n];
                    end
                mwait = $urandom_range(0, wait_max);
            end else mwait--;
        end
    end

    // Serial port 0's transmitter: DUART 1, register 3, written by the CPU
    string  stop = "", line = "", tail = "";
    int     fd = 0, chars = 0, n = 0, pcs = 0;
    logic   seen = 1'b0, exc = 1'b0;
    always @(posedge clk) begin : p_console
        if (rst_n) n <= n + 1;
        if (rst_n && dut.w_duart_wr[1] && dut.w_adr[7:4] == 4'd3) begin
            automatic string c = string'(dut.w_wdat[31:24]);
            chars++;
            if (fd != 0) $fwrite(fd, "%s", c);
            tail = {tail, c};
            if (stop.len() != 0 && tail.len() > stop.len()) tail = tail.substr(tail.len() - stop.len(), tail.len() - 1);
            if (stop.len() != 0 && tail == stop) seen <= 1'b1;
            if (c == "\n") begin $display("%0d: %s", n, line); $fflush(); line = ""; end
            else if (c != "\015") line = {line, c};
        end
        if (pcs != 0 && n != 0 && n % pcs == 0) begin $display("%0d: pc %h", n, dut.u_cpu.ex_pc); $fflush(); end
        if (exc && rst_n && dut.u_cpu.exception_taken)
            $display("%0d: exception %0d at %h", n, dut.u_cpu.exc_code, dut.u_cpu.ex_pc);
    end

    initial begin : p_run
        string s;
        int    max_clocks = 1_000_000_000;
        void'($value$plusargs("MAX=%d", max_clocks));
        void'($value$plusargs("WAIT=%d", wait_max));
        void'($value$plusargs("PCS=%d", pcs));
        void'($value$plusargs("STOP=%s", stop));
        exc = $test$plusargs("EXC") != 0;
        if (!$value$plusargs("PROM=%s", s)) $fatal(1, "+PROM=<file> missing");
        foreach (prom[i]) prom[i] = '0;
        foreach (ram[i])  ram[i]  = '0;
        $readmemh(s, prom);
        if ($value$plusargs("CONSOLE=%s", s)) fd = $fopen(s, "w");
        repeat (5) @(posedge clk);
        #1 rst_n = 1'b1;
        while (!seen && n < max_clocks) @(posedge clk);
        if (line.len() != 0) $display("%0d: %s", n, line);
        if (fd != 0) $fclose(fd);
        $display("[sgi_iris_4d70_prom_tb] %s after %0d clocks, %0d characters, pc %h",
                 seen ? "STOP seen" : "TIMEOUT", n, chars, dut.u_cpu.ex_pc);
        $finish;
    end
endmodule
`default_nettype wire
