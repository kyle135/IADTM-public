//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_iris_4d70_tb.sv
//  Module:      sgi_iris_4d70_tb
//  Description:
//      The whole IP4 board running a PROM: memory, PROM and disk 1 with random waits, and a
//      38400 baud receiver on serial port 0. What the PROM prints goes to a file, which
//      `make top_check` compares with the reference model's console; the bench itself
//      only says whether the text +STOP was seen. +PROM=<hex, a word a line>
//      +DISK=<hex, a byte a line> +CONSOLE=<output file> +DISK_OUT=<hex> +MAX=<clocks>
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sgi_iris_4d70_tb;
    localparam int CLK_HZ = 8_000_000;          // slow, to pass the serial port's time
    localparam int RAM    = 8 << 20;
    localparam int BLOCKS = 64;
    localparam string STOP = "END OF TEST\015\n";

    logic clk = 1'b0, rst_n = 1'b0;
    always #62.5 clk = ~clk;

    logic [5:0]  txd;
    logic        snd_wr, snd_a0;
    logic [7:0]  snd_dat;
    logic        rom_req, rom_ack = 1'b0;
    logic [17:2] rom_adr;
    logic [31:0] rom_dat = '0;
    logic        mem_req, mem_we, mem_ack = 1'b0;
    logic [22:2] mem_adr;
    logic [3:0]  mem_be, mem_wbad, mem_rbad = '0;
    logic [31:0] mem_wdat, mem_rdat = '0;
    logic        blk_req, blk_we, blk_ack = 1'b0, blk_rvalid = 1'b0, blk_rready, blk_wvalid, blk_wready = 1'b0;
    logic [2:0]  blk_id;
    logic [31:0] blk_lba;
    logic [7:0]  blk_rdata = '0, blk_wdata;

    sgi_iris_4d70 #(
        .CLK_HZ(CLK_HZ), .RAM_BYTES(RAM),
        .SYSID_PROM(256'h1f1e1d1c1b1a191817161514131211100f0e0d0c0b0a09080706050403020180),
        .ID_PROM(256'hf0e1d2c3b4a5968778695a4b3c2d1e0f00112233445566778899aabbccddeeff)
    ) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_switches(16'h1284), .i_acfail_n(1'b1), .o_leds(),
        .i_rxd(6'h3F), .o_txd(txd), .i_duart_ip(21'd0), .o_duart_op(),
        .o_snd_wr(snd_wr), .o_snd_a0(snd_a0), .o_snd_dat(snd_dat),
        .o_rom_req(rom_req), .o_rom_adr(rom_adr), .i_rom_ack(rom_ack), .i_rom_dat(rom_dat),
        .o_mem_req(mem_req), .o_mem_we(mem_we), .o_mem_adr(mem_adr), .o_mem_be(mem_be),
        .o_mem_wdat(mem_wdat), .o_mem_wbad(mem_wbad),
        .i_mem_ack(mem_ack), .i_mem_rdat(mem_rdat), .i_mem_rbad(mem_rbad),
        .i_present(8'h02), .i_cdrom(8'h00), .i_blocks({192'd0, 32'(BLOCKS), 32'd0}),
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
    logic [7:0]  disk  [0:BLOCKS*512-1];
    int          rwait = 0, mwait = 0, bpos = -1, bbase = 0;
    logic        bwe = 1'b0;

    always @(posedge clk) begin : p_prom
        rom_ack <= 1'b0;
        if (rom_req && !rom_ack) begin
            if (rwait == 0) begin
                rom_ack <= 1'b1;
                rom_dat <= prom[rom_adr];
                rwait    = $urandom_range(0, 3);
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
                mwait = $urandom_range(0, 3);
            end else mwait--;
        end
    end

    always @(posedge clk) begin : p_disk
        blk_ack <= 1'b0;
        if (bpos < 0) begin
            if (blk_req && !blk_ack) begin
                if (blk_id != 3'd1 || blk_lba >= BLOCKS) $fatal(1, "block %0d of target %0d", blk_lba, blk_id);
                blk_ack <= 1'b1;
                bwe   = blk_we;
                bbase = int'(blk_lba) * 512;
                bpos  = 0;
            end
        end else if (!bwe) begin
            if (blk_rvalid && blk_rready) bpos++;
            if (bpos == 512) begin bpos = -1; blk_rvalid <= 1'b0; end
            else begin blk_rvalid <= $urandom_range(0, 3) != 0; blk_rdata <= disk[bbase + bpos]; end
        end else begin
            if (blk_wvalid && blk_wready) begin disk[bbase + bpos] = blk_wdata; bpos++; end
            if (bpos == 512) begin bpos = -1; blk_wready <= 1'b0; end
            else blk_wready <= $urandom_range(0, 3) != 0;
        end
    end

    // Serial port 0: DUART 1 channel A, 38400 baud, 8 bits, no parity
    localparam real BIT_NS = 1.0e9 / 38400.0;
    string       text = "";
    int          fd = 0, chars = 0, frame_errors = 0;
    logic        seen = 1'b0;
    initial begin : p_serial
        logic [7:0] c;
        wait (rst_n);
        forever begin
            @(negedge txd[2]);
            #(BIT_NS * 0.5);
            if (txd[2]) continue;
            for (int b = 0; b < 8; b++) begin #(BIT_NS); c[b] = txd[2]; end
            #(BIT_NS);
            if (!txd[2]) frame_errors++;
            $fwrite(fd, "%c", c);
            chars++;
            text = {text, string'(c)};
            if (text.len() > STOP.len()) text = text.substr(1, text.len() - 1);
            if (text == STOP) seen = 1'b1;
        end
    end

    // The SAA1099's two writes
    logic [8:0] snd_q[$];
    always @(posedge clk) if (rst_n && snd_wr) snd_q.push_back({snd_a0, snd_dat});

    initial begin : p_run
        string s;
        int    max_clocks = 20_000_000, n = 0;
        void'($value$plusargs("MAX=%d", max_clocks));
        if (!$value$plusargs("PROM=%s", s)) $fatal(1, "+PROM=<file> missing");
        foreach (prom[i]) prom[i] = '0;
        foreach (ram[i])  ram[i]  = '0;
        $readmemh(s, prom);
        if (!$value$plusargs("DISK=%s", s)) $fatal(1, "+DISK=<file> missing");
        $readmemh(s, disk);
        if (!$value$plusargs("CONSOLE=%s", s)) $fatal(1, "+CONSOLE=<file> missing");
        fd = $fopen(s, "w");
        repeat (5) @(posedge clk);
        #1 rst_n = 1'b1;
        while (!seen && n < max_clocks) begin @(posedge clk); n++; end
        repeat (3000) @(posedge clk);
        $fclose(fd);
        if ($value$plusargs("DISK_OUT=%s", s)) $writememh(s, disk);
        if (seen && frame_errors == 0 && snd_q.size() == 2 && snd_q[0] == 9'h11C && snd_q[1] == 9'h001)
            $display("[sgi_iris_4d70_tb] RESULT: PASS %0d characters in %0d clocks", chars, n);
        else
            $display("[sgi_iris_4d70_tb] RESULT: FAIL seen %0d, %0d characters, %0d framing errors, %0d sound writes, %0d clocks",
                     seen, chars, frame_errors, snd_q.size(), n);
        $finish;
    end
endmodule
`default_nettype wire
