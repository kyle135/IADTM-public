// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps

module apb_uart_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 1;

    localparam logic [A-1:0] ADDR_TXDATA = 'h00;
    localparam logic [A-1:0] ADDR_BAUD   = 'h04;
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;
    localparam logic [A-1:0] ADDR_STATUS = 'h0C;
    localparam logic [A-1:0] ADDR_RXDATA = 'h10;
    // The DUT's nominal clock: BAUD 100000 is 160 pclk per bit, a rate that
    // needs more than 16 bits of BAUD.
    localparam int           CLK_FREQ    = 16_000_000;

    logic pclk;
    logic presetn;

    logic [A-1:0]         paddr;
    logic [2:0]           pprot;
    logic [O-1:0]         pselx;
    logic                 penable;
    logic                 pwrite;
    logic [D-1:0]         pwdata;
    logic [(D/8)-1:0]     pstrb;
    logic                 pready;
    logic [D-1:0]         prdata;
    logic                 pslverr;

    logic txd;
    logic rxd;

    int pass_count = 0;
    int fail_count = 0;

    apb_uart #(
        .CLK_FREQ(CLK_FREQ),
        .D(D),
        .A(A),
        .O(O),
        .I(0)
    ) u_dut (
        .i_pclk    (pclk),
        .i_presetn (presetn),
        .i_paddr   (paddr),
        .i_pprot   (pprot),
        .i_pselx   (pselx),
        .i_penable (penable),
        .i_pwrite  (pwrite),
        .i_pwdata  (pwdata),
        .i_pstrb   (pstrb),
        .o_pready  (pready),
        .o_prdata  (prdata),
        .o_pslverr (pslverr),
        .o_txd     (txd),
        .i_rxd     (rxd)
    );

    initial pclk = 1'b0;
    always #5ns pclk = ~pclk;

    task automatic check_equal(input string lbl, input logic [31:0] exp, input logic [31:0] got);
        if (exp !== got) begin
            $display("[FAIL] %s expected=0x%08h got=0x%08h", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s value=0x%08h", lbl, got);
            pass_count++;
        end
    endtask

    task automatic check_bit(input string lbl, input logic exp, input logic got);
        if (exp !== got) begin
            $display("[FAIL] %s expected=%0b got=%0b", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s value=%0b", lbl, got);
            pass_count++;
        end
    endtask

    task automatic apb_idle;
        begin
            paddr   = '0;
            pprot   = '0;
            pselx   = '0;
            penable = 1'b0;
            pwrite  = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};
        end
    endtask

    task automatic apb_write(input logic [A-1:0] addr, input logic [D-1:0] data,
                             input logic [(D/8)-1:0] strb = {(D/8){1'b1}});
        begin
            @(negedge pclk);
            paddr   = addr;
            pselx   = 'b1;
            pwrite  = 1'b1;
            penable = 1'b0;
            pwdata  = data;
            pstrb   = strb;

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            @(negedge pclk);
            apb_idle();
        end
    endtask

    task automatic apb_read(input logic [A-1:0] addr, output logic [D-1:0] data);
        begin
            @(negedge pclk);
            paddr   = addr;
            pselx   = 'b1;
            pwrite  = 1'b0;
            penable = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            data = prdata;

            @(negedge pclk);
            apb_idle();
        end
    endtask

    // The receiver's bit period in pclk cycles: uart_timing_generator's average
    // rate is exact, so a bit is CLK_FREQ / baud clocks at 16x and 13x alike.
    function automatic int rx_bit_clocks(input int baud);
        rx_bit_clocks = (CLK_FREQ + baud / 2) / baud;
    endfunction

    // Bit-bang one frame onto rxd: start, nbits data LSB first, one stop bit.
    task automatic send_rx(input logic [7:0] data, input int nbits, input int bclks,
                           input logic stop_level);
        @(negedge pclk);
        rxd = 1'b0;
        repeat (bclks) @(negedge pclk);
        for (int b = 0; b < nbits; b++) begin
            rxd = data[b];
            repeat (bclks) @(negedge pclk);
        end
        rxd = stop_level;
        repeat (bclks) @(negedge pclk);
        rxd = 1'b1;
        repeat (2 * bclks) @(negedge pclk);
    endtask

    initial begin
        logic [31:0] rd;
        int wait_cycles;
        int bclks;

        $dumpfile("apb_uart.vcd");
        $dumpvars(0, apb_uart_tb);

        apb_idle();
        presetn = 1'b0;
        rxd     = 1'b1;

        repeat (4) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        check_bit("txd idle high", 1'b1, txd);

        apb_write(ADDR_BAUD, 32'd115200);                 // a 16-bit BAUD stored 49664
        apb_read(ADDR_BAUD, rd);
        check_equal("baud readback above 16 bits", 32'd115200, rd);
        apb_write(ADDR_BAUD, 32'hA5A5_2580, 4'b0011);     // PSTRB writes only its byte lanes
        apb_read(ADDR_BAUD, rd);
        check_equal("baud bytes 0-1 alone keep bytes 2-3", 32'h0001_2580, rd);
        apb_write(ADDR_BAUD, 32'hFFFF_FFFF, 4'b1000);
        apb_read(ADDR_BAUD, rd);
        check_equal("baud byte 3 alone", 32'hFF01_2580, rd);
        apb_write(ADDR_BAUD, 32'd115200);

        apb_write(ADDR_TXDATA, 32'h0000_00A5);
        apb_read(ADDR_TXDATA, rd);
        check_equal("txdata readback", 32'h0000_00A5, rd);

        apb_write(ADDR_CTRL, 32'h0000_010F); // start + ctrl fields
        apb_read(ADDR_CTRL, rd);
        check_equal("ctrl readback", 32'h0000_000F, rd);

        wait_cycles = 0;
        while ((txd !== 1'b0) && (wait_cycles < 2000)) begin
            @(posedge pclk);
            wait_cycles++;
        end
        check_bit("start bit observed", 1'b0, txd);

        apb_read(8'h7C, rd);
        check_bit("invalid read pslverr", 1'b1, pslverr);

        // ---- RX: the receiver follows BAUD and CTRL ---------------------------------
        // Each case below fails on a fixed 9600-baud 8N1 receiver.
        wait_cycles = 0;
        do begin                                          // let the TX frame above finish
            apb_read(ADDR_STATUS, rd);
            wait_cycles++;
        end while (!rd[3] && (wait_cycles < 5000));

        apb_write(ADDR_BAUD, 32'd100_000);                // 160 pclk per bit; a 16-bit BAUD stored 34464
        apb_write(ADDR_CTRL, 32'h0000_000C);              // 16x, 1 stop bit, 8 data bits
        repeat (100) @(posedge pclk);                     // generator switches to the new rate
        bclks = rx_bit_clocks(100_000);
        send_rx(8'hA7, 8, bclks, 1'b1);
        apb_read(ADDR_STATUS, rd);
        check_bit("rx 100000 baud: rx_valid set", 1'b1, rd[0]);
        apb_read(ADDR_RXDATA, rd);
        check_equal("rx 100000 baud: RXDATA", 32'h0000_00A7, rd);
        apb_read(ADDR_STATUS, rd);
        check_bit("rx: RXDATA read clears rx_valid", 1'b0, rd[0]);

        apb_write(ADDR_CTRL, 32'h0000_0008);              // 7 data bits
        send_rx(8'h55, 7, bclks, 1'b1);
        apb_read(ADDR_RXDATA, rd);
        check_equal("rx 7 data bits: RXDATA", 32'h0000_0055, rd);

        apb_write(ADDR_CTRL, 32'h0000_000D);              // 13x, 8 data bits
        repeat (100) @(posedge pclk);
        send_rx(8'h3C, 8, bclks, 1'b1);
        apb_read(ADDR_RXDATA, rd);
        check_equal("rx 13x oversampling: RXDATA", 32'h0000_003C, rd);

        apb_write(ADDR_CTRL, 32'h0000_000C);              // back to 16x
        repeat (100) @(posedge pclk);
        send_rx(8'hF0, 8, bclks, 1'b0);                   // low stop bit
        apb_read(ADDR_STATUS, rd);
        check_bit("rx framing error: frame dropped", 1'b0, rd[0]);

        send_rx(8'h11, 8, bclks, 1'b1);
        send_rx(8'h22, 8, bclks, 1'b1);                   // arrives before 0x11 is read
        apb_read(ADDR_STATUS, rd);
        check_bit("rx overrun set", 1'b1, rd[2]);
        apb_read(ADDR_RXDATA, rd);
        check_equal("rx overrun: RXDATA holds the newest byte", 32'h0000_0022, rd);
        apb_write(ADDR_CTRL, 32'h0000_020C);              // CTRL[9] clears the overrun
        apb_read(ADDR_STATUS, rd);
        check_bit("rx overrun cleared", 1'b0, rd[2]);

        // ---- TX: a data bit lasts CLK_FREQ / BAUD clocks at BAUD 100000 ------------
        // 0xA5 sends data bit 0 high and bit 1 low, so bit 0 is one high pulse. (The
        // start bit is not timed: it begins on the write, not on a tick.)
        apb_write(ADDR_TXDATA, 32'h0000_00A5);
        wait_cycles = 0;
        while ((txd !== 1'b0) && (wait_cycles < 2000)) begin   // start bit
            @(posedge pclk);
            wait_cycles++;
        end
        wait_cycles = 0;
        while ((txd !== 1'b1) && (wait_cycles < 2000)) begin   // data bit 0
            @(posedge pclk);
            wait_cycles++;
        end
        wait_cycles = 0;
        while ((txd !== 1'b0) && (wait_cycles < 2000)) begin   // data bit 1
            @(posedge pclk);
            wait_cycles++;
        end
        check_equal("tx 100000 baud: data bit length in pclk", 32'(bclks), 32'(wait_cycles));

        $display("[SUMMARY] apb_uart_tb: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count > 0)
            $finish(1);
        else
            $finish(0);
    end

endmodule : apb_uart_tb
