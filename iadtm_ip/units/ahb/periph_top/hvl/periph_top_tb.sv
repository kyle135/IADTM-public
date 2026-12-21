//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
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
//   0x008C  TIMER_STAT      R/W1C (bit0=match pending)
//
// AHB pipeline: registered address phase; reads insert one wait state.
//   Write: cycle N drives address phase -> cycle N+1 drives HWDATA -> commit at N+2.
//   Read:  cycle N drives address phase -> HREADY drops for one cycle while the
//          master holds the transfer -> HRDATA valid when HREADY returns high.
//   HTRANS[1] qualifies a transfer: NONSEQ/SEQ are accepted, IDLE/BUSY are not.
//
// Test Plan:
//   T1:  Reset  - gpio_out/oe = 0, timer0_irq = 0.
//   T2:  GPIO   - write GPIO_DATA_OUT and GPIO_DIR, verify gpio_out / gpio_oe.
//   T3:  GPIO   - read back GPIO_DATA_OUT, GPIO_DIR; drive gpio_in, read GPIO_DATA_IN.
//   T4:  UART   - write UART_DIV; read back and verify.
//   T5:  Timer  - enable timer with small CMP, verify timer0_irq asserts.
//   T6:  Timer  - disable, verify irq de-asserts and the count is frozen.
//   T7:  SEQ    - SEQ transfers are accepted like NONSEQ (write and read).
//   T8:  BUSY/IDLE/deselected writes - no register changes.
//   T9:  BUSY/IDLE/deselected reads  - HRDATA = 0, no wait state, and no read side
//        effect (an RX byte is not consumed until a real NONSEQ read).
//   T10: Reserved window (0x00C0..0xFFFF) - writes ignored, reads return 0.
//   T11: Block boundaries and unmapped words - no aliasing between GPIO / UART /
//        Timer / reserved, read-only GPIO_DATA_IN ignores writes.
//   T12: Window base - HADDR[31:16] is ignored (full 0x1000_xxxx addresses work).
//   T13: Read with the address dropped during its wait state.
//   T14: Timer  - a running timer's interrupt holds until TIMER_STAT is written with 1.
//   T15: Timer  - auto-reload raises one interrupt a period; a match in the clock of the
//        clear is kept; a stopped timer raises none.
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
    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_BUSY   = 2'b01;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [1:0] HTRANS_SEQ    = 2'b11;

    // Maximum HREADY wait cycles the read task will tolerate
    localparam int MAX_WAIT = 8;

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
    wire         uart0_irq;
    wire         timer0_irq;
    wire [5:0]   cpu_irq;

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
        .uart0_irq  ( uart0_irq  ),
        .timer0_irq ( timer0_irq ),
        .cpu_irq    ( cpu_irq    ));

    //-----------------------------------------------------------------------------------
    // AHB write task (pipelined: address on cycle N, data on cycle N+1).
    // Drives 1 ns after each clock edge so the DUT never races the stimulus.
    //   sel / htrans select the address-phase qualifiers under test.
    //-----------------------------------------------------------------------------------
    task automatic ahb_xfer_write(
        input [A-1:0] addr,
        input [D-1:0] data,
        input [1:0]   htrans,
        input         sel
    );
        // Address phase
        @(posedge clk); #1;
        HSEL   = sel;
        HWRITE = 1'b1;
        HTRANS = htrans;
        HADDR  = addr;
        // Data phase -- drive HWDATA, de-assert the bus
        @(posedge clk); #1;
        HWDATA = data;
        HSEL   = 1'b0;
        HWRITE = 1'b0;
        HTRANS = HTRANS_IDLE;
        HADDR  = '0;
        // Commit edge
        @(posedge clk); #1;
    endtask

    task automatic ahb_write(input [A-1:0] addr, input [D-1:0] data);
        ahb_xfer_write(addr, data, HTRANS_NONSEQ, 1'b1);
    endtask

    //-----------------------------------------------------------------------------------
    // AHB read task. The master holds the transfer until HREADY is high, then samples
    // HRDATA. waits returns the number of cycles HREADY was low (1 for a real read,
    // 0 when the DUT does not treat the cycle as a transfer).
    //-----------------------------------------------------------------------------------
    task automatic ahb_xfer_read(
        input  [A-1:0] addr,
        input  [1:0]   htrans,
        input          sel,
        output [D-1:0] data,
        output int     waits
    );
        // Address phase
        @(posedge clk); #1;
        HSEL   = sel;
        HWRITE = 1'b0;
        HTRANS = htrans;
        HADDR  = addr;
        // Hold through any wait states
        @(posedge clk); #1;
        waits = 0;
        while (!HREADY && waits < MAX_WAIT) begin
            @(posedge clk); #1;
            waits++;
        end
        data   = HRDATA;
        HSEL   = 1'b0;
        HTRANS = HTRANS_IDLE;
        HADDR  = '0;
        @(posedge clk); #1;
    endtask

    task automatic ahb_read(input [A-1:0] addr, output [D-1:0] data);
        int waits;
        ahb_xfer_read(addr, HTRANS_NONSEQ, 1'b1, data, waits);
    endtask

    //-----------------------------------------------------------------------------------
    // UART RX stimulus: one 8N1 frame at UART_DIV = 9 (10 clocks per bit), LSB first
    //-----------------------------------------------------------------------------------
    task automatic uart_send(input [7:0] b);
        uart0_rxd = 1'b0;                          // start
        repeat (10) @(posedge clk);
        #1;
        for (int i = 0; i < 8; i++) begin
            uart0_rxd = b[i];
            repeat (10) @(posedge clk);
            #1;
        end
        uart0_rxd = 1'b1;                          // stop
        repeat (10) @(posedge clk);
        #1;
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
    // Register snapshot: GPIO out/dir, UART ctrl/div, Timer cnt/cmp/ctrl/stat (read over AHB).
    // The timer must be disabled so TIMER_CNT is stable between snapshots.
    //-----------------------------------------------------------------------------------
    task automatic snapshot(output logic [255:0] s);
        logic [31:0] r0, r1, r2, r3, r4, r5, r6, r7;
        ahb_read(32'h0000_0000, r0);   // GPIO_DATA_OUT
        ahb_read(32'h0000_0004, r1);   // GPIO_DIR
        ahb_read(32'h0000_0048, r2);   // UART_CTRL
        ahb_read(32'h0000_004C, r3);   // UART_DIV
        ahb_read(32'h0000_0080, r4);   // TIMER_CNT
        ahb_read(32'h0000_0084, r5);   // TIMER_CMP
        ahb_read(32'h0000_0088, r6);   // TIMER_CTRL
        ahb_read(32'h0000_008C, r7);   // TIMER_STAT
        s = {r7, r6, r5, r4, r3, r2, r1, r0};
    endtask

    task automatic check_state(input string lbl, input logic [255:0] got, input logic [255:0] exp);
        if (got !== exp) begin
            $display("[FAIL] %s : register state changed", lbl);
            $display("       got=%064h", got);
            $display("       exp=%064h", exp);
            fail_count++;
        end else begin
            $display("[PASS] %s : register state unchanged", lbl);
            pass_count++;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Write every register once with a cycle that must NOT be accepted as a transfer
    // (BUSY / IDLE / HSEL low). Data is chosen so any accepted write is visible.
    //-----------------------------------------------------------------------------------
    task automatic write_all_regs_ignored(input [1:0] htrans, input sel);
        ahb_xfer_write(32'h0000_0000, 32'hFFFF_FFFF, htrans, sel);  // GPIO_DATA_OUT
        ahb_xfer_write(32'h0000_0004, 32'h0000_0000, htrans, sel);  // GPIO_DIR
        ahb_xfer_write(32'h0000_0048, 32'h0000_00FF, htrans, sel);  // UART_CTRL
        ahb_xfer_write(32'h0000_004C, 32'h0000_0001, htrans, sel);  // UART_DIV
        ahb_xfer_write(32'h0000_0080, 32'hFFFF_FFFF, htrans, sel);  // TIMER_CNT
        ahb_xfer_write(32'h0000_0084, 32'h1234_5678, htrans, sel);  // TIMER_CMP
        ahb_xfer_write(32'h0000_0088, 32'h0000_0007, htrans, sel);  // TIMER_CTRL (would enable)
        ahb_xfer_write(32'h0000_008C, 32'h0000_0001, htrans, sel);  // TIMER_STAT (would clear)
    endtask

    // Write then read an address that has no register behind it: read must return 0.
    task automatic unmapped_access(input string lbl, input [A-1:0] addr);
        logic [31:0] r;
        ahb_write(addr, 32'hFFFF_FFFF);
        ahb_read (addr, r);
        check_eq({lbl, $sformatf("_%08h_reads_zero", addr)}, r, 32'h0);
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        logic [ 31:0] rd;
        logic [ 31:0] rd2;
        logic [255:0] snap_a;
        int           irq_clocks, clears_on_match, clears_wrong;
        logic         on_match;
        time          last_rise;
        logic [255:0] snap_b;
        int           waits;
        int           irq_seen;

        $timeformat(-9, 3, " ns", 0);
        $dumpfile("periph_top.vcd");
        $dumpvars(0, periph_top_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        rst_n = 1'b0;
        repeat(6) @(posedge clk);
        #1;
        check_eq ("T1_gpio_out",   gpio_out,   32'h0);
        check_eq ("T1_gpio_oe",    gpio_oe,    32'h0);
        check_bit("T1_timer0_irq", timer0_irq, 1'b0);
        check_bit("T1_hready",     HREADY,     1'b1);
        rst_n = 1'b1;
        repeat(2) @(posedge clk);
        #1;

        // ------------------------------------------------------------------
        // T2: GPIO write - GPIO_DATA_OUT and GPIO_DIR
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
        ahb_xfer_read(32'h0000_0000, HTRANS_NONSEQ, 1'b1, rd, waits);
        check_eq("T3_gpio_data_out", rd, 32'hDEAD_BEEF);
        check_eq("T3_read_wait_state", waits, 32'd1);
        ahb_read(32'h0000_0004, rd);
        check_eq("T3_gpio_dir", rd, 32'hFFFF_0000);
        // Drive gpio_in and read GPIO_DATA_IN
        gpio_in = 32'hA5A5_A5A5;
        @(posedge clk); #1;
        ahb_read(32'h0000_0008, rd);
        check_eq("T3_gpio_data_in", rd, 32'hA5A5_A5A5);

        // ------------------------------------------------------------------
        // T4: UART_DIV write and read-back
        // ------------------------------------------------------------------
        $display("--- T4: UART_DIV write/read ---");
        // Set divisor to 9 (very short period for simulation)
        ahb_write(32'h0000_004C, 32'h0000_0009);
        ahb_read (32'h0000_004C, rd);
        check_eq("T4_uart_div", rd, 32'h0000_0009);
        // Read UART_STAT - tx_idle should be 1 at reset
        ahb_read(32'h0000_0044, rd);
        check_bit("T4_uart_tx_idle", rd[0], 1'b1);

        // ------------------------------------------------------------------
        // T5: Timer - enable with small CMP; verify irq fires
        // ------------------------------------------------------------------
        $display("--- T5: Timer interrupt ---");
        ahb_write(32'h0000_0084, 32'h0000_0005);  // CMP = 5
        ahb_write(32'h0000_0080, 32'h0000_0000);  // CNT = 0
        // Enable timer and irq_enable (bit0 | bit1)
        ahb_write(32'h0000_0088, 32'h0000_0003);
        // Wait up to 20 cycles for IRQ
        irq_seen = 0;
        for (int i = 0; i < 20 && !irq_seen; i++) begin
            @(posedge clk); #1;
            if (timer0_irq) irq_seen = 1;
        end
        check_bit("T5_timer0_irq", irq_seen ? 1'b1 : 1'b0, 1'b1);
        check_bit("T5_cpu_irq_hw0", cpu_irq[0], 1'b1);

        // ------------------------------------------------------------------
        // T6: Disable timer - irq de-asserts and the count is frozen
        // ------------------------------------------------------------------
        $display("--- T6: Timer disable ---");
        ahb_write(32'h0000_0088, 32'h0000_0000);  // disable timer
        repeat(5) @(posedge clk);
        #1;
        check_bit("T6_irq_clear", timer0_irq, 1'b0);
        ahb_read(32'h0000_0080, rd);
        repeat(5) @(posedge clk);
        #1;
        ahb_read(32'h0000_0080, rd2);
        check_eq("T6_timer_cnt_frozen", rd2, rd);

        // ------------------------------------------------------------------
        // T7: SEQ transfers are accepted like NONSEQ
        // ------------------------------------------------------------------
        $display("--- T7: SEQ transfers ---");
        ahb_xfer_write(32'h0000_0000, 32'h1357_9BDF, HTRANS_SEQ, 1'b1);
        check_eq("T7_seq_write", gpio_out, 32'h1357_9BDF);
        ahb_xfer_read(32'h0000_0000, HTRANS_SEQ, 1'b1, rd, waits);
        check_eq("T7_seq_read",      rd,    32'h1357_9BDF);
        check_eq("T7_seq_read_wait", waits, 32'd1);

        // ------------------------------------------------------------------
        // T8: BUSY / IDLE / deselected writes change nothing
        // ------------------------------------------------------------------
        $display("--- T8: BUSY/IDLE/deselected writes ---");
        snapshot(snap_a);
        write_all_regs_ignored(HTRANS_BUSY, 1'b1);
        check_eq("T8_busy_gpio_out", gpio_out, 32'h1357_9BDF);
        check_eq("T8_busy_gpio_oe",  gpio_oe,  32'hFFFF_0000);
        snapshot(snap_b);
        check_state("T8_busy_writes_ignored", snap_b, snap_a);
        write_all_regs_ignored(HTRANS_IDLE, 1'b1);
        snapshot(snap_b);
        check_state("T8_idle_writes_ignored", snap_b, snap_a);
        write_all_regs_ignored(HTRANS_NONSEQ, 1'b0);
        snapshot(snap_b);
        check_state("T8_deselected_writes_ignored", snap_b, snap_a);
        write_all_regs_ignored(HTRANS_BUSY, 1'b0);
        snapshot(snap_b);
        check_state("T8_busy_deselected_writes_ignored", snap_b, snap_a);
        // A real transfer right after the ignored ones is still accepted
        ahb_write(32'h0000_0000, 32'h2468_ACE0);
        check_eq("T8_nonseq_after_busy", gpio_out, 32'h2468_ACE0);

        // ------------------------------------------------------------------
        // T9: BUSY / IDLE / deselected reads: HRDATA = 0, no wait state, and no
        //     read side effect. Receiving a UART byte arms the side effect: a real
        //     UART_DATA read clears rx_valid, so a qualifying read would be visible.
        // ------------------------------------------------------------------
        $display("--- T9: BUSY/IDLE/deselected reads ---");
        ahb_write(32'h0000_004C, 32'h0000_0009);   // 10 clocks per bit
        uart_send(8'hA5);
        repeat (20) @(posedge clk);
        #1;
        ahb_read(32'h0000_0044, rd);               // UART_STAT
        check_eq("T9_rx_valid_set", rd, 32'h0000_0003);
        check_bit("T9_uart0_irq_off", uart0_irq, 1'b0);

        ahb_xfer_read(32'h0000_0040, HTRANS_BUSY, 1'b1, rd, waits);
        check_eq("T9_busy_uart_rdata", rd,    32'h0);
        check_eq("T9_busy_uart_wait",  waits, 32'd0);
        ahb_xfer_read(32'h0000_0040, HTRANS_IDLE, 1'b1, rd, waits);
        check_eq("T9_idle_uart_rdata", rd,    32'h0);
        check_eq("T9_idle_uart_wait",  waits, 32'd0);
        ahb_xfer_read(32'h0000_0040, HTRANS_NONSEQ, 1'b0, rd, waits);
        check_eq("T9_desel_uart_rdata", rd,    32'h0);
        check_eq("T9_desel_uart_wait",  waits, 32'd0);
        ahb_xfer_read(32'h0000_0000, HTRANS_BUSY, 1'b1, rd, waits);
        check_eq("T9_busy_gpio_rdata", rd,    32'h0);
        check_eq("T9_busy_gpio_wait",  waits, 32'd0);

        ahb_read(32'h0000_0044, rd);               // UART_STAT
        check_eq("T9_rx_valid_kept", rd, 32'h0000_0003);
        ahb_read(32'h0000_0040, rd);               // real read consumes the byte
        check_eq("T9_rx_data", rd, 32'h0000_00A5);
        ahb_read(32'h0000_0044, rd);
        check_eq("T9_rx_valid_cleared", rd, 32'h0000_0001);

        // ------------------------------------------------------------------
        // T10: Reserved window 0x00C0..0xFFFF: writes ignored, reads return 0
        // ------------------------------------------------------------------
        $display("--- T10: reserved window ---");
        snapshot(snap_a);
        unmapped_access("T10_rsvd", 32'h0000_00C0);   // first reserved word
        unmapped_access("T10_rsvd", 32'h0000_00C4);
        unmapped_access("T10_rsvd", 32'h0000_00FC);
        unmapped_access("T10_rsvd", 32'h0000_0100);
        unmapped_access("T10_rsvd", 32'h0000_1000);
        unmapped_access("T10_rsvd", 32'h0000_8000);
        unmapped_access("T10_rsvd", 32'h0000_FFFC);   // last word of the window
        snapshot(snap_b);
        check_state("T10_reserved_writes_ignored", snap_b, snap_a);
        check_eq("T10_gpio_out", gpio_out, 32'h2468_ACE0);
        check_eq("T10_gpio_oe",  gpio_oe,  32'hFFFF_0000);

        // ------------------------------------------------------------------
        // T11: Block boundaries and unmapped words inside the blocks
        // ------------------------------------------------------------------
        $display("--- T11: block boundaries ---");
        snapshot(snap_a);
        unmapped_access("T11_gpio",  32'h0000_000C);   // first unmapped GPIO word
        unmapped_access("T11_gpio",  32'h0000_003C);   // last word of GPIO block
        unmapped_access("T11_uart",  32'h0000_0050);   // first unmapped UART word
        unmapped_access("T11_uart",  32'h0000_007C);   // last word of UART block
        unmapped_access("T11_timer", 32'h0000_0090);   // first unmapped Timer word
        unmapped_access("T11_timer", 32'h0000_00BC);   // last word of Timer block
        snapshot(snap_b);
        check_state("T11_unmapped_words_ignored", snap_b, snap_a);
        // GPIO_DATA_IN is read-only
        ahb_write(32'h0000_0008, 32'hFFFF_FFFF);
        ahb_read (32'h0000_0008, rd);
        check_eq("T11_gpio_data_in_ro", rd, 32'hA5A5_A5A5);
        // First word of the next block is a different register from the last word
        ahb_read(32'h0000_003C, rd);                   // GPIO tail: unmapped
        check_eq("T11_gpio_tail", rd, 32'h0);
        ahb_read(32'h0000_0040, rd);                   // UART_DATA: last RX byte
        check_eq("T11_uart_head", rd, 32'h0000_00A5);
        ahb_write(32'h0000_0080, 32'h0000_0100);       // TIMER_CNT, first word of Timer
        ahb_read (32'h0000_0080, rd);
        check_eq("T11_timer_head", rd, 32'h0000_0100);
        ahb_read (32'h0000_004C, rd);
        check_eq("T11_uart_div_untouched", rd, 32'h0000_0009);

        // ------------------------------------------------------------------
        // T12: Window base - HADDR[31:16] is ignored (selection is HSEL)
        // ------------------------------------------------------------------
        $display("--- T12: window base address ---");
        ahb_write(32'h1000_0004, 32'h0F0F_0F0F);       // GPIO_DIR via the CPU address
        check_eq("T12_gpio_oe_base", gpio_oe, 32'h0F0F_0F0F);
        ahb_read (32'h1000_0004, rd);
        check_eq("T12_gpio_dir_rb", rd, 32'h0F0F_0F0F);
        snapshot(snap_a);
        unmapped_access("T12_rsvd", 32'h1000_00C0);    // reserved, at the window base
        snapshot(snap_b);
        check_state("T12_reserved_base_ignored", snap_b, snap_a);

        // ------------------------------------------------------------------
        // T13: The master drops the address after its phase, as ahb_arbiter does,
        //      instead of holding it through the wait state
        // ------------------------------------------------------------------
        $display("--- T13: read with the address dropped during the wait state ---");
        @(posedge clk); #1;
        HSEL = 1'b1; HWRITE = 1'b0; HTRANS = HTRANS_NONSEQ; HADDR = 32'h1000_0004;
        @(posedge clk); #1;
        HSEL = 1'b0; HTRANS = HTRANS_IDLE; HADDR = 32'h0;
        check_bit("T13_wait_state", HREADY, 1'b0);
        @(posedge clk); #1;
        check_bit("T13_ready", HREADY, 1'b1);
        check_eq("T13_read_data", HRDATA, 32'h0F0F_0F0F);
        @(posedge clk); #1;

        // ------------------------------------------------------------------
        // T14: A running timer passes its compare value and the interrupt holds
        // ------------------------------------------------------------------
        $display("--- T14: Timer interrupt holds until cleared ---");
        ahb_write(32'h0000_0088, 32'h0000_0000);
        ahb_write(32'h0000_008C, 32'h0000_0001);
        ahb_write(32'h0000_0080, 32'h0000_0000);
        ahb_write(32'h0000_0084, 32'h0000_000A);
        ahb_write(32'h0000_0088, 32'h0000_0003);   // enable, irq_enable
        irq_seen = 0;
        for (int i = 0; i < 40 && !irq_seen; i++) begin
            @(posedge clk); #1;
            if (timer0_irq) irq_seen = 1;
        end
        check_bit("T14_irq_seen", irq_seen ? 1'b1 : 1'b0, 1'b1);
        irq_clocks = 0;
        repeat (50) begin
            @(posedge clk); #1;
            if (timer0_irq && cpu_irq[0]) irq_clocks++;
        end
        check_eq("T14_irq_held_50_clocks", 32'(irq_clocks), 32'd50);
        ahb_read(32'h0000_008C, rd);
        check_eq("T14_stat_pending", rd, 32'h0000_0001);
        ahb_write(32'h0000_008C, 32'h0000_0000);   // writing 0 clears nothing
        repeat (2) @(posedge clk); #1;
        check_bit("T14_write_0_keeps_irq", timer0_irq, 1'b1);
        ahb_xfer_write(32'h0000_008C, 32'h0000_0001, HTRANS_BUSY, 1'b1);
        repeat (2) @(posedge clk); #1;
        check_bit("T14_busy_write_keeps_irq", timer0_irq, 1'b1);
        ahb_write(32'h0000_0088, 32'h0000_0001);   // irq_enable masks the line only
        repeat (2) @(posedge clk); #1;
        check_bit("T14_masked", timer0_irq, 1'b0);
        ahb_write(32'h0000_0088, 32'h0000_0003);
        repeat (2) @(posedge clk); #1;
        check_bit("T14_unmasked_still_pending", timer0_irq, 1'b1);
        ahb_write(32'h0000_008C, 32'h0000_0001);
        repeat (2) @(posedge clk); #1;
        check_bit("T14_cleared", timer0_irq, 1'b0);
        ahb_read(32'h0000_008C, rd);
        check_eq("T14_stat_clear", rd, 32'h0);
        irq_clocks = 0;
        repeat (50) begin
            @(posedge clk); #1;
            if (timer0_irq) irq_clocks++;
        end
        check_eq("T14_stays_clear", 32'(irq_clocks), 32'd0);

        // ------------------------------------------------------------------
        // T15: Auto-reload, a match in the clock of the clear, a stopped timer
        // ------------------------------------------------------------------
        $display("--- T15: Timer auto-reload ---");
        ahb_write(32'h0000_0088, 32'h0000_0000);
        ahb_write(32'h0000_0080, 32'h0000_0000);
        ahb_write(32'h0000_0084, 32'h0000_001F);   // a period of 32 clocks
        ahb_write(32'h0000_0088, 32'h0000_0007);
        last_rise = 0;
        for (int n = 0; n < 6; n++) begin
            for (int i = 0; i < 100 && !timer0_irq; i++) begin @(posedge clk); #1; end
            check_bit("T15_tick", timer0_irq, 1'b1);
            if (n > 0) check_eq("T15_period", 32'(($time - last_rise) / 10ns), 32'd32);
            last_rise = $time;
            ahb_write(32'h0000_008C, 32'h0000_0001);
            repeat (2) @(posedge clk); #1;
            check_bit("T15_tick_cleared", timer0_irq, 1'b0);
        end
        // Clear at each of 40 moments in turn, past a whole period. The count at the clear is
        // read from the design: at the compare value the interrupt must survive it.
        clears_on_match = 0; clears_wrong = 0;
        for (int d = 0; d < 40; d++) begin
            ahb_write(32'h0000_0088, 32'h0000_0000);
            ahb_write(32'h0000_008C, 32'h0000_0001);
            ahb_write(32'h0000_0080, 32'h0000_0000);
            ahb_write(32'h0000_0088, 32'h0000_0007);
            repeat (d) @(posedge clk);
            #1;
            HSEL = 1'b1; HWRITE = 1'b1; HTRANS = HTRANS_NONSEQ; HADDR = 32'h0000_008C;
            @(posedge clk); #1;
            HSEL = 1'b0; HWRITE = 1'b0; HTRANS = HTRANS_IDLE; HWDATA = 32'h1;
            on_match = (u_dut.timer_cnt_r == 32'h1F);
            @(posedge clk); #1;
            if (on_match) clears_on_match++;
            if (timer0_irq != on_match) clears_wrong++;
        end
        check_eq("T15_clears_on_a_match", 32'(clears_on_match), 32'd1);
        check_eq("T15_clears_wrong",      32'(clears_wrong),    32'd0);
        ahb_write(32'h0000_0088, 32'h0000_0002);   // stopped, with irq_enable
        ahb_write(32'h0000_008C, 32'h0000_0001);
        ahb_write(32'h0000_0080, 32'h0000_001F);   // equal to the compare value
        repeat (5) @(posedge clk); #1;
        check_bit("T15_stopped_no_irq", timer0_irq, 1'b0);
        ahb_write(32'h0000_0088, 32'h0000_0000);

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
