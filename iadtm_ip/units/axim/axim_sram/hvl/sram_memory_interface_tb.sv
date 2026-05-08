`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// sram_memory_interface_tb - directed self-checking TB.
// DUT is a combinational pass-through stub (no registers):
//   clk_o             = clk_i
//   addr_o            = addr_i
//   addr_valid_o      = go_i
//   chip_enable_o     = go_i
//   output_enable_o   = go_i & ~we_i
//   write_en_o        = go_i &  we_i
//   lower/upper_byte_en_o = go_i
//   cntl_reg_enable_o = 0
//   data_io (out)     = we_i ? data_i : z
//   data_o            = we_i ? 0 : data_io
//
// Tests:
//   T1: Idle (go_i=0) - all enables low.
//   T2: Read cycle  (go_i=1, we_i=0) - output_enable_o=1, data_o from data_io.
//   T3: Write cycle (go_i=1, we_i=1) - write_en_o=1, data_io=data_i.
//   T4: Address pass-through.
//   T5: Clock pass-through.
//-----------------------------------------------------------------------------
module sram_memory_interface_tb;

    localparam integer AW = 26;
    localparam integer DW = 16;

    reg              clk_i   = 1'b0;
    reg  [AW-1:0]    addr_i  = {AW{1'b0}};
    reg              we_i    = 1'b0;
    reg  [DW-1:0]    data_i  = {DW{1'b0}};
    reg              go_i    = 1'b0;
    reg  [DW-1:0]    wait_i  = 1'b0;

    wire             clk_o;
    wire [AW-1:0]    addr_o;
    wire             addr_valid_o;
    wire             cntl_reg_enable_o;
    wire             chip_enable_o;
    wire             output_enable_o;
    wire             write_en_o;
    wire             lower_byte_en_o;
    wire             upper_byte_en_o;
    wire [DW-1:0]    data_io;
    wire [DW-1:0]    data_o;

    // SRAM model: pull-up resistor drives data_io when DUT tristates it
    reg  [DW-1:0]    sram_rdata = 16'hCAFE;
    assign data_io = (!we_i && go_i) ? sram_rdata : {DW{1'bz}};

    sram_memory_interface #(
        .ADDR_WIDTH(AW), .DATA_WIDTH(DW)
    ) u_dut (
        .clk_o            ( clk_o            ),
        .addr_o           ( addr_o           ),
        .addr_valid_o     ( addr_valid_o     ),
        .cntl_reg_enable_o( cntl_reg_enable_o),
        .chip_enable_o    ( chip_enable_o    ),
        .output_enable_o  ( output_enable_o  ),
        .write_en_o       ( write_en_o       ),
        .lower_byte_en_o  ( lower_byte_en_o  ),
        .upper_byte_en_o  ( upper_byte_en_o  ),
        .data_io          ( data_io          ),
        .wait_i           ( wait_i           ),
        .clk_i            ( clk_i            ),
        .addr_i           ( addr_i           ),
        .we_i             ( we_i             ),
        .data_i           ( data_i           ),
        .data_o           ( data_o           ),
        .go_i             ( go_i             )
    );

    integer pass_count = 0;
    integer fail_count = 0;

    initial forever #5 clk_i = ~clk_i;

    initial begin
        repeat(200) @(posedge clk_i);
        $display("[TIMEOUT] @%0t", $realtime);
        $finish;
    end

    task check_bit;
        input [63:0] tnum;
        input [63:0] label;
        input        got;
        input        exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] T%0d %0d: got=%0b exp=%0b", tnum, label, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] T%0d %0d: %0b", tnum, label, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_data;
        input [63:0] tnum;
        input [DW-1:0] got;
        input [DW-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] T%0d data: got=0x%04h exp=0x%04h", tnum, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] T%0d data: 0x%04h", tnum, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_addr;
        input [63:0] tnum;
        input [AW-1:0] got;
        input [AW-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] T%0d addr: got=0x%08h exp=0x%08h", tnum, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] T%0d addr: 0x%08h", tnum, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // DUT is combinational — check after setting inputs
    initial begin : STIMULUS
        // T1: Idle (go_i=0)
        $display("--- T1: Idle ---");
        go_i = 1'b0; we_i = 1'b0; addr_i = 0; data_i = 0;
        #1;  // small delay for combinational settling
        check_bit(1, 1, chip_enable_o,    1'b0);
        check_bit(1, 2, output_enable_o,  1'b0);
        check_bit(1, 3, write_en_o,       1'b0);
        check_bit(1, 4, addr_valid_o,     1'b0);
        check_bit(1, 5, cntl_reg_enable_o,1'b0);
        check_bit(1, 6, lower_byte_en_o,  1'b0);
        check_bit(1, 7, upper_byte_en_o,  1'b0);

        // T2: Read cycle (go_i=1, we_i=0)
        $display("--- T2: Read cycle ---");
        go_i = 1'b1; we_i = 1'b0; sram_rdata = 16'h1234;
        #1;
        check_bit(2, 1, chip_enable_o,   1'b1);
        check_bit(2, 2, output_enable_o, 1'b1);
        check_bit(2, 3, write_en_o,      1'b0);
        check_bit(2, 4, addr_valid_o,    1'b1);
        check_bit(2, 5, lower_byte_en_o, 1'b1);
        check_bit(2, 6, upper_byte_en_o, 1'b1);
        check_data(2, data_o, 16'h1234);

        // T3: Write cycle (go_i=1, we_i=1)
        $display("--- T3: Write cycle ---");
        go_i = 1'b1; we_i = 1'b1; data_i = 16'h5678;
        #1;
        check_bit(3, 1, chip_enable_o,   1'b1);
        check_bit(3, 2, output_enable_o, 1'b0);
        check_bit(3, 3, write_en_o,      1'b1);
        check_bit(3, 4, lower_byte_en_o, 1'b1);
        check_bit(3, 5, upper_byte_en_o, 1'b1);
        // data_io should be driven by DUT to data_i
        check_data(3, data_io, 16'h5678);

        // T4: Address pass-through
        $display("--- T4: Address pass-through ---");
        addr_i = 26'h1A2_B3C4;
        go_i = 1'b1;
        #1;
        check_addr(4, addr_o, 26'h1A2_B3C4);

        // T5: Clock pass-through (check clk_o toggles with clk_i)
        $display("--- T5: Clock pass-through ---");
        @(posedge clk_i); #1;
        check_bit(5, 1, clk_o, 1'b1);  // clk_i just went high, clk_o=clk_i
        @(negedge clk_i); #1;
        check_bit(5, 2, clk_o, 1'b0);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : sram_memory_interface_tb
`default_nettype wire
