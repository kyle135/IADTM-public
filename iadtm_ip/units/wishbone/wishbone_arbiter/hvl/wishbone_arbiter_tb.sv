//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        wishbone_arbiter_tb.sv
// Module:      wishbone_arbiter_tb
// Description: Directed testbench for `wishbone_address_decoder` and its legacy `wishbone_arbiter`
//              wrapper (wishbone_arbiter.sv); both must give identical results.
//
// DUT behaviour (combinational):
//   i_adr[31:0] → o_chip_en[1:0]   (legacy ports: memoryAddress_i → chipEnable_o)
//
//   casez:
//     32'h0???_????  → 2'b01   (bit 31 = 0)
//     32'h8???_????  → 2'b10   (bit 31 = 1, bit 30..28 = 000 → msb nibble = 8)
//     default        → 2'b00
//
// The casez patterns match on the high byte:
//   32'h0???????: bit 31 = 0
//   32'h8???????: bits[31:28] = 4'h8 (i.e., 1000)
//
// Test plan:
//   T1: Representative addresses in the 0x0xxx_xxxx bank → 2'b01
//   T2: Representative addresses in the 0x8xxx_xxxx bank → 2'b10
//   T3: Addresses in other banks (e.g. 0x4000_0000, 0xFFFF_FFFF) → 2'b00
//   T4: Boundary addresses (0x0000_0000, 0x0FFF_FFFF, 0x8000_0000, 0x8FFF_FFFF)
//   T5: Every high nibble with all-zero and all-one low bits
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module wishbone_arbiter_tb;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg  [31:0] adr;
    wire [ 1:0] chip_en;           // wishbone_address_decoder
    wire [ 1:0] legacy_chip_en;    // arbiter (compatibility wrapper)

    //-----------------------------------------------------------------------------------
    // DUTs
    //-----------------------------------------------------------------------------------
    wishbone_address_decoder u_dut (
        .i_adr     (adr    ),
        .o_chip_en (chip_en)
    );

    wishbone_arbiter u_legacy (
        .memoryAddress_i (adr           ),
        .chipEnable_o    (legacy_chip_en)
    );

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check(
        input string       lbl,
        input logic [31:0] addr,
        input logic [ 1:0] exp,
        input logic [ 1:0] got
    );
        if (exp !== got) begin
            $display("[FAIL] %s addr=0x%08h : expected=2'b%02b got=2'b%02b",
                     lbl, addr, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s addr=0x%08h → chipEnable=2'b%02b", lbl, addr, got);
            pass_count++;
        end
    endtask

    task automatic apply(input logic [31:0] addr, input logic [1:0] exp, input string lbl);
        adr = addr;
        #1ns;  // combinational settle
        check(lbl, addr, exp, chip_en);
        check({lbl, "_legacy"}, addr, exp, legacy_chip_en);
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin
        $dumpfile("wishbone_arbiter.vcd");
        $dumpvars(0, wishbone_arbiter_tb);

        //----------------------------------------------------------------------
        // T1: 0x0xxx_xxxx bank → chipEnable = 2'b01
        //----------------------------------------------------------------------
        $display("--- T1: 0x0xxx_xxxx bank ---");
        apply(32'h0000_0000, 2'b01, "T1_base");
        apply(32'h0000_0001, 2'b01, "T1_base+1");
        apply(32'h0123_4567, 2'b01, "T1_mid");
        apply(32'h0FFF_FFFF, 2'b01, "T1_top");

        //----------------------------------------------------------------------
        // T2: 0x8xxx_xxxx bank → chipEnable = 2'b10
        //----------------------------------------------------------------------
        $display("--- T2: 0x8xxx_xxxx bank ---");
        apply(32'h8000_0000, 2'b10, "T2_base");
        apply(32'h8000_0001, 2'b10, "T2_base+1");
        apply(32'h8ABC_DEF0, 2'b10, "T2_mid");
        apply(32'h8FFF_FFFF, 2'b10, "T2_top");

        //----------------------------------------------------------------------
        // T3: Other banks → chipEnable = 2'b00
        //----------------------------------------------------------------------
        $display("--- T3: default (unrecognised) bank ---");
        apply(32'h4000_0000, 2'b00, "T3_0x4");
        apply(32'h4FFF_FFFF, 2'b00, "T3_0x4_top");
        apply(32'hC000_0000, 2'b00, "T3_0xC");
        apply(32'hFFFF_FFFF, 2'b00, "T3_all_ones");
        apply(32'h1000_0000, 2'b00, "T3_0x1");
        apply(32'h7FFF_FFFF, 2'b00, "T3_0x7_top");
        apply(32'h9000_0000, 2'b00, "T3_0x9");

        //----------------------------------------------------------------------
        // T4: Exact boundary addresses
        //----------------------------------------------------------------------
        $display("--- T4: boundary ---");
        // First and last addresses of each recognised bank
        apply(32'h0000_0000, 2'b01, "T4_bank0_first");
        apply(32'h0FFF_FFFF, 2'b01, "T4_bank0_last");
        apply(32'h8000_0000, 2'b10, "T4_bank8_first");
        apply(32'h8FFF_FFFF, 2'b10, "T4_bank8_last");

        //----------------------------------------------------------------------
        // T5: Every high nibble, low 28 bits all zero and all one
        //----------------------------------------------------------------------
        $display("--- T5: all high nibbles ---");
        for (int n = 0; n < 16; n++) begin
            apply({n[3:0], 28'h000_0000}, (n == 0) ? 2'b01 : (n == 8) ? 2'b10 : 2'b00,
                  $sformatf("T5_nib%0h_lo0", n));
            apply({n[3:0], 28'hFFF_FFFF}, (n == 0) ? 2'b01 : (n == 8) ? 2'b10 : 2'b00,
                  $sformatf("T5_nib%0h_lo1", n));
        end

        //----------------------------------------------------------------------
        // Summary
        //----------------------------------------------------------------------
        $display("[SUMMARY] wishbone_arbiter_tb: %0d passed, %0d failed.", pass_count, fail_count);
        if (fail_count > 0) $finish(1);
        else                $finish(0);
    end

endmodule : wishbone_arbiter_tb
`default_nettype wire
