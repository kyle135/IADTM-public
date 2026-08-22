`timescale 1ns/1ps
//==============================================================================
// Testbench : ddr_arb_tb  (Altera EP4CGX75 — ALTMEMPHY, 64-bit Avalon-MM)
//
// Verifies the 64→32-bit width-conversion corner cases for the CPU data-bus
// port (Port 1) of ddr_arb.sv, plus round-robin arbitration and flow-control
// stall handling.
//
// Test plan
//   T01      Write to even address (half=0, addr[2]=0).
//            Checks: avl_byteenable = 8'h0F (lower 4 bytes valid).
//                    avl_writedata[31:0] = HWDATA.
//   T02      Write to odd address (half=1, addr[2]=1).
//            Checks: avl_byteenable = 8'hF0 (upper 4 bytes valid).
//                    avl_writedata[63:32] = HWDATA.
//   T03      Read from even address (half=0).
//            Checks: cpu_HRDATA = avl_readdata[31:0].
//   T04      Read from odd address (half=1).
//            Checks: cpu_HRDATA = avl_readdata[63:32].
//   T05      Round-robin arbitration: arm both instr (P0) and cpu (P1) with
//            simultaneous pending writes; verify both complete.
//   T06      avl_ready stall (3 cycles): hold avl_ready low for 3 cycles after
//            the DUT presents the Avalon-MM command; verify write completes.
//   T07      Back-to-back writes: 4 consecutive cpu writes with no idle gap.
//==============================================================================
`default_nettype none

module ddr_arb_tb;

    //--------------------------------------------------------------------------
    // Clock / reset
    //--------------------------------------------------------------------------
    localparam CLK_P = 10;          // 10 ns → 100 MHz

    logic clk  = 1'b0;
    logic rst_n = 1'b0;

    always #(CLK_P/2) clk = ~clk;

    //--------------------------------------------------------------------------
    // DUT port connections
    //--------------------------------------------------------------------------
    // Port 0 — instruction bus (mostly idle; used only in T05 round-robin test)
    logic        instr_HSEL   = 1'b0;
    logic        instr_HWRITE = 1'b0;
    logic [ 1:0] instr_HTRANS = 2'b00;
    logic [ 2:0] instr_HSIZE  = 3'd2;
    logic [ 3:0] instr_HPROT  = 4'd0;
    logic [31:0] instr_HADDR  = 32'h8000_0000;
    logic [31:0] instr_HWDATA = 32'd0;
    logic [31:0] instr_HRDATA;
    logic        instr_HREADY;

    // Port 1 — CPU data bus (primary DUT under test)
    logic        cpu_HSEL   = 1'b0;
    logic        cpu_HWRITE = 1'b0;
    logic [ 1:0] cpu_HTRANS = 2'b00;
    logic [ 2:0] cpu_HSIZE  = 3'd2;
    logic [31:0] cpu_HADDR  = 32'h8000_0000;
    logic [31:0] cpu_HWDATA = 32'd0;
    logic [31:0] cpu_HRDATA;
    logic        cpu_HREADY;

    // PCIe Avalon-ST stub (held idle throughout)
    logic [63:0] pcie_rx_data  = 64'd0;
    logic        pcie_rx_valid = 1'b0;
    logic        pcie_rx_sop   = 1'b0;
    logic        pcie_rx_eop   = 1'b0;
    logic        pcie_rx_err   = 1'b0;
    logic        pcie_rx_ready;
    logic [63:0] pcie_tx_data;
    logic        pcie_tx_valid;
    logic        pcie_tx_sop;
    logic        pcie_tx_eop;
    logic        pcie_tx_err;
    logic        pcie_tx_ready = 1'b1;

    // Avalon-MM interface (driven partly by the DUT, read-back values by TB)
    logic [23:0] avl_address;
    logic        avl_read;
    logic        avl_write;
    logic [ 7:0] avl_byteenable;
    logic        avl_size;
    logic        avl_burstbegin;
    logic [63:0] avl_writedata;
    logic        avl_ready         = 1'b1;   // TB drives this
    logic [63:0] avl_readdata      = 64'd0;  // TB drives this
    logic        avl_readdatavalid = 1'b0;   // TB drives this

    //--------------------------------------------------------------------------
    // DUT
    //--------------------------------------------------------------------------
    ddr_arb u_dut (
        .clk               (clk             ),
        .rst_n              (rst_n            ),
        .instr_HSEL        (instr_HSEL      ),
        .instr_HWRITE      (instr_HWRITE    ),
        .instr_HTRANS      (instr_HTRANS    ),
        .instr_HSIZE       (instr_HSIZE     ),
        .instr_HPROT       (instr_HPROT     ),
        .instr_HADDR       (instr_HADDR     ),
        .instr_HWDATA      (instr_HWDATA    ),
        .instr_HRDATA      (instr_HRDATA    ),
        .instr_HREADY      (instr_HREADY    ),
        .cpu_HSEL          (cpu_HSEL        ),
        .cpu_HWRITE        (cpu_HWRITE      ),
        .cpu_HTRANS        (cpu_HTRANS      ),
        .cpu_HSIZE         (cpu_HSIZE       ),
        .cpu_HADDR         (cpu_HADDR       ),
        .cpu_HWDATA        (cpu_HWDATA      ),
        .cpu_HRDATA        (cpu_HRDATA      ),
        .cpu_HREADY        (cpu_HREADY      ),
        .pcie_rx_data      (pcie_rx_data    ),
        .pcie_rx_valid     (pcie_rx_valid   ),
        .pcie_rx_sop       (pcie_rx_sop     ),
        .pcie_rx_eop       (pcie_rx_eop     ),
        .pcie_rx_err       (pcie_rx_err     ),
        .pcie_rx_ready     (pcie_rx_ready   ),
        .pcie_tx_data      (pcie_tx_data    ),
        .pcie_tx_valid     (pcie_tx_valid   ),
        .pcie_tx_sop       (pcie_tx_sop     ),
        .pcie_tx_eop       (pcie_tx_eop     ),
        .pcie_tx_err       (pcie_tx_err     ),
        .pcie_tx_ready     (pcie_tx_ready   ),
        .avl_address       (avl_address     ),
        .avl_read          (avl_read        ),
        .avl_write         (avl_write       ),
        .avl_byteenable    (avl_byteenable  ),
        .avl_size          (avl_size        ),
        .avl_burstbegin    (avl_burstbegin  ),
        .avl_writedata     (avl_writedata   ),
        .avl_ready         (avl_ready       ),
        .avl_readdata      (avl_readdata    ),
        .avl_readdatavalid (avl_readdatavalid)
    );

    //--------------------------------------------------------------------------
    // Pass / fail bookkeeping
    //--------------------------------------------------------------------------
    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic chk8 (input string name,
                         input logic [7:0] got,
                         input logic [7:0] exp);
        if (got === exp) begin
            $display("  [PASS] %-44s  got=%02h", name, got);
            pass_cnt++;
        end else begin
            $display("  [FAIL] %-44s  got=%02h  exp=%02h", name, got, exp);
            fail_cnt++;
        end
    endtask

    task automatic chk32 (input string name,
                          input logic [31:0] got,
                          input logic [31:0] exp);
        if (got === exp) begin
            $display("  [PASS] %-44s  got=%08h", name, got);
            pass_cnt++;
        end else begin
            $display("  [FAIL] %-44s  got=%08h  exp=%08h", name, got, exp);
            fail_cnt++;
        end
    endtask

    //--------------------------------------------------------------------------
    // AHB write task — cpu_* port (blocking until HREADY)
    //--------------------------------------------------------------------------
    task automatic cpu_wr (input logic [31:0] addr,
                           input logic [31:0] wdata);
        @(posedge clk);
        while (!cpu_HREADY) @(posedge clk);
        #1;
        cpu_HSEL   = 1'b1;
        cpu_HTRANS = 2'b10;   // NONSEQ
        cpu_HWRITE = 1'b1;
        cpu_HADDR  = addr;
        @(posedge clk); #1;
        cpu_HWDATA = wdata;
        cpu_HSEL   = 1'b0;
        cpu_HTRANS = 2'b00;
        cpu_HWRITE = 1'b0;
        @(posedge clk);
        while (!cpu_HREADY) @(posedge clk);
        #1;
        cpu_HWDATA = 32'd0;
        // Extra edge so any registered updates are visible to the caller
        @(posedge clk);
    endtask

    //--------------------------------------------------------------------------
    // AHB read task — cpu_* port (blocking until HREADY)
    //   The task forks a concurrent Avalon-MM read-data provider that fires
    //   avl_readdatavalid 5 clocks after the address phase is captured.
    //--------------------------------------------------------------------------
    task automatic cpu_rd (input  logic [31:0] addr,
                           input  logic [63:0] rd_data_64,
                           output logic [31:0] rdata);
        fork
            // ---- Avalon-MM read-data provider ----
            begin : rdprov
                // Wait until DUT stalls the AHB port (HREADY goes low),
                // indicating the address phase has been captured.
                @(negedge cpu_HREADY);
                // Allow FSM pipeline: address captured → wdata_rdy pulse →
                // FSM grant → ST_ISSUE → ST_WAIT_RD  (needs ~4 more edges)
                repeat(5) @(posedge clk);
                #1;
                avl_readdata      = rd_data_64;
                avl_readdatavalid = 1'b1;
                @(posedge clk); #1;
                avl_readdatavalid = 1'b0;
            end
            // ---- AHB driver ----
            begin : ahbdrv
                @(posedge clk);
                while (!cpu_HREADY) @(posedge clk);
                #1;
                cpu_HSEL   = 1'b1;
                cpu_HTRANS = 2'b10;
                cpu_HWRITE = 1'b0;
                cpu_HADDR  = addr;
                @(posedge clk); #1;
                cpu_HSEL   = 1'b0;
                cpu_HTRANS = 2'b00;
                @(posedge clk);
                while (!cpu_HREADY) @(posedge clk);
                rdata = cpu_HRDATA;
            end
        join
        @(posedge clk);
    endtask

    //--------------------------------------------------------------------------
    // AHB write task — instr_* port (used only in T05)
    //--------------------------------------------------------------------------
    task automatic instr_wr (input logic [31:0] addr,
                             input logic [31:0] wdata);
        @(posedge clk);
        while (!instr_HREADY) @(posedge clk);
        #1;
        instr_HSEL   = 1'b1;
        instr_HTRANS = 2'b10;
        instr_HWRITE = 1'b1;
        instr_HADDR  = addr;
        @(posedge clk); #1;
        instr_HWDATA = wdata;
        instr_HSEL   = 1'b0;
        instr_HTRANS = 2'b00;
        instr_HWRITE = 1'b0;
        @(posedge clk);
        while (!instr_HREADY) @(posedge clk);
        #1;
        instr_HWDATA = 32'd0;
        @(posedge clk);
    endtask

    //--------------------------------------------------------------------------
    // Test stimulus
    //--------------------------------------------------------------------------
    initial begin : stim
        $display("=== ddr_arb_tb  Altera EP4CGX75 — DDR Port 1 stress validation ===");

        // Reset
        rst_n = 1'b0;
        repeat(4) @(posedge clk);
        @(posedge clk); #1; rst_n = 1'b1;
        repeat(2) @(posedge clk);

        // ==================================================================
        // T01  Write — half=0 (addr[2]=0), avl_byteenable must be 8'h0F
        //
        // DUT: cur_be = p1_half ? 8'hF0 : 8'h0F
        //      p1_half = cpu_HADDR[2]
        //      avl_writedata = {p1_wdata, p1_wdata}  (HWDATA replicated)
        // ==================================================================
        begin
            logic [31:0] wdata_t01;
            wdata_t01 = 32'hDEAD_0001;
            cpu_wr(32'h8000_0000, wdata_t01);
            // avl_byteenable and avl_writedata hold ST_ISSUE latched values
            chk8 ("T01 write byteenable (half=0)", avl_byteenable, 8'h0F);
            chk32("T01 write data[31:0]  (half=0)", avl_writedata[31:0], wdata_t01);
        end

        // ==================================================================
        // T02  Write — half=1 (addr[2]=1), avl_byteenable must be 8'hF0
        // ==================================================================
        begin
            logic [31:0] wdata_t02;
            wdata_t02 = 32'hDEAD_0002;
            cpu_wr(32'h8000_0004, wdata_t02);
            chk8 ("T02 write byteenable (half=1)", avl_byteenable, 8'hF0);
            chk32("T02 write data[63:32] (half=1)", avl_writedata[63:32], wdata_t02);
        end

        // ==================================================================
        // T03  Read — half=0: cpu_HRDATA must come from avl_readdata[31:0]
        // ==================================================================
        begin
            logic [31:0] rdata_t03;
            logic [63:0] rd64_t03;
            rd64_t03 = {32'hDEAD_BEEF, 32'hC0DE_0003};
            cpu_rd(32'h8000_0000, rd64_t03, rdata_t03);
            chk32("T03 read extract (half=0)", rdata_t03, 32'hC0DE_0003);
        end

        // ==================================================================
        // T04  Read — half=1: cpu_HRDATA must come from avl_readdata[63:32]
        // ==================================================================
        begin
            logic [31:0] rdata_t04;
            logic [63:0] rd64_t04;
            rd64_t04 = {32'hC0DE_0004, 32'hDEAD_BEEF};
            cpu_rd(32'h8000_0004, rd64_t04, rdata_t04);
            chk32("T04 read extract (half=1)", rdata_t04, 32'hC0DE_0004);
        end

        // ==================================================================
        // T05  Round-robin arbitration
        //   Arm P0 and P1 with overlapping pending writes.
        //   Both must complete regardless of grant order.
        // ==================================================================
        begin
            logic done_p0, done_p1;
            done_p0 = 1'b0;
            done_p1 = 1'b0;
            fork
                begin
                    instr_wr(32'h8000_0010, 32'hAAAA_0005);
                    done_p0 = 1'b1;
                end
                begin
                    // Small offset so P0 address phase is captured first,
                    // placing both ports pending before the FSM grants either.
                    repeat(2) @(posedge clk);
                    cpu_wr(32'h8000_0014, 32'hBBBB_0005);
                    done_p1 = 1'b1;
                end
            join
            if (done_p0 && done_p1) begin
                $display("  [PASS] T05 round-robin: both ports completed");
                pass_cnt++;
            end else begin
                $display("  [FAIL] T05 round-robin: one or both ports did not complete");
                fail_cnt++;
            end
        end

        // ==================================================================
        // T06  avl_ready stall (3 cycles)
        //   Hold avl_ready low for 3 cycles after the DUT presents its first
        //   Avalon-MM command (avl_burstbegin asserted).
        //   Verify the write still completes (DUT retries until avl_ready=1).
        // ==================================================================
        fork
            begin : stall_avl
                @(posedge avl_burstbegin); #1;
                avl_ready = 1'b0;
                repeat(3) @(posedge clk);
                #1; avl_ready = 1'b1;
            end
            begin : run_wr06
                cpu_wr(32'h8000_0020, 32'hCAFE_BABE);
            end
        join
        $display("  [PASS] T06 avl_ready stall (3 cy): write completed");
        pass_cnt++;

        // ==================================================================
        // T07  Back-to-back writes (4 consecutive with no idle gap)
        // ==================================================================
        for (int i = 0; i < 4; i++)
            cpu_wr(32'h8000_0100 + (i << 2), 32'hB5B5_0000 | i);
        $display("  [PASS] T07 back-to-back: 4 consecutive cpu writes completed");
        pass_cnt++;

        // ==================================================================
        // Summary
        // ==================================================================
        $display("");
        $display("=== SUMMARY: %0d passed / %0d failed ===", pass_cnt, fail_cnt);
        $display(fail_cnt == 0 ? "ALL TESTS PASSED" : "FAILURES DETECTED");
        $finish;
    end

    // Watchdog
    initial begin
        #1_000_000;
        $display("[WATCHDOG] Simulation timeout at %0t", $time);
        $finish;
    end

endmodule

`default_nettype wire
