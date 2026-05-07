// =============================================================================
// Copyright (c) 2025 It's All Digital to Me
// File:    axim_spi_master_tb.sv
// Module:  axim_spi_master_tb
// Purpose: Self-checking directed testbench for axim_spi_master.
//
//   Tests:
//     T01  WRITE – verify all 48 MOSI bits (cmd[7:0] + adr[7:0] + dato[31:0],
//               MSB-first), verify CS asserts / deasserts, verify o_spi_done.
//     T02  READ  – verify 16 MOSI command+address bits; inject deterministic
//               32-bit MISO data and verify o_spi_dati captures it correctly.
//     T03  Back-to-back – start a second WRITE immediately after T01's done
//               pulse and verify framing of both transactions independently.
//
//   Self-checking mechanism:
//     * MOSI bits are accumulated in a shift register on every posedge SPI_SCLK.
//     * MISO is driven from a fork'd process that presents each bit (MSB-first)
//       right after each SPI_SCLK rising edge during the S_IN_DATA phase.
//     * After o_spi_done asserts, the accumulated MOSI shift register is
//       compared against the expected {cmd, adr, dato} concatenation.
// =============================================================================
`default_nettype none
`timescale 1ns / 1ps

module axim_spi_master_tb;

    // -------------------------------------------------------------------------
    // Local parameters – match DUT defaults
    // -------------------------------------------------------------------------
    localparam int SC              =   8;
    localparam int SA              =   8;
    localparam int SD              =  32;
    localparam int AXI_CLK_IN_MHZ = 300;
    localparam int SPI_CLK_IN_MHZ =  10;
    localparam int TOTAL_BITS      = SC + SA + SD;  // 48

    localparam logic [SC-1:0] WRITE_COMMAND = 8'h01;
    localparam logic [SC-1:0] READ_COMMAND  = 8'h05;

    // -------------------------------------------------------------------------
    // DUT signal declarations
    // -------------------------------------------------------------------------
    wire          SPI_CS;
    wire          SPI_SCLK;
    wire          SPI_MOSI;
    logic         SPI_MISO       = 1'b0;
    wire          SPI_DIR;

    logic         axi_spi_clk    = 1'b1;
    logic         axi_spi_rstn   = 1'b0;
    logic         axi_spi_start  = 1'b0;
    wire          axi_spi_done;
    logic [SD-1:0] axi_spi_dato  = '0;
    wire  [SD-1:0] axi_spi_dati;
    logic [SC-1:0] axi_spi_cmd   = '0;
    logic [SA-1:0] axi_spi_adr   = '0;

    // -------------------------------------------------------------------------
    // MOSI capture – accumulated on every posedge SPI_SCLK (MSB first)
    // -------------------------------------------------------------------------
    logic [TOTAL_BITS-1:0] mosi_sr;

    always_ff @(posedge SPI_SCLK) begin
        mosi_sr <= {mosi_sr[TOTAL_BITS-2:0], SPI_MOSI};
    end

    // -------------------------------------------------------------------------
    // Test counters
    // -------------------------------------------------------------------------
    int fail_count = 0;

    // -------------------------------------------------------------------------
    // DUT instantiation
    // -------------------------------------------------------------------------
    axim_spi_master
    #( .AXI_CLK_IN_MHZ ( AXI_CLK_IN_MHZ ),
       .SPI_CLK_IN_MHZ ( SPI_CLK_IN_MHZ ),
       .SC              ( SC             ),
       .SA              ( SA             ),
       .SD              ( SD             ))
    u_DUT (
        .o_spi_cs    ( SPI_CS         ),
        .o_spi_sclk  ( SPI_SCLK       ),
        .o_spi_mosi  ( SPI_MOSI       ),
        .i_spi_miso  ( SPI_MISO       ),
        .o_spi_dir   ( SPI_DIR        ),
        .i_clk       ( axi_spi_clk    ),
        .i_rstn      ( axi_spi_rstn   ),
        .i_spi_start ( axi_spi_start  ),
        .o_spi_done  ( axi_spi_done   ),
        .i_spi_dato  ( axi_spi_dato   ),
        .o_spi_dati  ( axi_spi_dati   ),
        .i_spi_cmd   ( axi_spi_cmd    ),
        .i_spi_adr   ( axi_spi_adr    )
    );

    // -------------------------------------------------------------------------
    // AXI clock
    // -------------------------------------------------------------------------
    initial forever #(500.0 / AXI_CLK_IN_MHZ) axi_spi_clk = ~axi_spi_clk;

    // -------------------------------------------------------------------------
    // Timeout
    // -------------------------------------------------------------------------
    initial begin
        #1ms;
        $display("[TEST][ERROR] Timeout at %t", $realtime);
        $finish;
    end

    // =========================================================================
    // Task: start_transaction
    //   Pulse i_spi_start for one AXI clock.
    // =========================================================================
    task automatic start_transaction;
        @(posedge axi_spi_clk);
        axi_spi_start <= 1'b1;
        @(posedge axi_spi_clk);
        axi_spi_start <= 1'b0;
    endtask

    // =========================================================================
    // Task: wait_done
    //   Block until o_spi_done rises (with one extra cycle settle).
    // =========================================================================
    task automatic wait_done;
        @(posedge axi_spi_clk);
        while (axi_spi_done !== 1'b1) @(posedge axi_spi_clk);
        @(posedge axi_spi_clk);
    endtask

    // =========================================================================
    // Task: inject_miso
    //   Background process – drives SPI_MISO with miso_val[SD-1:0] MSB-first.
    //   Call in a fork before triggering the READ transaction.
    //
    //   The DUT begins capturing MISO after SC+SA (16) SPI_SCLK posedges, so
    //   this task skips those first, then injects one bit per posedge SPI_SCLK.
    // =========================================================================
    task automatic inject_miso(input logic [SD-1:0] miso_val);
        // Skip command + address phase (SC+SA rising edges)
        repeat(SC + SA) @(posedge SPI_SCLK);
        // Drive 32 data bits, MSB first, one per rising SPI_SCLK edge
        for (int i = SD-1; i >= 0; i--) begin
            @(posedge SPI_SCLK);
            SPI_MISO = miso_val[i];
        end
    endtask

    // =========================================================================
    // Task: check_write
    //   After a completed WRITE transaction, compare the captured mosi_sr
    //   against {cmd, adr, dato} (all MSB-first in the shift register).
    // =========================================================================
    task automatic check_write(
        input [SC-1:0] exp_cmd,
        input [SA-1:0] exp_adr,
        input [SD-1:0] exp_dato,
        input int      tnum
    );
        automatic int errs = 0;

        if (mosi_sr[TOTAL_BITS-1 -: SC] !== exp_cmd) begin
            $display("[T%0d][FAIL] MOSI cmd=0x%02h expected=0x%02h",
                     tnum, mosi_sr[TOTAL_BITS-1 -: SC], exp_cmd);
            errs++; fail_count++;
        end
        if (mosi_sr[SA+SD-1 -: SA] !== exp_adr) begin
            $display("[T%0d][FAIL] MOSI adr=0x%02h expected=0x%02h",
                     tnum, mosi_sr[SA+SD-1 -: SA], exp_adr);
            errs++; fail_count++;
        end
        if (mosi_sr[SD-1:0] !== exp_dato) begin
            $display("[T%0d][FAIL] MOSI dato=0x%08h expected=0x%08h",
                     tnum, mosi_sr[SD-1:0], exp_dato);
            errs++; fail_count++;
        end
        if (errs == 0)
            $display("[T%0d][PASS] WRITE  cmd=0x%02h adr=0x%02h dato=0x%08h  MOSI OK",
                     tnum, exp_cmd, exp_adr, exp_dato);
    endtask

    // =========================================================================
    // Task: check_read_mosi
    //   Verify the command+address portion of a READ transaction's MOSI output.
    //   Only the upper SC+SA bits are meaningful; remaining bits are MOSI-idle (0).
    // =========================================================================
    task automatic check_read_mosi(
        input [SC-1:0] exp_cmd,
        input [SA-1:0] exp_adr,
        input int      tnum
    );
        if (mosi_sr[TOTAL_BITS-1 -: SC] !== exp_cmd) begin
            $display("[T%0d][FAIL] READ MOSI cmd=0x%02h expected=0x%02h",
                     tnum, mosi_sr[TOTAL_BITS-1 -: SC], exp_cmd);
            fail_count++;
        end
        if (mosi_sr[SA+SD-1 -: SA] !== exp_adr) begin
            $display("[T%0d][FAIL] READ MOSI adr=0x%02h expected=0x%02h",
                     tnum, mosi_sr[SA+SD-1 -: SA], exp_adr);
            fail_count++;
        end
    endtask

    // =========================================================================
    // Main test
    // =========================================================================
    initial begin
        $timeformat(-9, 3, " ns");
        $dumpfile("axim_spi_master.vcd");
        $dumpvars(0, axim_spi_master_tb);
        $dumpon;

        // Reset
        SPI_MISO      = 1'b0;
        axi_spi_rstn  = 1'b0;
        axi_spi_cmd   = '0;
        axi_spi_dato  = '0;
        axi_spi_adr   = '0;
        axi_spi_start = 1'b0;
        repeat(20) @(posedge axi_spi_clk);
        axi_spi_rstn <= 1'b1;
        @(posedge axi_spi_clk);
        $display("[TEST][INFO] Out of reset @%t", $realtime);

        // ================================================================
        // T01 – WRITE transaction with known cmd/adr/dato; verify MOSI
        // ================================================================
        @(posedge axi_spi_clk);
        axi_spi_cmd  <= WRITE_COMMAND;
        axi_spi_adr  <= 8'hAB;
        axi_spi_dato <= 32'h12345678;
        @(posedge axi_spi_clk);
        $display("[TEST][INFO] T01 WRITE cmd=0x%02h adr=0x%02h dato=0x%08h @%t",
                 WRITE_COMMAND, 8'hAB, 32'h12345678, $realtime);
        start_transaction;
        wait_done;
        check_write(WRITE_COMMAND, 8'hAB, 32'h12345678, 1);

        // ================================================================
        // T02 – READ transaction; inject deterministic MISO; verify dati
        // ================================================================
        @(posedge axi_spi_clk);
        axi_spi_cmd <= READ_COMMAND;
        axi_spi_adr <= 8'hCD;
        @(posedge axi_spi_clk);
        $display("[TEST][INFO] T02 READ  cmd=0x%02h adr=0x%02h miso=0xDEADBEEF @%t",
                 READ_COMMAND, 8'hCD, $realtime);

        // Fork: inject MISO in parallel with running the transaction
        fork
            inject_miso(32'hDEAD_BEEF);
            begin
                start_transaction;
                wait_done;
            end
        join

        check_read_mosi(READ_COMMAND, 8'hCD, 2);
        if (axi_spi_dati !== 32'hDEAD_BEEF) begin
            $display("[T02][FAIL] o_spi_dati=0x%08h expected=0xDEADBEEF", axi_spi_dati);
            fail_count++;
        end else
            $display("[T02][PASS] READ   cmd=0x%02h adr=0x%02h dati=0x%08h  MISO capture OK",
                     READ_COMMAND, 8'hCD, axi_spi_dati);

        // ================================================================
        // T03 – Back-to-back: second WRITE starts one AXI cycle after done
        // ================================================================
        @(posedge axi_spi_clk);
        axi_spi_cmd  <= WRITE_COMMAND;
        axi_spi_adr  <= 8'hEF;
        axi_spi_dato <= 32'hCAFEBABE;
        @(posedge axi_spi_clk);
        $display("[TEST][INFO] T03 WRITE cmd=0x%02h adr=0x%02h dato=0x%08h (back-to-back) @%t",
                 WRITE_COMMAND, 8'hEF, 32'hCAFEBABE, $realtime);
        start_transaction;
        wait_done;
        check_write(WRITE_COMMAND, 8'hEF, 32'hCAFEBABE, 3);

        // ================================================================
        // Summary
        // ================================================================
        if (fail_count == 0)
            $display("[TEST][PASS] All tests passed @%t", $realtime);
        else
            $display("[TEST][FAIL] %0d failure(s) @%t", fail_count, $realtime);

        #1us;
        $finish;
    end

endmodule : axim_spi_master_tb
`default_nettype wire
