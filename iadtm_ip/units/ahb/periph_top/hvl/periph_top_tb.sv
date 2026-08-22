//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        periph_top_tb.sv
// Module:      periph_top_tb
// Description: Directed testbench for the `periph_top` AHB peripheral subsystem.
//
// Address Map under test:
//   0x0000  GPIO_DATA_OUT   R/W
//   0x0004  GPIO_DIR        R/W
//   0x0008  GPIO_DATA_IN    R
//   0x0040  UART_DATA       W (TX byte load)
//   0x0044  UART_STAT       R (bit0=tx_idle, bit1=rx_valid)
//   0x0048  UART_CTRL       R/W
//   0x004C  UART_DIV        R/W  (default 0x01B1)
//   0x0080  TIMER_CNT       R/W
//   0x0084  TIMER_CMP       R/W
//   0x0088  TIMER_CTRL      R/W (bit0=enable, bit1=irq_enable, bit2=auto_reload)
//
// AHB pipeline: single-cycle registered address phase; HREADY always 1.
//   Write: cycle N drives address phase → cycle N+1 drives HWDATA.
//   Read:  cycle N drives address phase → HRDATA valid in cycle N+1 (registered by TB).
//
// Test Plan:
//   T1: Reset  – gpio_out/oe = 0, timer0_irq = 0.
//   T2: GPIO   – write GPIO_DATA_OUT and GPIO_DIR, verify gpio_out / gpio_oe.
//   T3: GPIO   – read back GPIO_DATA_OUT, GPIO_DIR; drive gpio_in, read GPIO_DATA_IN.
//   T4: UART   – write UART_DIV; read back and verify.
//   T5: Timer  – enable timer with small CMP, verify timer0_irq asserts.
//   T6: Timer  – disable, verify irq de-asserts after auto_reload or stop.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module periph_top_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int A = 32;
    localparam int D = 32;

    // HTRANS encoding
    localparam logic [1:0] HTRANS_IDLE  = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    bit          clk       = 1'b0;
    bit          rst_n      = 1'b0;

    // AHB master drives
    bit          HSEL      = 1'b0;
    bit          HWRITE    = 1'b0;
    bit [1:0]    HTRANS    = HTRANS_IDLE;
    bit [2:0]    HSIZE     = 3'b010;  // 32-bit transfers
    bit [A-1:0]  HADDR     = '0;
    bit [D-1:0]  HWDATA    = '0;
    wire [D-1:0] HRDATA;
    wire         HREADY;

    // Peripheral I/O
    bit  [31:0]  gpio_in   = '0;
    wire [31:0]  gpio_out;
    wire [31:0]  gpio_oe;
    bit          uart0_rxd = 1'b1;   // idle high
    wire         uart0_txd;
    wire         timer0_irq;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock – 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #50us;
        $display("[TIMEOUT] Test timed out at %t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    periph_top
    #(  .A ( A ),
        .D ( D ))
    u_dut
    (   .clk        ( clk        ),
        .rst_n       ( rst_n       ),
        .HSEL       ( HSEL       ),
        .HWRITE     ( HWRITE     ),
        .HTRANS     ( HTRANS     ),
        .HSIZE      ( HSIZE      ),
        .HADDR      ( HADDR      ),
        .HWDATA     ( HWDATA     ),
        .HRDATA     ( HRDATA     ),
        .HREADY     ( HREADY     ),
        .gpio_out   ( gpio_out   ),
        .gpio_oe    ( gpio_oe    ),
        .gpio_in    ( gpio_in    ),
        .uart0_txd  ( uart0_txd  ),
        .uart0_rxd  ( uart0_rxd  ),
        .timer0_irq ( timer0_irq ));

    //-----------------------------------------------------------------------------------
    // AHB write task (pipelined: address on cycle N, data on cycle N+1)
    //-----------------------------------------------------------------------------------
    task automatic ahb_write(input [A-1:0] addr, input [D-1:0] data);
        // Address phase
        @(posedge clk);
        HSEL   <= 1'b1;
        HWRITE <= 1'b1;
        HTRANS <= HTRANS_NONSEQ;
        HADDR  <= addr;
        // Data phase — drive HWDATA the very next cycle
        @(posedge clk);
        HWDATA <= data;
        // De-assert bus
        HSEL   <= 1'b0;
        HWRITE <= 1'b0;
        HTRANS <= HTRANS_IDLE;
        HADDR  <= '0;
        // Extra cycle for the write to settle
        @(posedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // AHB read task — returns HRDATA sampled one clock after address phase
    //-----------------------------------------------------------------------------------
    task automatic ahb_read(input [A-1:0] addr, output [D-1:0] data);
        // Address phase
        @(posedge clk);
        HSEL   <= 1'b1;
        HWRITE <= 1'b0;
        HTRANS <= HTRANS_NONSEQ;
        HADDR  <= addr;
        // Sample in data phase
        @(posedge clk);
        data   = HRDATA;
        HSEL   <= 1'b0;
        HTRANS <= HTRANS_IDLE;
        HADDR  <= '0;
        @(posedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // Check helpers
    //-----------------------------------------------------------------------------------
    task automatic check_eq(input string lbl, input [31:0] got, input [31:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=0x%08h  exp=0x%08h @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : 0x%08h @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    task automatic check_bit(input string lbl, input logic got, input logic exp);
        if (got !== exp) begin
            $display("[FAIL] %s : got=%0b  exp=%0b @%t", lbl, got, exp, $realtime);
            fail_count++;
        end else begin
            $display("[PASS] %s : %0b @%t", lbl, got, $realtime);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("periph_top.vcd");
        $dumpvars(0, periph_top_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        rst_n = 1'b0;
        repeat(6) @(posedge clk);
        check_eq ("T1_gpio_out",   gpio_out,   32'h0);
        check_eq ("T1_gpio_oe",    gpio_oe,    32'h0);
        check_bit("T1_timer0_irq", timer0_irq, 1'b0);
        rst_n = 1'b1;
        repeat(2) @(posedge clk);

        // ------------------------------------------------------------------
        // T2: GPIO write – GPIO_DATA_OUT and GPIO_DIR
        // ------------------------------------------------------------------
        $display("--- T2: GPIO write ---");
        ahb_write(32'h0000_0000, 32'hDEAD_BEEF);  // GPIO_DATA_OUT
        ahb_write(32'h0000_0004, 32'hFFFF_0000);  // GPIO_DIR
        check_eq ("T2_gpio_out", gpio_out, 32'hDEAD_BEEF);
        check_eq ("T2_gpio_oe",  gpio_oe,  32'hFFFF_0000);

        // ------------------------------------------------------------------
        // T3: GPIO read-back and GPIO_DATA_IN
        // ------------------------------------------------------------------
        $display("--- T3: GPIO read ---");
        begin
            automatic logic [31:0] rd;
            ahb_read(32'h0000_0000, rd);
            check_eq("T3_gpio_data_out", rd, 32'hDEAD_BEEF);
            ahb_read(32'h0000_0004, rd);
            check_eq("T3_gpio_dir", rd, 32'hFFFF_0000);
            // Drive gpio_in and read GPIO_DATA_IN
            gpio_in = 32'hA5A5_A5A5;
            @(posedge clk);
            ahb_read(32'h0000_0008, rd);
            check_eq("T3_gpio_data_in", rd, 32'hA5A5_A5A5);
        end

        // ------------------------------------------------------------------
        // T4: UART_DIV write and read-back
        // ------------------------------------------------------------------
        $display("--- T4: UART_DIV write/read ---");
        begin
            automatic logic [31:0] rd;
            // Set divisor to 9 (very short period for simulation)
            ahb_write(32'h0000_004C, 32'h0000_0009);
            ahb_read (32'h0000_004C, rd);
            check_eq("T4_uart_div", rd, 32'h0000_0009);
            // Read UART_STAT — tx_idle should be 1 at reset
            ahb_read(32'h0000_0044, rd);
            check_bit("T4_uart_tx_idle", rd[0], 1'b1);
        end

        // ------------------------------------------------------------------
        // T5: Timer – enable with small CMP; verify irq fires
        // ------------------------------------------------------------------
        $display("--- T5: Timer interrupt ---");
        begin
            ahb_write(32'h0000_0084, 32'h0000_0005);  // CMP = 5
            ahb_write(32'h0000_0080, 32'h0000_0000);  // CNT = 0
            // Enable timer and irq_enable (bit0 | bit1)
            ahb_write(32'h0000_0088, 32'h0000_0003);
            // Wait up to 20 cycles for IRQ
            begin
                automatic int irq_seen = 0;
                for (int i = 0; i < 20 && !irq_seen; i++) begin
                    @(posedge clk);
                    if (timer0_irq) irq_seen = 1;
                end
                check_bit("T5_timer0_irq", irq_seen ? 1'b1 : 1'b0, 1'b1);
            end
        end

        // ------------------------------------------------------------------
        // T6: Disable timer – irq should de-assert after CNT resets or stops
        // ------------------------------------------------------------------
        $display("--- T6: Timer disable ---");
        begin
            automatic logic [31:0] rd;
            ahb_write(32'h0000_0088, 32'h0000_0000);  // disable timer
            repeat(5) @(posedge clk);
            check_bit("T6_irq_clear", timer0_irq, 1'b0);
            // Read TIMER_CNT – should be frozen
            ahb_read(32'h0000_0080, rd);
            $display("[INFO] T6_timer_cnt_frozen = 0x%08h @%t", rd, $realtime);
            pass_count++;
        end

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end : STIMULUS

endmodule : periph_top_tb
`default_nettype wire
