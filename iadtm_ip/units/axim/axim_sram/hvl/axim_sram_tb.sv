`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// axim_sram_tb - directed self-checking TB for the registered axim_sram controller.
//
// DUT is a 2-state (IDLE/ACCESS) registered controller:
//   - go_i (1 cycle, from IDLE) latches addr_i/we_i/data_i and starts an access.
//   - While in ACCESS: chip_enable_o=1, addr_valid_o=1, output_enable_o=~we,
//     write_en_o=we, byte enables=1, data_io driven with the write data (if a write).
//   - wait_i held high extends the access by a cycle each time it is sampled high.
//   - done_o pulses the same cycle wait_i is sampled low (last ACCESS cycle); for a
//     read, data_o is valid that same cycle.
//   - rst_n_i (active-low, async) forces IDLE and clears all state.
//
// Tests:
//   T1: Reset - all enables low, done_o low.
//   T2: Read, no wait states.
//   T3: Write, no wait states.
//   T4: Read with inserted wait states.
//   T5: Write with inserted wait states.
//   T6: Back-to-back accesses (next go_i issued the cycle after done_o).
//   T7: go_i is ignored while busy (mid-access strobe must not disturb the access).
//   T8: Address/clock pass-through.
//-----------------------------------------------------------------------------
module axim_sram_tb;

    localparam integer AW = 26;
    localparam integer DW = 16;

    reg              clk_i   = 1'b0;
    reg              rst_n_i = 1'b0;
    reg  [AW-1:0]    addr_i  = {AW{1'b0}};
    reg              we_i    = 1'b0;
    reg  [DW-1:0]    data_i  = {DW{1'b0}};
    reg              go_i    = 1'b0;
    reg              wait_i  = 1'b0;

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
    wire             done_o;

    // SRAM model: drives data_io with sram_rdata whenever the DUT is reading
    // (CE+OE high, WE low); otherwise releases the bus for the DUT to drive/float.
    reg  [DW-1:0]    sram_rdata = 16'hCAFE;
    assign data_io = (chip_enable_o && output_enable_o && !write_en_o) ? sram_rdata : {DW{1'bz}};

    axim_sram #(
        .ADDR_WIDTH(AW), .DATA_WIDTH(DW)
    ) u_dut (
        .clk_o            ( clk_o            ),
        .rst_n_i          ( rst_n_i          ),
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
        .go_i             ( go_i             ),
        .done_o           ( done_o           )
    );

    integer pass_count = 0;
    integer fail_count = 0;

    initial forever #5 clk_i = ~clk_i;

    initial begin
        repeat(500) @(posedge clk_i);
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

    // Strobe go_i for exactly one clock, then wait n_wait_cycles with wait_i held
    // high before releasing it. done_o/data_o are captured in the same cycle wait_i
    // is sampled low (the final ACCESS cycle), via #1 settle *before* consuming the
    // edge that returns the FSM to IDLE, so the caller sees a stable post-access state.
    task automatic do_access(input logic a_we, input [AW-1:0] a_addr, input [DW-1:0] a_wdata,
                              input integer n_wait_cycles,
                              output logic o_done, output logic [DW-1:0] o_rdata);
        begin
            @(posedge clk_i);
            we_i <= a_we; addr_i <= a_addr; data_i <= a_wdata; go_i <= 1'b1;
            @(posedge clk_i);           // DUT samples go_i here: IDLE -> ACCESS
            go_i <= 1'b0;
            wait_i <= (n_wait_cycles > 0);
            repeat (n_wait_cycles) @(posedge clk_i);
            wait_i <= 1'b0;
            #1;                         // settle within the final ACCESS cycle
            o_done  = done_o;
            o_rdata = data_o;
            @(posedge clk_i);           // consume the transition edge back to IDLE
        end
    endtask

    logic           t_done;
    logic [DW-1:0]  t_rdata;

    initial begin : STIMULUS
        // T1: Reset
        $display("--- T1: Reset ---");
        rst_n_i = 1'b0; go_i = 1'b0; we_i = 1'b0; addr_i = 0; data_i = 0; wait_i = 1'b0;
        repeat (3) @(posedge clk_i);
        #1;
        check_bit(1, 1, chip_enable_o,    1'b0);
        check_bit(1, 2, output_enable_o,  1'b0);
        check_bit(1, 3, write_en_o,       1'b0);
        check_bit(1, 4, addr_valid_o,     1'b0);
        check_bit(1, 5, cntl_reg_enable_o,1'b0);
        check_bit(1, 6, lower_byte_en_o,  1'b0);
        check_bit(1, 7, upper_byte_en_o,  1'b0);
        check_bit(1, 8, done_o,           1'b0);
        rst_n_i = 1'b1;
        @(posedge clk_i);

        // T2: Read, no wait states
        $display("--- T2: Read, no wait ---");
        sram_rdata = 16'h1234;
        do_access(1'b0, 26'h00_0001, 16'h0000, 0, t_done, t_rdata);
        check_bit(2, 1, t_done, 1'b1);
        check_data(2, t_rdata, 16'h1234);
        #1;
        check_bit(2, 2, chip_enable_o, 1'b0);   // back to idle after the task's final edge

        // T3: Write, no wait states
        $display("--- T3: Write, no wait ---");
        do_access(1'b1, 26'h00_0002, 16'h5678, 0, t_done, t_rdata);
        check_bit(3, 1, t_done, 1'b1);

        // T4: Read with inserted wait states
        $display("--- T4: Read, 3 wait states ---");
        sram_rdata = 16'hBEEF;
        @(posedge clk_i);
        we_i <= 1'b0; addr_i <= 26'h00_0003; data_i <= 0; go_i <= 1'b1;
        @(posedge clk_i);              // DUT samples go_i: IDLE -> ACCESS
        go_i <= 1'b0; wait_i <= 1'b1;
        @(posedge clk_i); #1;
        // Mid-access, wait_i still high: controls stay asserted, done_o stays low.
        check_bit(4, 1, chip_enable_o,   1'b1);
        check_bit(4, 2, output_enable_o, 1'b1);
        check_bit(4, 3, done_o,          1'b0);
        @(posedge clk_i); @(posedge clk_i);
        wait_i <= 1'b0;
        #1;
        check_bit(4, 4, done_o, 1'b1);
        check_data(4, data_o, 16'hBEEF);
        @(posedge clk_i);              // consume the transition edge back to IDLE

        // T5: Write with inserted wait states
        $display("--- T5: Write, 2 wait states ---");
        do_access(1'b1, 26'h00_0004, 16'h9ABC, 2, t_done, t_rdata);
        check_bit(5, 1, t_done, 1'b1);

        // T6: Sequential accesses back to back
        $display("--- T6: Sequential accesses ---");
        do_access(1'b0, 26'h00_0005, 16'h0000, 0, t_done, t_rdata);
        check_bit(6, 1, t_done, 1'b1);
        do_access(1'b1, 26'h00_0006, 16'h1111, 0, t_done, t_rdata);
        check_bit(6, 2, t_done, 1'b1);

        // T7: go_i is ignored while busy
        $display("--- T7: go_i ignored mid-access ---");
        @(posedge clk_i);
        we_i <= 1'b0; addr_i <= 26'h00_0007; data_i <= 0; go_i <= 1'b1;
        @(posedge clk_i);              // DUT samples go_i: IDLE -> ACCESS
        go_i <= 1'b0; wait_i <= 1'b1;
        @(posedge clk_i);
        // Try to sneak in a second request with a different address while busy.
        go_i <= 1'b1; addr_i <= 26'h00_0099; we_i <= 1'b1;
        @(posedge clk_i); #1;
        check_addr(7, addr_o, 26'h00_0007);   // still the original request latched
        go_i <= 1'b0; wait_i <= 1'b0;
        #1;
        check_bit(7, 1, done_o, 1'b1);
        @(posedge clk_i);              // consume the transition edge back to IDLE

        // T8: Address/clock pass-through
        $display("--- T8: Address/clock pass-through ---");
        do_access(1'b0, 26'h1A2_B3C4, 16'h0000, 0, t_done, t_rdata);
        check_addr(8, addr_o, 26'h1A2_B3C4);
        @(posedge clk_i); #1;
        check_bit(8, 1, clk_o, 1'b1);
        @(negedge clk_i); #1;
        check_bit(8, 2, clk_o, 1'b0);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_sram_tb
`default_nettype wire
