//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        spi_master_tb.sv
// Module:      spi_master_tb
// Description: Directed, self-checking testbench for the spi_master core.
//
//              A lightweight SPI-slave model samples MOSI on the rising SCLK
//              edge (CPOL=0/CPHA=0) while the master is driving (o_spi_dir=1),
//              and presents a read pattern on MISO MSB-first during the read
//              phase (o_spi_dir=0). Tests cover reset/idle, a full write
//              (command+address+data), a read, and a command-only transaction.
//
//              Runs under Icarus Verilog (`make iverilog_all`). Uses a small
//              AXI/SPI clock ratio (CD=2) so the FSM sequences quickly.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module spi_master_tb;

    // Small clock ratio for fast simulation: CP = 4/1 = 4, CD = 2.
    localparam int AXI_CLK_IN_MHZ = 4;
    localparam int SPI_CLK_IN_MHZ = 1;
    localparam int SC = 8, SA = 8, SD = 8;
    localparam int CPOL = 0, CPHA = 0, NUM_CS = 1;
    localparam logic [SC-1:0] WRITE_CMD = 8'h01;
    localparam logic [SC-1:0] READ_CMD  = 8'h05;

    // DUT controller-side signals
    logic          clk = 1'b0;
    logic          rst_n;
    logic          spi_start;
    logic          spi_done;
    logic [SD-1:0] spi_dato, spi_dati;
    logic [SC-1:0] spi_cmd;
    logic [SA-1:0] spi_adr;
    logic          spi_adr_en, spi_dat_en;
    logic          spi_cs_sel = 1'b0;

    // DUT SPI-bus signals
    wire [NUM_CS-1:0] spi_cs;
    wire              spi_sclk;
    wire              spi_mosi;
    wire              spi_dir;
    wire              spi_miso;

    int pass_count = 0;
    int fail_count = 0;

    // 100 MHz sim clock (only the AXI/SPI ratio matters, not the absolute rate)
    always #5 clk = ~clk;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    spi_master #(
        .AXI_CLK_IN_MHZ(AXI_CLK_IN_MHZ), .SPI_CLK_IN_MHZ(SPI_CLK_IN_MHZ),
        .SC(SC), .SA(SA), .SD(SD), .CPOL(CPOL), .CPHA(CPHA), .NUM_CS(NUM_CS)
    ) dut (
        .o_spi_cs   (spi_cs),   .o_spi_sclk (spi_sclk), .o_spi_mosi (spi_mosi),
        .i_spi_miso (spi_miso), .o_spi_dir  (spi_dir),
        .i_clk      (clk),      .i_rst_n     (rst_n),     .i_spi_start(spi_start),
        .o_spi_done (spi_done), .i_spi_dato (spi_dato), .o_spi_dati (spi_dati),
        .i_spi_cmd  (spi_cmd),  .i_spi_adr  (spi_adr),  .i_spi_cs_sel(spi_cs_sel),
        .i_spi_adr_en(spi_adr_en), .i_spi_dat_en(spi_dat_en)
    );

    //-----------------------------------------------------------------------------------
    // SPI-slave model
    //   - Capture MOSI on the rising SCLK edge while the master drives (dir=1).
    //   - Present rd_pattern MSB-first on MISO during the read phase (dir=0).
    //-----------------------------------------------------------------------------------
    logic [SC+SA+SD-1:0] mosi_cap;
    int                  mosi_bits;
    always @(posedge spi_sclk) begin
        if (spi_dir) begin
            mosi_cap  <= {mosi_cap[SC+SA+SD-2:0], spi_mosi};
            mosi_bits <= mosi_bits + 1;
        end
    end

    // rd_idx starts at -1 so the first data-phase sample (which arrives one SCLK
    // fall after IN_DATA is entered) lands on the MSB; it then advances one bit
    // per SCLK fall, MSB-first.
    logic [SD-1:0] rd_pattern;
    int            rd_idx;
    always @(negedge spi_sclk or posedge spi_dir) begin
        if (spi_dir) rd_idx <= -1;
        else         rd_idx <= rd_idx + 1;
    end
    assign spi_miso = (!spi_dir && rd_idx < SD)
                    ? rd_pattern[SD-1 - ((rd_idx < 0) ? 0 : rd_idx)] : 1'b0;

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    task automatic check(input string name, input logic cond);
        if (cond) begin pass_count++; $display("[PASS] %s", name); end
        else      begin fail_count++; $display("[FAIL] %s", name); end
    endtask

    task automatic run_txn(input [SC-1:0] cmd, input [SA-1:0] adr, input [SD-1:0] dato,
                           input logic adr_en, input logic dat_en);
        @(negedge clk);
        spi_cmd = cmd; spi_adr = adr; spi_dato = dato;
        spi_adr_en = adr_en; spi_dat_en = dat_en;
        mosi_cap = '0; mosi_bits = 0;
        spi_start = 1'b1;
        @(negedge clk); spi_start = 1'b0;
        wait (spi_done == 1'b0);   // transaction started
        wait (spi_done == 1'b1);   // transaction finished
        @(negedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    initial begin
        rst_n = 1'b0; spi_start = 1'b0; spi_dato = '0; spi_cmd = '0; spi_adr = '0;
        spi_adr_en = 1'b0; spi_dat_en = 1'b0; rd_pattern = 8'hA5;
        mosi_cap = '0; mosi_bits = 0;
        repeat (4) @(negedge clk);

        // T1 - reset / idle
        check("T1 idle: o_spi_done high after reset", spi_done === 1'b1);
        check("T1 idle: o_spi_cs deasserted (high)",  spi_cs   === 1'b1);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        // T2 - full write: command + address + data
        run_txn(WRITE_CMD, 8'h3C, 8'h5A, 1'b1, 1'b1);
        check("T2 write: MOSI bit count == SC+SA+SD", mosi_bits == (SC+SA+SD));
        check("T2 write: MOSI stream == {cmd,adr,data}",
              mosi_cap[SC+SA+SD-1:0] === {WRITE_CMD, 8'h3C, 8'h5A});
        check("T2 write: o_spi_done high after txn", spi_done === 1'b1);
        check("T2 write: o_spi_cs high after txn",   spi_cs   === 1'b1);

        // T3 - read: command + address, then SD bits shifted in from MISO
        rd_pattern = 8'hA5;
        run_txn(READ_CMD, 8'h11, 8'h00, 1'b1, 1'b1);
        check("T3 read: captured data == rd_pattern (0xA5)", spi_dati === 8'hA5);

        // T4 - command-only: address + data phases skipped
        run_txn(WRITE_CMD, 8'h00, 8'h00, 1'b0, 1'b0);
        check("T4 cmd-only: MOSI bit count == SC", mosi_bits == SC);
        check("T4 cmd-only: MOSI stream == cmd",   mosi_cap[SC-1:0] === WRITE_CMD);

        // Summary
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[spi_master_tb] SIMULATION PASS");
        else                 $display("[spi_master_tb] SIMULATION FAIL");
        if (fail_count != 0) $fatal(1, "spi_master_tb: %0d checks failed", fail_count);
        $finish;
    end

    // Watchdog
    initial begin
        #100000;
        $fatal(1, "spi_master_tb: timeout (no completion)");
    end

endmodule : spi_master_tb
`default_nettype wire
