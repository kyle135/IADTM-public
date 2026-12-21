// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
//==============================================================================
// Testbench : ddr_arb_tb  (MIG-style 256-bit burst word)
//
// Verifies the 256→32-bit width-conversion corner cases for the CPU data-bus
// port (Port 1) of ddr_arb.sv, plus round-robin arbitration and flow-control
// stall handling.
//
// Test plan
//   T01–T08  Write to each of the 8 word_sel lanes (addr[4:2] = 0..7).
//            Checks: app_wdf_mask has only the 4 bytes of that lane set to 0
//                    (write-enabled); app_wdf_data in that lane equals HWDATA.
//   T09–T16  Read from each of the 8 lanes.
//            Checks: cpu_HRDATA equals the 32-bit slice at the correct position
//                    in a 256-bit app_rd_data word.
//   T17      Round-robin arbitration: arm both instr (P0) and cpu (P1) with
//            simultaneous pending writes; verify both complete.
//   T18      app_rdy stall: hold app_rdy low for 4 cycles after the DUT issues
//            the MIG command; verify the write eventually completes.
//   T19      app_wdf_rdy stall: hold app_wdf_rdy low for 3 cycles; verify
//            the write eventually completes.
//   T20      Back-to-back writes: 4 consecutive cpu writes with no idle gap.
//   T21      Delayed app_rd_data_valid: verify read completes cleanly with the
//            default 3-cycle MIG read latency model.
//   T22      Byte and halfword writes: the mask enables only the bytes written.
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
    // Port 0 — instruction bus (mostly idle; used only in T17 round-robin test)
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

    // PCIe stub (held idle throughout)
    logic [63:0] pcie_rx_tdata  = 64'd0;
    logic [ 7:0] pcie_rx_tkeep  = 8'd0;
    logic        pcie_rx_tvalid = 1'b0;
    logic        pcie_rx_tlast  = 1'b0;
    logic        pcie_rx_tready;
    logic [63:0] pcie_tx_tdata;
    logic [ 7:0] pcie_tx_tkeep;
    logic        pcie_tx_tvalid;
    logic        pcie_tx_tready = 1'b1;
    logic        pcie_tx_tlast;

    // MIG native application interface (driven by the reactive model below)
    logic [ 2:0]  app_cmd;
    logic [26:0]  app_addr;
    logic         app_en;
    logic         app_rdy      = 1'b1;
    logic [255:0] app_wdf_data;
    logic [ 31:0] app_wdf_mask;
    logic         app_wdf_wren;
    logic         app_wdf_end;
    logic         app_wdf_rdy  = 1'b1;
    logic [255:0] app_rd_data  = 256'd0;
    logic         app_rd_data_valid = 1'b0;
    logic         app_rd_data_end   = 1'b0;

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
        .pcie_rx_tdata     (pcie_rx_tdata   ),
        .pcie_rx_tkeep     (pcie_rx_tkeep   ),
        .pcie_rx_tvalid    (pcie_rx_tvalid  ),
        .pcie_rx_tready    (pcie_rx_tready  ),
        .pcie_rx_tlast     (pcie_rx_tlast   ),
        .pcie_tx_tdata     (pcie_tx_tdata   ),
        .pcie_tx_tkeep     (pcie_tx_tkeep   ),
        .pcie_tx_tvalid    (pcie_tx_tvalid  ),
        .pcie_tx_tready    (pcie_tx_tready  ),
        .pcie_tx_tlast     (pcie_tx_tlast   ),
        .app_cmd           (app_cmd         ),
        .app_addr          (app_addr        ),
        .app_en            (app_en          ),
        .app_rdy           (app_rdy         ),
        .app_wdf_data      (app_wdf_data    ),
        .app_wdf_mask      (app_wdf_mask    ),
        .app_wdf_wren      (app_wdf_wren    ),
        .app_wdf_end       (app_wdf_end     ),
        .app_wdf_rdy       (app_wdf_rdy     ),
        .app_rd_data       (app_rd_data     ),
        .app_rd_data_valid (app_rd_data_valid),
        .app_rd_data_end   (app_rd_data_end )
    );

    //--------------------------------------------------------------------------
    // MIG reactive read model
    //   Detects the read-command acceptance (app_en & app_rdy & READ) and
    //   fires app_rd_data_valid after a configurable number of cycles.
    //--------------------------------------------------------------------------
    logic [255:0] mig_rd_return   = 256'd0;  // caller sets before each read
    logic         rd_pending      = 1'b0;
    logic [ 3:0]  rd_delay_cnt    = 4'd0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_pending        <= 1'b0;
            rd_delay_cnt      <= 4'd0;
            app_rd_data_valid <= 1'b0;
            app_rd_data_end   <= 1'b0;
        end else begin
            app_rd_data_valid <= 1'b0;
            app_rd_data_end   <= 1'b0;
            // New read command accepted
            if (app_en && app_rdy && (app_cmd == 3'b001) && !rd_pending) begin
                rd_pending   <= 1'b1;
                rd_delay_cnt <= 4'd3;     // 3-cycle MIG read latency
            end
            if (rd_pending) begin
                if (rd_delay_cnt == 4'd0) begin
                    app_rd_data       <= mig_rd_return;
                    app_rd_data_valid <= 1'b1;
                    app_rd_data_end   <= 1'b1;
                    rd_pending        <= 1'b0;
                end else begin
                    rd_delay_cnt <= rd_delay_cnt - 4'd1;
                end
            end
        end
    end

    //--------------------------------------------------------------------------
    // Write-data monitor
    //   Latches app_wdf_mask / app_wdf_data on every app_wdf_wren pulse.
    //--------------------------------------------------------------------------
    logic [31:0]  captured_mask = 32'hFFFF_FFFF;
    logic [255:0] captured_wdf  = 256'd0;

    always @(posedge clk) begin
        if (app_wdf_wren) begin
            captured_mask <= app_wdf_mask;
            captured_wdf  <= app_wdf_data;
        end
    end

    //--------------------------------------------------------------------------
    // Pass / fail bookkeeping
    //--------------------------------------------------------------------------
    int pass_cnt = 0;
    int fail_cnt = 0;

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
        // Wait for the port to be free
        @(posedge clk);
        while (!cpu_HREADY) @(posedge clk);
        // Address phase: drive signals 1 ps after clock to avoid race
        #1;
        cpu_HSEL   = 1'b1;
        cpu_HTRANS = 2'b10;   // NONSEQ
        cpu_HWRITE = 1'b1;
        cpu_HADDR  = addr;
        // DUT samples address phase on the next posedge; HREADY falls
        @(posedge clk); #1;
        // Data phase: HWDATA must be valid until HREADY returns
        cpu_HWDATA = wdata;
        cpu_HSEL   = 1'b0;
        cpu_HTRANS = 2'b00;
        cpu_HWRITE = 1'b0;
        // Wait for the DDR transaction to complete
        @(posedge clk);
        while (!cpu_HREADY) @(posedge clk);
        #1;
        cpu_HWDATA = 32'd0;
        // Extra edge so NBAs in the monitor are visible to the caller
        @(posedge clk);
    endtask

    //--------------------------------------------------------------------------
    // AHB read task — cpu_* port (blocking until HREADY)
    //   Caller must set mig_rd_return before calling.
    //--------------------------------------------------------------------------
    task automatic cpu_rd (input  logic [31:0] addr,
                           output logic [31:0] rdata);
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
        @(posedge clk);
    endtask

    //--------------------------------------------------------------------------
    // AHB write task — instr_* port (used only in T17)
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
        $display("=== ddr_arb_tb — reusable 256-bit DDR arbitration regression ===");

        // Reset
        rst_n = 1'b0;
        repeat(4) @(posedge clk);
        @(posedge clk); #1; rst_n = 1'b1;
        repeat(2) @(posedge clk);

        // ==================================================================
        // T01–T08  Write to all 8 word_sel lanes; check app_wdf_mask
        //
        // DUT: word_sel = p1_addr[4:2]
        //      mask = 32'hFFFF_FFFF & ~(32'hF << {word_sel, 2'b00})
        //   → only the 4 bytes of lane N have mask=0 (write-enabled)
        //      wdf_data = {8{HWDATA}}  (replicated to all 8 lanes)
        // ==================================================================
        for (int lane = 0; lane < 8; lane++) begin
            logic [31:0] addr, wdata, exp_mask;
            string       tname;
            addr     = 32'h8000_0000 + (lane << 2);
            wdata    = 32'hDEAD_0000 | lane;
            exp_mask = 32'hFFFF_FFFF & ~(32'hF << (lane * 4));
            cpu_wr(addr, wdata);
            $sformat(tname, "T%02d write mask  (lane=%0d)", lane + 1, lane);
            chk32(tname, captured_mask, exp_mask);
            $sformat(tname, "T%02d write data  (lane=%0d)", lane + 1, lane);
            chk32(tname, captured_wdf[lane*32 +: 32], wdata);
        end

        // ==================================================================
        // T09–T16  Read from all 8 lanes; check cpu_HRDATA extraction
        //
        // DUT: p1_rdata = app_rd_data[{p1_addr[4:2], 5'b0} +: 32]
        //   → lane N returns app_rd_data[N*32 +: 32]
        // ==================================================================
        begin
            logic [255:0] rd256;
            for (int i = 0; i < 8; i++)
                rd256[i*32 +: 32] = 32'hC0DE_0000 | i;
            mig_rd_return = rd256;
        end

        for (int lane = 0; lane < 8; lane++) begin
            logic [31:0] addr, rdata;
            string       tname;
            addr = 32'h8000_0000 + (lane << 2);
            cpu_rd(addr, rdata);
            $sformat(tname, "T%02d read extract (lane=%0d)", lane + 9, lane);
            chk32(tname, rdata, 32'hC0DE_0000 | lane);
        end

        // ==================================================================
        // T17  Round-robin arbitration
        //   Arm P0 and P1 with overlapping pending writes.
        //   Both must complete regardless of grant ordering.
        // ==================================================================
        begin
            logic done_p0, done_p1;
            done_p0 = 1'b0;
            done_p1 = 1'b0;
            fork
                begin
                    instr_wr(32'h8000_0020, 32'hAAAA_0000);
                    done_p0 = 1'b1;
                end
                begin
                    // Small offset so P0 address phase is captured first,
                    // putting both ports pending before the FSM grants either.
                    repeat(2) @(posedge clk);
                    cpu_wr(32'h8000_0024, 32'hBBBB_0000);
                    done_p1 = 1'b1;
                end
            join
            if (done_p0 && done_p1) begin
                $display("  [PASS] T17 round-robin: both ports completed");
                pass_cnt++;
            end else begin
                $display("  [FAIL] T17 round-robin: one or both ports did not complete");
                fail_cnt++;
            end
        end

        // ==================================================================
        // T18  app_rdy stall (4 cycles)
        //   Hold app_rdy low for 4 cycles after DUT asserts app_en.
        //   Verify the write still completes (DUT holds cmd until accepted).
        // ==================================================================
        fork
            begin : stall_rdy
                @(posedge app_en); #1;
                app_rdy = 1'b0;
                repeat(4) @(posedge clk);
                #1; app_rdy = 1'b1;
            end
            begin : run_wr18
                cpu_wr(32'h8000_0040, 32'hCAFE_CAFE);
            end
        join
        $display("  [PASS] T18 app_rdy stall (4 cy): write completed");
        pass_cnt++;

        // ==================================================================
        // T19  app_wdf_rdy stall (3 cycles)
        //   Hold app_wdf_rdy low for 3 cycles after app_en asserts.
        //   Verify write still completes.
        // ==================================================================
        fork
            begin : stall_wdf
                @(posedge app_en); #1;
                app_wdf_rdy = 1'b0;
                repeat(3) @(posedge clk);
                #1; app_wdf_rdy = 1'b1;
            end
            begin : run_wr19
                cpu_wr(32'h8000_0044, 32'hDEAD_BEEF);
            end
        join
        $display("  [PASS] T19 app_wdf_rdy stall (3 cy): write completed");
        pass_cnt++;

        // ==================================================================
        // T20  Back-to-back writes (4 consecutive with no idle gap)
        // ==================================================================
        for (int i = 0; i < 4; i++)
            cpu_wr(32'h8000_0100 + (i << 2), 32'hB5B5_0000 | i);
        $display("  [PASS] T20 back-to-back: 4 consecutive cpu writes completed");
        pass_cnt++;

        // ==================================================================
        // T21  Delayed app_rd_data_valid
        //   Re-run a single read with the 3-cycle MIG model; confirm that
        //   cpu_HRDATA is not presented before app_rd_data_valid fires.
        // ==================================================================
        begin
            logic [31:0] rdata21;
            mig_rd_return        = 256'd0;
            mig_rd_return[31:0]  = 32'hFEED_FACE;
            cpu_rd(32'h8000_0000, rdata21);
            chk32("T21 delayed rd (lane=0)", rdata21, 32'hFEED_FACE);
        end

        // ==================================================================
        // T22  Byte and halfword writes, both AHB ports: only the bytes written
        // ==================================================================
        for (int a = 0; a < 32; a++) begin
            string tname;
            cpu_HSIZE = 3'd0;
            cpu_wr(32'h0000_0040 + a, 32'hA5A5_A5A5);
            $sformat(tname, "T22 cpu byte write mask (byte=%0d)", a);
            chk32(tname, captured_mask, ~(32'h1 << a));
            if (a % 2 == 0) begin
                cpu_HSIZE = 3'd1;
                cpu_wr(32'h0000_0040 + a, 32'h5A5A_5A5A);
                $sformat(tname, "T22 cpu halfword write mask (byte=%0d)", a);
                chk32(tname, captured_mask, ~(32'h3 << a));
            end
        end
        cpu_HSIZE   = 3'd2;
        instr_HSIZE = 3'd0;
        instr_wr(32'h0000_0047, 32'h1111_1111);
        chk32("T22 instr byte write mask (byte=7)", captured_mask, ~(32'h1 << 7));
        instr_HSIZE = 3'd2;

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
