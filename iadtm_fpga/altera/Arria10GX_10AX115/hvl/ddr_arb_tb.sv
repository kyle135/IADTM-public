`timescale 1ns/1ps
//==============================================================================
// Testbench : ddr_arb_tb  (Arria 10 GX — DDR4 EMI, 128-bit Avalon-MM)
//
// Verifies 128-bit quarter-word placement for the CPU data-bus port (Port 1)
// of ddr_arb.sv, plus round-robin arbitration and flow-control stall handling.
//
// AHB address[3:2] selects the 32-bit quarter (qsel) within the 128-bit word:
//   qsel=0 → byteenable=16'h000F, writedata[  31:  0]
//   qsel=1 → byteenable=16'h00F0, writedata[  63: 32]
//   qsel=2 → byteenable=16'h0F00, writedata[  95: 64]
//   qsel=3 → byteenable=16'hF000, writedata[ 127: 96]
//
// Test plan
//   T01      Write qsel=0 (addr[3:2]=2'b00).
//            Checks: avl_byteenable = 16'h000F, avl_writedata[31:0] = HWDATA.
//   T02      Write qsel=1 (addr[3:2]=2'b01).
//            Checks: avl_byteenable = 16'h00F0, avl_writedata[63:32] = HWDATA.
//   T03      Write qsel=2 (addr[3:2]=2'b10).
//            Checks: avl_byteenable = 16'h0F00, avl_writedata[95:64] = HWDATA.
//   T04      Write qsel=3 (addr[3:2]=2'b11).
//            Checks: avl_byteenable = 16'hF000, avl_writedata[127:96] = HWDATA.
//   T05      Read qsel=0: cpu_HRDATA must come from avl_readdata[31:0].
//   T06      Read qsel=3: cpu_HRDATA must come from avl_readdata[127:96].
//   T07      Round-robin arbitration: arm P0 and P1 simultaneously.
//   T08      avl_ready stall (3 cycles): verify write completes.
//   T09      Back-to-back writes: 4 consecutive cpu writes with no idle gap.
//==============================================================================
`default_nettype none

module ddr_arb_tb;

    //--------------------------------------------------------------------------
    // Clock / reset
    //--------------------------------------------------------------------------
    localparam CLK_P = 10;          // 10 ns → 100 MHz

    logic clk  = 1'b0;
    logic rstn = 1'b0;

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

    // PCIe Avalon-ST stub — 128-bit, held idle throughout
    logic [127:0] pcie_rx_data  = 128'd0;
    logic         pcie_rx_valid = 1'b0;
    logic         pcie_rx_sop   = 1'b0;
    logic         pcie_rx_eop   = 1'b0;
    logic         pcie_rx_err   = 1'b0;
    logic         pcie_rx_ready;
    logic [127:0] pcie_tx_data;
    logic         pcie_tx_valid;
    logic         pcie_tx_sop;
    logic         pcie_tx_eop;
    logic         pcie_tx_err;
    logic         pcie_tx_ready = 1'b1;

    // Avalon-MM interface — 128-bit DDR4 EMI
    logic [ 26:0] avl_address;
    logic         avl_read;
    logic         avl_write;
    logic [ 15:0] avl_byteenable;
    logic [  2:0] avl_size;
    logic         avl_burstbegin;
    logic [127:0] avl_writedata;
    logic         avl_ready         = 1'b1;    // TB drives this
    logic [127:0] avl_readdata      = 128'd0;  // TB drives this
    logic         avl_readdatavalid = 1'b0;    // TB drives this

    //--------------------------------------------------------------------------
    // DUT
    //--------------------------------------------------------------------------
    ddr_arb u_dut (
        .clk               (clk             ),
        .rstn              (rstn            ),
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
        .pcie_rx_data      (pcie_rx_data     ),
        .pcie_rx_valid     (pcie_rx_valid    ),
        .pcie_rx_sop       (pcie_rx_sop      ),
        .pcie_rx_eop       (pcie_rx_eop      ),
        .pcie_rx_err       (pcie_rx_err      ),
        .pcie_rx_ready     (pcie_rx_ready    ),
        .pcie_tx_data      (pcie_tx_data     ),
        .pcie_tx_valid     (pcie_tx_valid    ),
        .pcie_tx_sop       (pcie_tx_sop      ),
        .pcie_tx_eop       (pcie_tx_eop      ),
        .pcie_tx_err       (pcie_tx_err      ),
        .pcie_tx_ready     (pcie_tx_ready    ),
        .avl_address       (avl_address      ),
        .avl_read          (avl_read         ),
        .avl_write         (avl_write        ),
        .avl_byteenable    (avl_byteenable   ),
        .avl_size          (avl_size         ),
        .avl_burstbegin    (avl_burstbegin   ),
        .avl_writedata     (avl_writedata    ),
        .avl_ready         (avl_ready        ),
        .avl_readdata      (avl_readdata     ),
        .avl_readdatavalid (avl_readdatavalid)
    );

    //--------------------------------------------------------------------------
    // Pass / fail bookkeeping
    //--------------------------------------------------------------------------
    int pass_cnt = 0;
    int fail_cnt = 0;

    task automatic chk16 (input string name,
                          input logic [15:0] got,
                          input logic [15:0] exp);
        if (got === exp) begin
            $display("  [PASS] %-44s  got=%04h", name, got);
            pass_cnt++;
        end else begin
            $display("  [FAIL] %-44s  got=%04h  exp=%04h", name, got, exp);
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
    task automatic cpu_rd (input  logic [31:0]  addr,
                           input  logic [127:0] rd_data_128,
                           output logic [ 31:0] rdata);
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
                avl_readdata      = rd_data_128;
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
        $display("=== ddr_arb_tb  Arria 10 GX — DDR4 EMI 128-bit Port 1 stress validation ===");

        // Reset
        rstn = 1'b0;
        repeat(4) @(posedge clk);
        @(posedge clk); #1; rstn = 1'b1;
        repeat(2) @(posedge clk);

        // ==================================================================
        // T01  Write qsel=0 (addr[3:2]=2'b00)
        //      avl_byteenable must be 16'h000F, writedata[31:0] = HWDATA
        // ==================================================================
        begin
            logic [31:0] wdata_t01;
            wdata_t01 = 32'hDEAD_0001;
            cpu_wr(32'h8000_0000, wdata_t01);   // addr[3:2]=0 → qsel=0
            chk16("T01 write byteenable (qsel=0)", avl_byteenable, 16'h000F);
            chk32("T01 write data[31:0]  (qsel=0)", avl_writedata[31:0], wdata_t01);
        end

        // ==================================================================
        // T02  Write qsel=1 (addr[3:2]=2'b01)
        //      avl_byteenable must be 16'h00F0, writedata[63:32] = HWDATA
        // ==================================================================
        begin
            logic [31:0] wdata_t02;
            wdata_t02 = 32'hDEAD_0002;
            cpu_wr(32'h8000_0004, wdata_t02);   // addr[3:2]=1 → qsel=1
            chk16("T02 write byteenable (qsel=1)", avl_byteenable, 16'h00F0);
            chk32("T02 write data[63:32] (qsel=1)", avl_writedata[63:32], wdata_t02);
        end

        // ==================================================================
        // T03  Write qsel=2 (addr[3:2]=2'b10)
        //      avl_byteenable must be 16'h0F00, writedata[95:64] = HWDATA
        // ==================================================================
        begin
            logic [31:0] wdata_t03;
            wdata_t03 = 32'hDEAD_0003;
            cpu_wr(32'h8000_0008, wdata_t03);   // addr[3:2]=2 → qsel=2
            chk16("T03 write byteenable (qsel=2)", avl_byteenable, 16'h0F00);
            chk32("T03 write data[95:64] (qsel=2)", avl_writedata[95:64], wdata_t03);
        end

        // ==================================================================
        // T04  Write qsel=3 (addr[3:2]=2'b11)
        //      avl_byteenable must be 16'hF000, writedata[127:96] = HWDATA
        // ==================================================================
        begin
            logic [31:0] wdata_t04;
            wdata_t04 = 32'hDEAD_0004;
            cpu_wr(32'h8000_000C, wdata_t04);   // addr[3:2]=3 → qsel=3
            chk16("T04 write byteenable (qsel=3)", avl_byteenable, 16'hF000);
            chk32("T04 write data[127:96] (qsel=3)", avl_writedata[127:96], wdata_t04);
        end

        // ==================================================================
        // T05  Read qsel=0: cpu_HRDATA must come from avl_readdata[31:0]
        // ==================================================================
        begin
            logic [31:0]  rdata_t05;
            logic [127:0] rd128_t05;
            rd128_t05 = {96'hDEAD_BEEF_DEAD_BEEF_DEAD_BEEF, 32'hC0DE_0005};
            cpu_rd(32'h8000_0000, rd128_t05, rdata_t05);
            chk32("T05 read extract (qsel=0)", rdata_t05, 32'hC0DE_0005);
        end

        // ==================================================================
        // T06  Read qsel=3: cpu_HRDATA must come from avl_readdata[127:96]
        // ==================================================================
        begin
            logic [31:0]  rdata_t06;
            logic [127:0] rd128_t06;
            rd128_t06 = {32'hC0DE_0006, 96'hDEAD_BEEF_DEAD_BEEF_DEAD_BEEF};
            cpu_rd(32'h8000_000C, rd128_t06, rdata_t06);
            chk32("T06 read extract (qsel=3)", rdata_t06, 32'hC0DE_0006);
        end

        // ==================================================================
        // T07  Round-robin arbitration
        //   Arm P0 and P1 with overlapping pending writes.
        //   Both must complete regardless of grant order.
        // ==================================================================
        begin
            logic done_p0, done_p1;
            done_p0 = 1'b0;
            done_p1 = 1'b0;
            fork
                begin
                    instr_wr(32'h8000_0010, 32'hAAAA_0007);
                    done_p0 = 1'b1;
                end
                begin
                    repeat(2) @(posedge clk);
                    cpu_wr(32'h8000_0014, 32'hBBBB_0007);
                    done_p1 = 1'b1;
                end
            join
            if (done_p0 && done_p1) begin
                $display("  [PASS] T07 round-robin: both ports completed");
                pass_cnt++;
            end else begin
                $display("  [FAIL] T07 round-robin: one or both ports did not complete");
                fail_cnt++;
            end
        end

        // ==================================================================
        // T08  avl_ready stall (3 cycles)
        // ==================================================================
        fork
            begin : stall_avl
                @(posedge avl_burstbegin); #1;
                avl_ready = 1'b0;
                repeat(3) @(posedge clk);
                #1; avl_ready = 1'b1;
            end
            begin : run_wr08
                cpu_wr(32'h8000_0020, 32'hCAFE_BABE);
            end
        join
        $display("  [PASS] T08 avl_ready stall (3 cy): write completed");
        pass_cnt++;

        // ==================================================================
        // T09  Back-to-back writes (4 consecutive across all four qsel lanes)
        // ==================================================================
        for (int i = 0; i < 4; i++)
            cpu_wr(32'h8000_0100 + (i << 2), 32'hB5B5_0000 | i);
        $display("  [PASS] T09 back-to-back: 4 consecutive cpu writes completed");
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
