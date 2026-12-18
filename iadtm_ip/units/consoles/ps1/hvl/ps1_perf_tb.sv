//---------------------------------------------------------------------------------------
// File Name: ps1_perf_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: ps1_perf against the bench's own tally (make perf_smoke, FEAT-087)
//      Random main RAM and BIOS accesses (CPU fetches, CPU reads and writes, DMA reads and
//      writes, each held 2-20 clocks and acknowledged on its last) with random DMA
//      channels, CPU waits, MDEC, sound RAM and AXI events. Three windows, each started and
//      stopped through i_ctl bit 8 as xsdb does, changed off the clock edge; after each,
//      every counter is read by picking it and waiting for the echo, and must equal the
//      bench's tally of the clocks the window covered. A pick past the last counter reads
//      0; the count field must say 36 and the running bit must be clear. The VRAM events
//      (FEAT-091) come at random too, the late-line toggle at most every fourth clock.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_perf_tb;
    localparam int N = 36;
    logic        clk = 1'b0, rst_n = 1'b0;
    logic [63:0] ctl = '0;
    wire  [63:0] dat;
    logic        mem_req, mem_we, mem_bios, mem_ack, dma_own, cpu_fetch, cpu_access;
    logic        mdec_busy, spu_axi, axi_ar, axi_aw, mc_hit, mc_fill;
    logic        v_hit, v_fill, v_wait, v_late, v_ar, v_aw;
    logic [ 2:0] dma_ch;

    always #15 clk = ~clk;

    ps1_perf dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ctl ( ctl ), .o_dat ( dat ),
        .i_mem_req ( mem_req ), .i_mem_we ( mem_we ), .i_mem_bios ( mem_bios ), .i_mem_ack ( mem_ack ),
        .i_dma_own ( dma_own ), .i_dma_ch ( dma_ch ), .i_cpu_fetch ( cpu_fetch ),
        .i_cpu_access ( cpu_access ), .i_mdec_busy ( mdec_busy ), .i_spu_axi ( spu_axi ),
        .i_axi_ar ( axi_ar ), .i_axi_aw ( axi_aw ), .i_mc_hit ( mc_hit ), .i_mc_fill ( mc_fill ),
        .i_vram_hit ( v_hit ), .i_vram_fill ( v_fill ), .i_vram_wait ( v_wait ),
        .i_vram_late_tgl ( v_late ), .i_vram_ar ( v_ar ), .i_vram_aw ( v_aw ));

    // The stimulus: one access at a time, its class fixed while it lasts
    int left = 0, late_gap = 0;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            {mem_req, mem_we, mem_bios, dma_own, cpu_fetch, cpu_access} <= '0;
            {mdec_busy, spu_axi, axi_ar, axi_aw, mc_hit, mc_fill} <= '0;
            {v_hit, v_fill, v_wait, v_late, v_ar, v_aw} <= '0;
            late_gap <= 0;
            dma_ch <= '0;
            left   <= 0;
        end else if (left == 0) begin
            if ($urandom_range(3) != 0) begin
                left      <= $urandom_range(20, 2);
                mem_req   <= 1'b1;
                dma_own   <= 1'($urandom_range(1));
                dma_ch    <= 3'($urandom_range(6));
                mem_we    <= $urandom_range(2) == 0;
                cpu_fetch <= 1'($urandom_range(1));
                mem_bios  <= $urandom_range(4) == 0;
            end else begin
                mem_req <= 1'b0;
                dma_own <= $urandom_range(3) == 0;        // the DMA between accesses
            end
        end else begin
            left <= left - 1;
            if (left == 1) mem_req <= 1'b0;
        end
        if (rst_n) begin
        cpu_access <= 1'($urandom_range(1));
        mdec_busy  <= 1'($urandom_range(1));
        spu_axi    <= $urandom_range(2) == 0;
        axi_ar     <= $urandom_range(4) == 0;
        axi_aw     <= $urandom_range(5) == 0;
        mc_hit     <= $urandom_range(2) == 0;
        mc_fill    <= $urandom_range(6) == 0;
        v_hit      <= $urandom_range(1) == 0;
        v_fill     <= $urandom_range(9) == 0;
        v_wait     <= $urandom_range(2) == 0;
        v_ar       <= $urandom_range(7) == 0;
        v_aw       <= $urandom_range(5) == 0;
        if (late_gap > 0) late_gap <= late_gap - 1;
        else if ($urandom_range(5) == 0) begin v_late <= !v_late; late_gap <= 3; end
        end
    end
    assign mem_ack = mem_req && (left == 1);

    // The tally, over the clocks the counters count (running, and not the clearing clock)
    longint want [0:N-1];
    always_ff @(posedge clk) begin
        if (dut.r_run && !dut.r_run_q) begin
            for (int c = 0; c < N; c++) want[c] <= 0;
        end else if (dut.r_run) begin
            automatic longint w [0:N-1];
            for (int c = 0; c < N; c++) w[c] = want[c];
            w[0]++;
            if (mem_req) begin
                automatic int k = dma_own ? (mem_we ? 9 : 7)
                                : mem_we ? 5 : cpu_fetch ? 1 : 3;
                w[k + 1]++;
                if (mem_ack) w[k]++;
                if (mem_bios && !mem_we) begin w[12]++; if (mem_ack) w[11]++; end
                if (spu_axi) w[13]++;
            end
            if (spu_axi) w[14]++;
            if (dma_own) begin w[15]++; w[16 + int'(dma_ch)]++; end
            if (cpu_access) begin if (dma_own) w[23]++; else w[24]++; end
            if (mdec_busy) w[25]++;
            if (axi_ar) w[26]++;
            if (axi_aw) w[27]++;
            if (mc_hit) w[28]++;
            if (mc_fill) w[29]++;
            if (v_hit)  w[30]++;
            if (v_fill) w[31]++;
            if (v_wait) w[32]++;
            if (dut.w_late) w[33]++;
            if (v_ar)   w[34]++;
            if (v_aw)   w[35]++;
            for (int c = 0; c < N; c++) want[c] <= w[c];
        end
    end

    int errors = 0;
    task automatic pick(input int p, output logic [63:0] d);
        #7 ctl[7:0] = 8'(p);                         // off the clock edge, as from the PS
        do @(posedge clk); while (dat[63:56] != 8'(p));
        @(posedge clk);
        d = dat;
    endtask

    task automatic window(input int clocks);
        logic [63:0] d;
        #11 ctl[8] = 1'b1;
        repeat (clocks) @(posedge clk);
        #3 ctl[8] = 1'b0;
        repeat (6) @(posedge clk);
        for (int c = 0; c <= N + 2; c++) begin
            pick(c, d);
            if (d[32] || d[47:40] != 8'(N)) begin
                $display("FAIL: pick %0d: status %h", c, d[63:32]); errors++;
            end
            if (c < N && d[31:0] != 32'(want[c])) begin
                $display("FAIL: counter %0d: %0d, the bench counted %0d", c, d[31:0], want[c]);
                errors++;
            end
            if (c >= N && d[31:0] != 32'd0) begin
                $display("FAIL: pick %0d past the counters reads %h", c, d[31:0]); errors++;
            end
        end
        if (want[2] + want[4] + want[6] + want[8] + want[10] < 2 * (want[1] + want[3] + want[5] + want[7] + want[9])) begin
            $display("FAIL: fewer than 2 clocks an access"); errors++;
        end
    endtask

    initial begin
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (10) @(posedge clk);
        window(5000);
        window(20000);
        window(37);
        if (errors != 0) $fatal(1, "FAIL: ps1_perf_tb: %0d errors", errors);
        $display("PASS: ps1_perf_tb: %0d counters over three windows match the bench's tally", N);
        $finish;
    end
endmodule : ps1_perf_tb
`default_nettype wire
