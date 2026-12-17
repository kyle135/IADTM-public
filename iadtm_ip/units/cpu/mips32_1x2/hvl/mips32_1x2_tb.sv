//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        mips32_1x2_tb.sv
// Module:      mips32_1x2_tb
// Description: Directed testbench for the `mips32_1x2` dual-core MIPS32 complex.
//
// Architecture under test:
//   2x mips32_1 cores, AHB instruction/data arbiters, AHB address decoder.
//   External AHB ports:
//     i_*  — instruction bus (→ DDR)
//     d_*  — data DDR window  (→ DDR)
//     p_*  — peripheral window
//
// This testbench provides:
//   • A simple AHB slave model that ACKs every transfer in one cycle.
//   • Clock and reset generation.
//   • Stimulus that asserts HREADY and injects HRDATA values.
//
// Test Plan:
//   T1: Reset  – all AHB master outputs stable (no X/Z) after reset de-asserts.
//   T2: Boot   – release reset; HSEL should assert on at least one port
//                within a bounded window as the cores begin fetching.
//   T3: Sustained activity – hold HREADY high for 100 cycles; verify the
//                instruction bus address advances (cores are fetching sequentially).
//   T4: Wait-state – de-assert i_HREADY for 4 cycles; verify i_HADDR stays
//                stable (bus stalls correctly).
//   T5: Contention – observe both cores requesting instruction service
//                simultaneously and prove both complete a transfer.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module mips32_1x2_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int A = 32;
    localparam int D = 32;
    localparam int O = 5;

    // Boot-ROM base / size (matches default decoder map: 0x0000_0000..0x0000_FFFF)
    localparam logic [A-1:0] BOOT_BASE = 32'h0000_0000;
    // NOP instruction (MIPS32 SLL $0,$0,0)
    localparam logic [D-1:0] NOP_INSTR = 32'h0000_0000;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit  cpu_clk  = 1'b0;
    bit  cpu_rst_n = 1'b0;
    bit  [1:0] core_enable = 2'b01;
    bit  [5:0] hw_irq = '0;

    // Instruction-bus AHB slave model. HRDATA is driven by the always_ff
    // below; decl-time `= '0` would race with it (ICPD_INIT under VCS).
    bit  [D-1:0] i_HRDATA;
    bit          i_HREADY  = 1'b0;

    // Data DDR AHB slave model
    bit  [D-1:0] d_HRDATA;
    bit          d_HREADY  = 1'b0;

    // Peripheral AHB slave model
    bit  [D-1:0] p_HRDATA;
    bit          p_HREADY  = 1'b0;

    // DUT output ports
    wire         i_HSEL;
    wire         i_HWRITE;
    wire [1:0]   i_HTRANS;
    wire [2:0]   i_HSIZE;
    wire [3:0]   i_HPROT;
    wire [A-1:0] i_HADDR;
    wire [D-1:0] i_HWDATA;

    wire         d_HSEL;
    wire         d_HWRITE;
    wire [1:0]   d_HTRANS;
    wire [2:0]   d_HSIZE;
    wire [A-1:0] d_HADDR;
    wire [D-1:0] d_HWDATA;

    wire         p_HSEL;
    wire         p_HWRITE;
    wire [1:0]   p_HTRANS;
    wire [2:0]   p_HSIZE;
    wire [A-1:0] p_HADDR;
    wire [D-1:0] p_HWDATA;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock – 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5ns cpu_clk = ~cpu_clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #50us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    mips32_1x2
    #(  .A ( A ),
        .D ( D ),
        .O ( O ),
        // The reset fetch is served inside the complex (BUG-072); this image jumps to
        // kseg0 so the cores fetch on i_*, which the tests below watch.
        .BOOT_ROM_HEX_FILE ( "hvl/mips32_1x2_tb_boot.hex" ))
    u_dut
    (   .cpu_clk   ( cpu_clk  ),
        .cpu_rst_n  ( cpu_rst_n ),
        .core_enable ( core_enable ),
        // Instruction bus
        .i_HSEL    ( i_HSEL   ),
        .i_HWRITE  ( i_HWRITE ),
        .i_HTRANS  ( i_HTRANS ),
        .i_HSIZE   ( i_HSIZE  ),
        .i_HPROT   ( i_HPROT  ),
        .i_HADDR   ( i_HADDR  ),
        .i_HWDATA  ( i_HWDATA ),
        .i_HRDATA  ( i_HRDATA ),
        .i_HREADY  ( i_HREADY ),
        // Data DDR bus
        .d_HSEL    ( d_HSEL   ),
        .d_HWRITE  ( d_HWRITE ),
        .d_HTRANS  ( d_HTRANS ),
        .d_HSIZE   ( d_HSIZE  ),
        .d_HADDR   ( d_HADDR  ),
        .d_HWDATA  ( d_HWDATA ),
        .d_HRDATA  ( d_HRDATA ),
        .d_HREADY  ( d_HREADY ),
        // Peripheral bus
        .p_HSEL    ( p_HSEL   ),
        .p_HWRITE  ( p_HWRITE ),
        .p_HTRANS  ( p_HTRANS ),
        .p_HSIZE   ( p_HSIZE  ),
        .p_HADDR   ( p_HADDR  ),
        .p_HWDATA  ( p_HWDATA ),
        .p_HRDATA  ( p_HRDATA ),
        .p_HREADY  ( p_HREADY ),
        .hw_irq    ( hw_irq   ), .nmi('0), .soft_reset('0), .dint('0),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    //-----------------------------------------------------------------------------------
    // Simple AHB slave – return NOP on every read, ACK in 1 cycle
    //-----------------------------------------------------------------------------------
    always_ff @(posedge cpu_clk or negedge cpu_rst_n) begin
        if (!cpu_rst_n) begin
            i_HRDATA <= '0;
            d_HRDATA <= '0;
            p_HRDATA <= '0;
        end else begin
            // Feed NOPs to instruction port
            i_HRDATA <= NOP_INSTR;
            d_HRDATA <= '0;
            p_HRDATA <= '0;
        end
    end

    //-----------------------------------------------------------------------------------
    // Check helpers
    //-----------------------------------------------------------------------------------
    task automatic check_defined_bit(input string lbl, input logic val);
        if ($isunknown(val)) begin
            $display("[FAIL] %s : X/Z detected @%t", lbl, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : %0b @%t", lbl, val, $realtime);
            pass_count++;
        end
    endtask

    task automatic check_defined_bus(input string lbl, input logic [A-1:0] val);
        if ($isunknown(val)) begin
            $display("[FAIL] %s : X/Z in 0x%08h @%t", lbl, val, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%08h @%t", lbl, val, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("mips32_1x2.vcd");
        $dumpvars(0, mips32_1x2_tb);

        // ------------------------------------------------------------------
        // T1: Hold reset; all AHB outputs must be defined
        // ------------------------------------------------------------------
        $display("--- T1: In-reset AHB output stability ---");
        cpu_rst_n  = 1'b0;
        i_HREADY  = 1'b1;
        d_HREADY  = 1'b1;
        p_HREADY  = 1'b1;
        repeat(10) @(posedge cpu_clk);
        check_defined_bit("T1_i_HSEL",   i_HSEL);
        check_defined_bit("T1_i_HWRITE", i_HWRITE);
        check_defined_bus("T1_i_HADDR",  i_HADDR);
        check_defined_bit("T1_d_HSEL",   d_HSEL);
        check_defined_bit("T1_p_HSEL",   p_HSEL);

        // ------------------------------------------------------------------
        // T2: Release reset; instruction bus should become active
        // ------------------------------------------------------------------
        $display("--- T2: Primary boot and controlled secondary release ---");
        cpu_rst_n = 1'b1;
        begin
            automatic int timeout = 200;
            automatic bit fetching = 1'b0;
            for (int i = 0; i < timeout && !fetching; i++) begin
                @(posedge cpu_clk);
                if (i_HSEL === 1'b1) fetching = 1'b1;
            end
            if (!fetching) begin
                $display("[FAIL] T2_boot : i_HSEL never asserted in %0d cycles @%t",
                         timeout, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] T2_boot : i_HSEL asserted @%t", $realtime);
                pass_count++;
            end
        end

        repeat(10) @(posedge cpu_clk);
        if (u_dut.w_ci_HSEL[1] !== 1'b0) begin
            $display("[FAIL] T2_secondary_held : core 1 requested while disabled @%t", $realtime);
            fail_count++;
        end else begin
            $display("[PASS] T2_secondary_held : core 1 remained in reset @%t", $realtime);
            pass_count++;
        end

        core_enable[1] = 1'b1;
        begin
            automatic bit secondary_fetching = 1'b0;
            for (int cycle = 0; cycle < 200 && !secondary_fetching; cycle++) begin
                @(posedge cpu_clk);
                if (u_dut.w_ci_HSEL[1] && u_dut.w_ci_HTRANS[3])
                    secondary_fetching = 1'b1;
            end
            if (!secondary_fetching) begin
                $display("[FAIL] T2_secondary_release : core 1 did not fetch after release @%t", $realtime);
                fail_count++;
            end else begin
                $display("[PASS] T2_secondary_release : core 1 began fetching @%t", $realtime);
                pass_count++;
            end
        end

        // ------------------------------------------------------------------
        // T3: Sustained fetching – address advances over 100 cycles
        // ------------------------------------------------------------------
        $display("--- T3: Sustained instruction fetch (address advances) ---");
        begin
            automatic logic [A-1:0] addr_first, addr_last;
            @(posedge cpu_clk iff i_HSEL === 1'b1);
            addr_first = i_HADDR;
            repeat(100) @(posedge cpu_clk);
            addr_last = i_HADDR;
            if (addr_last == addr_first) begin
                $display("[FAIL] T3_addr_advance : address did not change (0x%08h) @%t",
                         addr_first, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] T3_addr_advance : 0x%08h → 0x%08h @%t",
                         addr_first, addr_last, $realtime);
                pass_count++;
            end
        end

        // ------------------------------------------------------------------
        // T4: Insert wait states on instruction bus – address must stall
        // ------------------------------------------------------------------
        $display("--- T4: Wait-state stall ---");
        begin
            automatic logic [A-1:0] addr_before_stall;
            @(posedge cpu_clk iff i_HSEL === 1'b1);
            addr_before_stall = i_HADDR;
            i_HREADY = 1'b0;   // assert wait
            repeat(4) @(posedge cpu_clk);
            // Address must remain stable while stalled
            if (i_HADDR !== addr_before_stall) begin
                $display("[FAIL] T4_stall : address changed during wait-state (0x%08h→0x%08h) @%t",
                         addr_before_stall, i_HADDR, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] T4_stall : address stable 0x%08h @%t", i_HADDR, $realtime);
                pass_count++;
            end
            i_HREADY = 1'b1;   // release wait
        end

        // ------------------------------------------------------------------
        // T5: Both cores contend naturally and both receive service
        // ------------------------------------------------------------------
        $display("--- T5: Dual-core instruction arbitration ---");
        begin
            automatic bit [1:0] serviced = 2'b00;
            automatic bit simultaneous_request = 1'b0;
            // Contention: both cores present a transfer in the same cycle, or both have
            // one outstanding in u_i_arb at once. ahb_arbiter's input stages accept an
            // idle master's transfer at once (HREADY = 1) and hold it in a pending
            // register, so a core waiting for the bus no longer keeps its request on
            // its own port; the overlap is visible in the arbiter's r_acc. Watch until
            // both cores have been serviced and contention has been seen.
            for (int cycle = 0; cycle < 500 && !(serviced == 2'b11 && simultaneous_request);
                 cycle++) begin
                @(posedge cpu_clk);
                if ((&u_dut.w_ci_HSEL &&
                     u_dut.w_ci_HTRANS[1] && u_dut.w_ci_HTRANS[3]) ||
                    (&u_dut.u_i_arb.r_acc)) begin
                    simultaneous_request = 1'b1;
                end
                for (int core = 0; core < 2; core++) begin
                    if (u_dut.w_ci_HSEL[core] &&
                        u_dut.w_ci_HTRANS[core*2 + 1] &&
                        u_dut.w_ci_HREADY[core]) begin
                        serviced[core] = 1'b1;
                    end
                end
            end

            if (!simultaneous_request) begin
                $display("[FAIL] T5_contention : no simultaneous requests observed @%t",
                         $realtime);
                fail_count++;
            end else begin
                $display("[PASS] T5_contention : simultaneous requests observed @%t",
                         $realtime);
                pass_count++;
            end

            if (serviced != 2'b11) begin
                $display("[FAIL] T5_fairness : serviced bitmap=%02b @%t", serviced, $realtime);
                fail_count++;
            end else begin
                $display("[PASS] T5_fairness : both cores serviced @%t", $realtime);
                pass_count++;
            end
        end

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : mips32_1x2_tb
`default_nettype wire
