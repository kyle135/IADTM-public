//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sram_memory_interface_tb.sv
// Module:      sram_memory_interface_tb
// Description: Directed testbench for the `sram_memory_interface` pass-through stub.
//
// DUT behaviour (stub pass-throughs):
//   clk_o             = clk_i
//   addr_o            = addr_i
//   addr_valid_o      = go_i
//   chip_enable_o     = go_i
//   output_enable_o   = go_i & ~we_i   (read  cycle)
//   write_en_o        = go_i &  we_i   (write cycle)
//   lower_byte_en_o   = go_i
//   upper_byte_en_o   = go_i
//   cntl_reg_enable_o = 0
//   data_o            = we_i ? 0 : data_io   (driven by SRAM model)
//   data_io           = we_i ? data_i : 'z
//
// Test Plan:
//   T1: Idle (go_i=0)  – chip_enable_o, write_en_o, output_enable_o all low.
//   T2: Read  cycle    – go_i=1, we_i=0 → output_enable_o high, data_o=SRAM data.
//   T3: Write cycle    – go_i=1, we_i=1 → write_en_o high, data_io=data_i.
//   T4: Address pass-through – addr_o tracks addr_i.
//   T5: Clock pass-through  – clk_o follows clk_i.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module sram_memory_interface_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int AW = 26;
    localparam int DW = 16;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit              clk_i   = 1'b0;
    bit [AW-1:0]     addr_i  = '0;
    bit              we_i    = 1'b0;
    bit [DW-1:0]     data_i  = '0;
    bit              go_i    = 1'b0;

    wire             clk_o;
    wire [AW-1:0]    addr_o;
    wire             addr_valid_o;
    wire             cntl_reg_enable_o;
    wire             chip_enable_o;
    wire             output_enable_o;
    wire             write_en_o;
    wire             lower_byte_en_o;
    wire             upper_byte_en_o;
    wire [DW-1:0]    data_o;
    wire             wait_i   = 1'b0;  // no wait states in stub
    wire [DW-1:0]    data_io;          // resolved by SRAM model below

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clocks
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk_i = ~clk_i;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #5us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // SRAM model – drives data_io during read cycles
    //-----------------------------------------------------------------------------------
    // Simple register: on write latch data_i; on read present it back.
    reg  [DW-1:0] sram_reg = DW'('hBEEF);
    // Tri-state: driven by SRAM only during read (output_enable_o high)
    assign data_io = output_enable_o ? sram_reg : {DW{1'bz}};
    // Update sram_reg on write
    always_ff @(posedge clk_i)
        if (write_en_o) sram_reg <= data_i;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    sram_memory_interface
    #(  .ADDR_WIDTH ( AW ),
        .DATA_WIDTH ( DW ))
    u_dut
    (   .clk_o             ( clk_o             ),
        .addr_o            ( addr_o            ),
        .addr_valid_o      ( addr_valid_o      ),
        .cntl_reg_enable_o ( cntl_reg_enable_o ),
        .chip_enable_o     ( chip_enable_o     ),
        .output_enable_o   ( output_enable_o   ),
        .write_en_o        ( write_en_o        ),
        .lower_byte_en_o   ( lower_byte_en_o   ),
        .upper_byte_en_o   ( upper_byte_en_o   ),
        .data_io           ( data_io           ),
        .wait_i            ( wait_i            ),
        .clk_i             ( clk_i             ),
        .addr_i            ( addr_i            ),
        .we_i              ( we_i              ),
        .data_i            ( data_i            ),
        .data_o            ( data_o            ),
        .go_i              ( go_i              ));

    //-----------------------------------------------------------------------------------
    // Check helper
    //-----------------------------------------------------------------------------------
    task automatic check_bit(input string lbl, input bit got, input bit exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=%0b exp=%0b @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s @%t", lbl, $realtime);
            pass_count++;
        end
    endtask

    task automatic check_data(input string lbl, input [DW-1:0] got, input [DW-1:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=0x%04h exp=0x%04h @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%04h @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    task automatic check_addr(input string lbl, input [AW-1:0] got, input [AW-1:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=0x%07h exp=0x%07h @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%07h @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("sram_memory_interface.vcd");
        $dumpvars(0, sram_memory_interface_tb);

        // ------------------------------------------------------------------
        // T1: Idle
        // ------------------------------------------------------------------
        $display("--- T1: Idle (go_i=0) ---");
        go_i  = 1'b0;
        we_i  = 1'b0;
        #1ns;
        check_bit("T1_chip_enable_lo",   chip_enable_o,   1'b0);
        check_bit("T1_write_en_lo",      write_en_o,      1'b0);
        check_bit("T1_output_enable_lo", output_enable_o, 1'b0);
        check_bit("T1_cntl_reg_lo",      cntl_reg_enable_o, 1'b0);

        // ------------------------------------------------------------------
        // T2: Read cycle
        // ------------------------------------------------------------------
        $display("--- T2: Read cycle ---");
        we_i  = 1'b0;
        go_i  = 1'b1;
        #1ns;
        check_bit("T2_chip_enable_hi",   chip_enable_o,   1'b1);
        check_bit("T2_output_enable_hi", output_enable_o, 1'b1);
        check_bit("T2_write_en_lo",      write_en_o,      1'b0);
        check_data("T2_data_o", data_o, sram_reg);
        go_i = 1'b0;
        #1ns;

        // ------------------------------------------------------------------
        // T3: Write cycle
        // ------------------------------------------------------------------
        $display("--- T3: Write cycle ---");
        we_i   = 1'b1;
        data_i = DW'('hCAFE);
        go_i   = 1'b1;
        #1ns;
        check_bit("T3_chip_enable_hi",   chip_enable_o,  1'b1);
        check_bit("T3_write_en_hi",      write_en_o,     1'b1);
        check_bit("T3_output_enable_lo", output_enable_o,1'b0);
        // data_io should carry data_i during write
        check_data("T3_data_io", data_io, DW'('hCAFE));
        @(posedge clk_i);   // let SRAM model latch
        go_i = 1'b0;
        we_i = 1'b0;
        #1ns;

        // ------------------------------------------------------------------
        // T4: Address pass-through
        // ------------------------------------------------------------------
        $display("--- T4: Address pass-through ---");
        addr_i = AW'('h1A2B3C);
        #1ns;
        check_addr("T4_addr_o", addr_o, AW'('h1A2B3C));

        // ------------------------------------------------------------------
        // T5: Clock pass-through (clk_o must toggle with clk_i)
        // ------------------------------------------------------------------
        $display("--- T5: Clock pass-through ---");
        begin
            automatic bit before_clk = clk_i;
            @(posedge clk_i);
            check_bit("T5_clk_o_hi", clk_o, 1'b1);
            @(negedge clk_i);
            check_bit("T5_clk_o_lo", clk_o, 1'b0);
        end

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : sram_memory_interface_tb
`default_nettype wire
