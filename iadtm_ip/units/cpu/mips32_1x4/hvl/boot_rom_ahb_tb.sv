`default_nettype none
`timescale 1ns/1ps
//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        boot_rom_ahb_tb.sv
//  Module:      boot_rom_ahb_tb
//  Description:
//      Checks boot_rom_ahb's AHB-Lite read path against a reference model. The model
//      reads HEX_FILE with $fscanf (not $readmemh) and holds the slave to what AHB-Lite
//      requires of it: in a data phase HRDATA is the word addressed in the address phase
//      before it, and HREADY is high. It also requires HRDATA to hold while nothing is
//      addressed to the ROM, as the GX150 instruction-port mux relies on.
//
//      Stimulus: a reset pulse, sequential fetches over the image and past its end
//      (zero fill), holds through IDLE, BUSY, deselected and reset cycles, the top word
//      and the wrap above it, writes (ignored), then N_RANDOM cycles of random traffic
//      with random upper address bits.
//
//      Run: make boot_rom_check (from the unit directory).
//---------------------------------------------------------------------------------------
module boot_rom_ahb_tb
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int DEPTH_WORDS = 4096,           // ROM depth (GX150: 4 K words = 16 KB)
    parameter     HEX_FILE    = "boot_rom.hex", // Image read by both the DUT and the model
    parameter int N_RANDOM    = 20000           // Random-traffic cycles
);

    localparam int          AWIDTH    = $clog2(DEPTH_WORDS);
    localparam logic [31:0] BOOT_BASE = 32'h1FC0_0000;
    localparam logic [31:0] IDX_MASK  = ((32'h1 << AWIDTH) - 1) << 2;   // HADDR word-index bits
    localparam logic [1:0]  IDLE = 2'b00, BUSY = 2'b01, NONSEQ = 2'b10, SEQ = 2'b11;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk;
    logic        rst_n  = 1'b0;
    logic        HSEL   = 1'b0;
    logic        HWRITE = 1'b0;
    logic [ 1:0] HTRANS = IDLE;
    logic [ 2:0] HSIZE  = 3'b010;
    logic [31:0] HADDR  = '0;
    logic [31:0] HWDATA = '0;
    wire  [31:0] HRDATA;
    wire         HREADY;

    initial clk = 1'b0;
    always #25ns clk = ~clk;                    // 20 MHz, the GX150 CPU clock

    mips32_1x4_boot_rom_ahb #(
        .DEPTH_WORDS ( DEPTH_WORDS ),
        .HEX_FILE    ( HEX_FILE    )
    ) u_dut (
        .clk    ( clk    ),
        .rst_n  ( rst_n  ),
        .HSEL   ( HSEL   ),
        .HWRITE ( HWRITE ),
        .HTRANS ( HTRANS ),
        .HSIZE  ( HSIZE  ),
        .HADDR  ( HADDR  ),
        .HWDATA ( HWDATA ),
        .HRDATA ( HRDATA ),
        .HREADY ( HREADY )
    );

    //-----------------------------------------------------------------------------------
    // Reference model
    //-----------------------------------------------------------------------------------
    logic [31:0]       ref_mem [DEPTH_WORDS];
    int                n_words   = 0;           // words in HEX_FILE
    logic              ref_valid = 1'b0;        // a read has been addressed
    logic [AWIDTH-1:0] ref_addr  = '0;          // word index of the last read addressed
    logic              last_read = 1'b0;        // the previous cycle addressed a read

    int n_checks = 0, n_fail = 0, n_nonzero = 0, n_hold = 0, n_reads = 0;

    function automatic void check();
        logic [31:0] exp;
        n_checks++;
        if (HREADY !== 1'b1) begin
            n_fail++;
            if (n_fail <= 10) $display("[FAIL] t=%0t HREADY=%b, expected 1", $time, HREADY);
        end
        if (ref_valid) begin
            exp = ref_mem[ref_addr];
            if (HRDATA !== exp) begin
                n_fail++;
                if (n_fail <= 10)
                    $display("[FAIL] t=%0t word %0d: HRDATA=%h, expected %h%s", $time,
                             ref_addr, HRDATA, exp, last_read ? "" : " (hold)");
            end else begin
                if (exp != 32'h0) n_nonzero++;
                if (!last_read)   n_hold++;
            end
        end
    endfunction

    // One bus cycle: check the data phase driven by the previous cycle, then drive the
    // next address phase (sampled by the DUT at the coming rising edge). Blocking
    // assignments at the falling edge keep the driver clear of verilator#8346.
    task automatic step(input logic sel, input logic [1:0] trans, input logic wr,
                        input logic [31:0] addr, input logic rstn = 1'b1);
        @(negedge clk);
        check();
        HSEL   = sel;
        HTRANS = trans;
        HWRITE = wr;
        HADDR  = addr;
        HWDATA = $urandom;
        HSIZE  = 3'b010;
        rst_n  = rstn;
        last_read = sel && trans[1];
        if (last_read) begin
            ref_addr  = addr[AWIDTH+1:2];
            ref_valid = 1'b1;
            n_reads++;
        end
    endtask

    function automatic logic [31:0] word_addr(input int unsigned w);
        return BOOT_BASE + (w << 2);
    endfunction

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        int          fd;
        logic [31:0] w;
        int unsigned idx;
        logic [31:0] a;

        foreach (ref_mem[i]) ref_mem[i] = '0;
        fd = $fopen(HEX_FILE, "r");
        if (fd == 0) begin
            $display("[FAIL] cannot open %s", HEX_FILE);
            $finish;
        end
        while ($fscanf(fd, "%h", w) == 1) begin
            if (n_words < DEPTH_WORDS) ref_mem[n_words] = w;
            n_words++;
        end
        $fclose(fd);
        if (n_words == 0 || n_words > DEPTH_WORDS) begin
            $display("[FAIL] %s holds %0d words; the ROM holds %0d", HEX_FILE, n_words, DEPTH_WORDS);
            n_fail++;
        end

        // Reset pulse with the bus idle, then release.
        repeat (4) step(1'b0, IDLE, 1'b0, '0, 1'b0);
        repeat (2) step(1'b0, IDLE, 1'b0, '0);

        // Sequential fetch over the image and 8 words past its end (zero fill).
        for (int i = 0; i < n_words + 8 && i < DEPTH_WORDS; i++)
            step(1'b1, (i == 0) ? NONSEQ : SEQ, 1'b0, word_addr(i));

        // HRDATA holds through IDLE, BUSY, deselected and reset cycles.
        step(1'b1, NONSEQ, 1'b0, word_addr(n_words / 2));
        repeat (4) step(1'b1, IDLE, 1'b0, word_addr(1));
        repeat (4) step(1'b1, BUSY, 1'b0, word_addr(2));
        repeat (4) step(1'b0, NONSEQ, 1'b0, word_addr(3));
        repeat (4) step(1'b0, IDLE, 1'b0, '0, 1'b0);   // rst_n is unused: data holds
        step(1'b0, IDLE, 1'b0, '0);

        // Top word, then the wrap above it (only HADDR[AWIDTH+1:2] is decoded).
        step(1'b1, NONSEQ, 1'b0, word_addr(DEPTH_WORDS - 1));
        step(1'b1, NONSEQ, 1'b0, word_addr(DEPTH_WORDS));
        step(1'b1, NONSEQ, 1'b0, word_addr(n_words - 1) | 32'h3);   // byte offset ignored

        // Writes are ignored: the image reads back unchanged.
        for (int i = 0; i < 8; i++) step(1'b1, NONSEQ, 1'b1, word_addr(i));
        for (int i = 0; i < 8; i++) step(1'b1, (i == 0) ? NONSEQ : SEQ, 1'b0, word_addr(i));

        // Random traffic; half the addresses fall in the image.
        for (int n = 0; n < N_RANDOM; n++) begin
            idx = ($urandom_range(1, 0) == 0) ? $urandom_range(n_words - 1, 0) : $urandom;
            a   = ($urandom & ~IDX_MASK) | ((32'(idx) << 2) & IDX_MASK);
            step($urandom_range(3, 0) != 0, 2'($urandom), $urandom_range(9, 0) == 0, a,
                 $urandom_range(99, 0) != 0);
        end
        step(1'b0, IDLE, 1'b0, '0);

        $display("[boot_rom_ahb_tb] DEPTH_WORDS=%0d image=%0d words: %0d checks, %0d reads, %0d nonzero words, %0d holds, %0d FAIL",
                 DEPTH_WORDS, n_words, n_checks, n_reads, n_nonzero, n_hold, n_fail);
        if (n_nonzero < n_words / 2) begin
            $display("[FAIL] only %0d nonzero words read back; the image did not load", n_nonzero);
            n_fail++;
        end
        $display("[boot_rom_ahb_tb] RESULT: %s", (n_fail == 0) ? "PASS" : "FAIL");
        $finish;
    end : STIMULUS

endmodule : boot_rom_ahb_tb
`default_nettype wire
