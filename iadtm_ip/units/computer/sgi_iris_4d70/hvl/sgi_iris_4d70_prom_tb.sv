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
//      +DISK=<hex, a byte a line> +BLOCKS=<512-byte blocks> puts a disk at SCSI ID 1, and
//      +DISK_OUT=<hex> writes it back at the end. +NVRAM=<hex, a byte a line> sets the NVRAM.
//      +SCRIPT=<file> types on serial port 0 at 9600 baud: each line is a text to wait for, a
//      tab and what to type then, ended by a carriage return. A line without a tab ends the
//      run once its text is seen.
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
    logic        rxd = 1'b1;
    logic        blk_req, blk_we, blk_ack = 1'b0, blk_rvalid = 1'b0, blk_rready, blk_wvalid, blk_wready = 1'b0;
    logic [2:0]  blk_id;
    logic [31:0] blk_lba, blocks = '0;
    logic [7:0]  blk_rdata = '0, blk_wdata;

    sgi_iris_4d70 #(
        .CLK_HZ(CLK_HZ), .RAM_BYTES(RAM)
    ) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_switches(16'h0000), .i_acfail_n(1'b1), .o_leds(),
        .i_rxd({3'b111, rxd, 2'b11}), .o_txd(), .i_duart_ip(21'd0), .o_duart_op(),
        .o_snd_wr(), .o_snd_a0(), .o_snd_dat(),
        .o_rom_req(rom_req), .o_rom_adr(rom_adr), .i_rom_ack(rom_ack), .i_rom_dat(rom_dat),
        .o_mem_req(mem_req), .o_mem_we(mem_we), .o_mem_adr(mem_adr), .o_mem_be(mem_be),
        .o_mem_wdat(mem_wdat), .o_mem_wbad(mem_wbad),
        .i_mem_ack(mem_ack), .i_mem_rdat(mem_rdat), .i_mem_rbad(mem_rbad),
        .i_present({6'd0, blocks != 0, 1'b0}), .i_cdrom(8'h00), .i_blocks({192'd0, blocks, 32'd0}),
        .o_blk_req(blk_req), .o_blk_we(blk_we), .o_blk_id(blk_id), .o_blk_lba(blk_lba),
        .i_blk_ack(blk_ack), .i_blk_rvalid(blk_rvalid), .i_blk_rdata(blk_rdata),
        .o_blk_rready(blk_rready), .o_blk_wvalid(blk_wvalid), .o_blk_wdata(blk_wdata),
        .i_blk_wready(blk_wready));

    // The CPU's trace for tools/ip4_trace.py, with +TRACE=<file>
    ip4_trace_monitor u_trace (
        .i_clk(clk), .i_rst_n(dut.r_cpu_rst_n),
        .i_retire(dut.u_cpu.trace_retire), .i_pc(dut.u_cpu.trace_pc), .i_instr(dut.u_cpu.trace_instr),
        .i_wb_index(dut.u_cpu.trace_rf_index), .i_wb_value(dut.u_cpu.trace_rf_value),
        .i_exception(dut.u_cpu.trace_exception),
        .i_cause(dut.u_cpu.g_cp0_r3k.u_coprocessor_0.w_cause),
        .i_epc(dut.u_cpu.g_cp0_r3k.u_coprocessor_0.r_epc),
        .i_badvaddr(dut.u_cpu.g_cp0_r3k.u_coprocessor_0.r_badvaddr),
        .i_random(dut.u_cpu.g_cp0_r3k.u_coprocessor_0.r_random),
        .i_sel(dut.w_md_hsel && dut.w_md_htrans[1]), .i_write(dut.w_md_hwrite), .i_adr(dut.w_md_haddr),
        .i_wdat(dut.w_md_hwdata), .i_strb(dut.w_md_hwstrb), .i_ready(dut.w_md_hready));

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

    // The disk: answers at once
    localparam int MAX_BLOCKS = 4096;
    logic [7:0] disk [0:MAX_BLOCKS*512-1];
    int         bpos = -1, bbase = 0, blk_reads = 0, blk_writes = 0;
    logic       bwe = 1'b0;
    always @(posedge clk) begin : p_disk
        blk_ack <= 1'b0;
        if (bpos < 0) begin
            if (blk_req && !blk_ack) begin
                if (blk_id != 3'd1 || blk_lba >= blocks) $fatal(1, "block %0d of target %0d", blk_lba, blk_id);
                blk_ack <= 1'b1;
                bwe   = blk_we;
                bbase = int'(blk_lba) * 512;
                bpos  = 0;
                if (blk_we) blk_writes++; else blk_reads++;
            end
        end else if (!bwe) begin
            if (blk_rvalid && blk_rready) bpos++;
            if (bpos == 512) begin bpos = -1; blk_rvalid <= 1'b0; end
            else begin blk_rvalid <= 1'b1; blk_rdata <= disk[bbase + bpos]; end
        end else begin
            if (blk_wvalid && blk_wready) begin disk[bbase + bpos] = blk_wdata; bpos++; end
            if (bpos == 512) begin bpos = -1; blk_wready <= 1'b0; end
            else blk_wready <= 1'b1;
        end
    end

    // The keyboard: expect_q is what the script waits for, matched against the output since
    // the last line typed
    localparam real BIT_NS = 1.0e9 / 9600.0;
    string expect_q[$], type_q[$], since = "";
    logic  last_q[$], scripted = 1'b0, seen = 1'b0, match = 1'b0;
    int    typed = 0;

    function automatic logic ends_with(input string t, input string e);
        return t.len() >= e.len() && t.substr(t.len() - e.len(), t.len() - 1) == e;
    endfunction

    task automatic key(input logic [7:0] c);
        rxd = 1'b0; #(BIT_NS);
        for (int b = 0; b < 8; b++) begin rxd = c[b]; #(BIT_NS); end
        rxd = 1'b1; #(BIT_NS * 3.0);
    endtask

    initial begin : p_type
        string t;
        wait (rst_n && scripted);
        while (expect_q.size() != 0) begin
            wait (match);
            if (last_q[0]) begin seen = 1'b1; break; end
            #(BIT_NS * 20.0);
            since = "";
            match = 1'b0;
            t = type_q[0];
            void'(expect_q.pop_front()); void'(type_q.pop_front()); void'(last_q.pop_front());
            for (int i = 0; i < t.len(); i++) key(t[i]);
            key(8'h0D);
            typed++;
        end
    end

    // Serial port 0's transmitter: DUART 1, register 3, written by the CPU
    string  stop = "", line = "", tail = "";
    int     fd = 0, chars = 0, n = 0, pcs = 0;
    logic   exc = 1'b0;
    always @(posedge clk) begin : p_console
        if (rst_n) n <= n + 1;
        if (rst_n && dut.w_duart_wr[1] && dut.w_adr[7:4] == 4'd3 && !dut.g_duart[1].u_duart.GEN_CHANNEL[0].u_channel.w_local) begin
            automatic string c = string'(dut.w_wdat[31:24]);
            chars++;
            since = {since, c};
            if (since.len() > 200) since = since.substr(since.len() - 100, since.len() - 1);
            match = expect_q.size() != 0 && ends_with(since, expect_q[0]);
            if (fd != 0) $fwrite(fd, "%s", c);
            tail = {tail, c};
            if (stop.len() != 0 && tail.len() > stop.len()) tail = tail.substr(tail.len() - stop.len(), tail.len() - 1);
            if (stop.len() != 0 && tail == stop) seen = 1'b1;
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
        if ($value$plusargs("DISK=%s", s)) begin
            void'($value$plusargs("BLOCKS=%d", blocks));
            if (blocks == 0 || blocks > MAX_BLOCKS) $fatal(1, "+BLOCKS=<1-%0d> missing", MAX_BLOCKS);
            foreach (disk[i]) disk[i] = '0;
            $readmemh(s, disk, 0, blocks * 512 - 1);
        end
        if ($value$plusargs("SCRIPT=%s", s)) begin : p_script
            automatic int    f, k;
            automatic string l;
            f = $fopen(s, "r");
            if (f == 0) $fatal(1, "cannot open %s", s);
            while ($fgets(l, f) != 0) begin
                if (l.len() != 0 && l[l.len() - 1] == "\n") l = l.substr(0, l.len() - 2);
                for (k = 0; k < l.len() && l[k] != "\t"; k++) ;
                expect_q.push_back(l.substr(0, k - 1));
                type_q.push_back(k + 1 < l.len() ? l.substr(k + 1, l.len() - 1) : "");
                last_q.push_back(k == l.len());
            end
            $fclose(f);
            scripted = 1'b1;
        end
        repeat (5) @(posedge clk);
        if ($value$plusargs("NVRAM=%s", s)) $readmemh(s, dut.u_nvram.r_mem);
        #1 rst_n = 1'b1;
        while (!seen && n < max_clocks) @(posedge clk);
        if (line.len() != 0) $display("%0d: %s", n, line);
        if (fd != 0) $fclose(fd);
        if ($value$plusargs("DISK_OUT=%s", s)) $writememh(s, disk, 0, blocks * 512 - 1);
        if (blocks != 0 || scripted)
            $display("[sgi_iris_4d70_prom_tb] %0d blocks read, %0d written, %0d lines typed", blk_reads, blk_writes, typed);
        $display("[sgi_iris_4d70_prom_tb] %s after %0d clocks, %0d characters, pc %h",
                 seen ? "STOP seen" : "TIMEOUT", n, chars, dut.u_cpu.ex_pc);
        $finish;
    end
endmodule
`default_nettype wire
