//------------------------------------------------------------------------------
//  Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital To Me
//  Author:      Kyle D. Gilsdorf
//  File:        mips32_1x2_irq_tb.sv
//  Module:      mips32_1x2_irq_tb
//  Description: Interrupt delivery through the dual-core complex (VER-046). Both cores
//               run hvl/mips32_1x2_irq_boot.hex from the boot ROM: each enables
//               hw_irq[5:0] (Status.IM7..IM2), logs the Cause value of every interrupt
//               it takes to its own log on the peripheral port (0x1000_0000 + 0x100 *
//               CPUNum), and masks the lines it saw, so a level that stays high is
//               logged once.
//                 T1  both cores start and report the Status value they wrote
//                 T2  each line hw_irq[k] alone: both cores take it, with Cause.IP7..2
//                     equal to 1 << k and ExcCode 0 (interrupt)
//                 T3  no further interrupts once every line is masked and low
//                 T4  core 1 held in reset (core_enable = 01): core 0 takes hw_irq[2],
//                     core 1 logs nothing
//               With IRQ_TB_CTRL = 1 the complex has its interrupt controller
//               (IRQ_CTRL = 1): its reset masks send every line to both cores, so every
//               check is the same (make verilator_irq runs both).
//               Ends with $fatal on any failure.
//------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module mips32_1x2_irq_tb;

    localparam int A = 32;
    localparam int D = 32;
    localparam int O = 5;
`ifdef IRQ_TB_CTRL
    localparam bit IRQ_CTRL = `IRQ_TB_CTRL;
`else
    localparam bit IRQ_CTRL = 1'b0;
`endif

    bit        cpu_clk   = 1'b0;
    bit        cpu_rst_n = 1'b0;
    bit  [1:0] core_enable = 2'b11;
    bit  [5:0] hw_irq = '0;

    wire         i_HSEL, i_HWRITE, d_HSEL, d_HWRITE, p_HSEL, p_HWRITE;
    wire [1:0]   i_HTRANS, d_HTRANS, p_HTRANS;
    wire [2:0]   i_HSIZE, d_HSIZE, p_HSIZE;
    wire [3:0]   i_HPROT;
    wire [A-1:0] i_HADDR, d_HADDR, p_HADDR;
    wire [D-1:0] i_HWDATA, d_HWDATA, p_HWDATA;

    always #5 cpu_clk = ~cpu_clk;

    mips32_1x2 #(
        .A ( A ), .D ( D ), .O ( O ),
        .BOOT_ROM_HEX_FILE ( "hvl/mips32_1x2_irq_boot.hex" ), .IRQ_CTRL ( IRQ_CTRL )
    ) u_dut (
        .cpu_clk ( cpu_clk ), .cpu_rst_n ( cpu_rst_n ), .core_enable ( core_enable ),
        .i_HSEL ( i_HSEL ), .i_HWRITE ( i_HWRITE ), .i_HTRANS ( i_HTRANS ), .i_HSIZE ( i_HSIZE ),
        .i_HPROT ( i_HPROT ), .i_HADDR ( i_HADDR ), .i_HWDATA ( i_HWDATA ),
        .i_HRDATA ( 32'h0 ), .i_HREADY ( 1'b1 ),                       // NOPs outside the boot ROM
        .d_HSEL ( d_HSEL ), .d_HWRITE ( d_HWRITE ), .d_HTRANS ( d_HTRANS ), .d_HSIZE ( d_HSIZE ),
        .d_HADDR ( d_HADDR ), .d_HWDATA ( d_HWDATA ), .d_HRDATA ( 32'h0 ), .d_HREADY ( 1'b1 ),
        .p_HSEL ( p_HSEL ), .p_HWRITE ( p_HWRITE ), .p_HTRANS ( p_HTRANS ), .p_HSIZE ( p_HSIZE ),
        .p_HADDR ( p_HADDR ), .p_HWDATA ( p_HWDATA ), .p_HRDATA ( 32'h0 ), .p_HREADY ( 1'b1 ),
        .hw_irq ( hw_irq ), .nmi('0), .soft_reset('0), .dint('0),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst()
    );

    // Peripheral port: a write's data comes in the AHB data phase, the cycle after its
    // address phase. Each core's log: entry n at offset 4n, "ready" at offset 0x80.
    logic        wr_pend = 1'b0;
    logic [31:0] wr_addr;
    int          n_log   [2];
    logic [31:0] log_q   [2][16];
    logic [31:0] ready_q [2];
    int          stray = 0;

    always @(posedge cpu_clk) begin
        if (wr_pend) begin
            automatic int c   = int'(wr_addr[9:8]);
            automatic int off = int'(wr_addr[7:0]);
            if (wr_addr[31:10] != 22'(32'h1000_0000 >> 10) || c > 1) begin
                $display("[FAIL] stray write 0x%08h = 0x%08h", wr_addr, p_HWDATA);
                stray++;
            end else if (off == 8'h80) begin
                ready_q[c] = p_HWDATA;
            end else if (off == 4 * n_log[c] && n_log[c] < 16) begin
                log_q[c][n_log[c]] = p_HWDATA;
                n_log[c]++;
            end else begin
                $display("[FAIL] core %0d log write out of order: offset 0x%02h, %0d logged", c, off, n_log[c]);
                stray++;
            end
        end
        wr_pend = p_HSEL && p_HTRANS[1] && p_HWRITE;
        wr_addr = p_HADDR;
    end

    int pass_count = 0, fail_count = 0;

    task automatic check(input string lbl, input bit ok, input string detail);
        if (ok) begin pass_count++; $display("[PASS] %s %s", lbl, detail); end
        else    begin fail_count++; $display("[FAIL] %s %s", lbl, detail); end
    endtask

    // Reset the complex with the given cores enabled and clear the logs.
    task automatic restart(input bit [1:0] en);
        cpu_rst_n = 1'b0; hw_irq = '0; core_enable = en;
        repeat (10) @(posedge cpu_clk);
        for (int c = 0; c < 2; c++) begin n_log[c] = 0; ready_q[c] = '0; end
        cpu_rst_n = 1'b1;
    endtask

    // Wait up to `cycles` for core c to have logged `n` entries (polling: Verilator).
    task automatic wait_log(input int c, input int n, input int cycles);
        for (int i = 0; i < cycles && n_log[c] < n; i++) @(posedge cpu_clk);
    endtask

    initial begin
        // T1: both cores start
        restart(2'b11);
        for (int i = 0; i < 2000 && !(ready_q[0] != 0 && ready_q[1] != 0); i++) @(posedge cpu_clk);
        for (int c = 0; c < 2; c++)
            check($sformatf("T1_ready_core%0d", c), ready_q[c] == 32'h0040_FC01,
                  $sformatf("Status written 0x%08h (expected 0x0040FC01)", ready_q[c]));

        // T2: each line alone reaches both cores
        for (int k = 0; k < 6; k++) begin
            hw_irq = 6'(1 << k);
            wait_log(0, k + 1, 2000);
            wait_log(1, k + 1, 2000);
            for (int c = 0; c < 2; c++) begin
                automatic logic [31:0] cause = (n_log[c] > k) ? log_q[c][k] : 32'hDEAD_DEAD;
                check($sformatf("T2_hw%0d_core%0d", k, c),
                      (n_log[c] == k + 1) && (cause[15:10] == 6'(1 << k)) && (cause[6:2] == 5'd0),
                      $sformatf("%0d logged, Cause 0x%08h (IP7..2 %06b, ExcCode %0d)",
                                n_log[c], cause, cause[15:10], cause[6:2]));
            end
            hw_irq = '0;
            repeat (20) @(posedge cpu_clk);
        end

        // T3: every line masked and low: nothing more
        repeat (500) @(posedge cpu_clk);
        check("T3_quiet", n_log[0] == 6 && n_log[1] == 6,
              $sformatf("%0d and %0d logged after 500 idle cycles", n_log[0], n_log[1]));

        // T4: a core held in reset takes nothing
        restart(2'b01);
        for (int i = 0; i < 2000 && ready_q[0] == 0; i++) @(posedge cpu_clk);
        hw_irq = 6'b000100;
        wait_log(0, 1, 2000);
        repeat (500) @(posedge cpu_clk);
        hw_irq = '0;
        check("T4_core0", n_log[0] == 1 && log_q[0][0][15:10] == 6'b000100,
              $sformatf("%0d logged, Cause 0x%08h", n_log[0], log_q[0][0]));
        check("T4_core1_reset", n_log[1] == 0 && ready_q[1] == 0,
              $sformatf("core 1: %0d logged, ready 0x%08h", n_log[1], ready_q[1]));

        check("stray_writes", stray == 0, $sformatf("%0d", stray));
        $display("[mips32_1x2_irq_tb] %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "[mips32_1x2_irq_tb] SIMULATION FAIL");
        $display("[mips32_1x2_irq_tb] PASS");
        $finish;
    end

    initial begin
        #2ms;
        $fatal(1, "[mips32_1x2_irq_tb] TIMEOUT");
    end

endmodule
`default_nettype wire
