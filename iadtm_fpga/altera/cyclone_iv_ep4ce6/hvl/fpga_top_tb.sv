`timescale 1ns/1ps
`default_nettype none

module sdram_bfm (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire        i_cke,
    input  wire        i_cs_n,
    input  wire        i_ras_n,
    input  wire        i_cas_n,
    input  wire        i_we_n,
    input  wire        i_ldqm,
    input  wire        i_udqm,
    input  wire [1:0]  i_bs,
    input  wire [11:0] i_a,
    inout  wire [15:0] io_sd_dq
);

    logic [15:0] mem [int unsigned];
    logic [15:0] r_dq_out;
    logic        r_dq_oe;
    logic [1:0]  r_open_bank;
    logic [11:0] r_open_row;
    logic [21:0] r_read_addr;
    logic [1:0]  r_read_latency;
    logic        r_read_pending;

    assign io_sd_dq = r_dq_oe ? r_dq_out : 16'hzzzz;

    task automatic load_word(input [23:0] addr, input [15:0] data);
        begin
            mem[int'({addr[9:8], addr[21:10], addr[7:0]})] = data;
        end
    endtask

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_open_bank    <= 2'd0;
            r_open_row     <= 12'd0;
            r_read_addr    <= 22'd0;
            r_read_latency <= 2'd0;
            r_read_pending <= 1'b0;
        end else begin
            if (i_cke && !i_cs_n) begin
                unique case ({i_ras_n, i_cas_n, i_we_n})
                    3'b011: begin
                        r_open_bank <= i_bs;
                        r_open_row  <= i_a;
                    end

                    3'b101: begin
                        r_read_addr    <= {r_open_bank, r_open_row, i_a[7:0]};
                        // Hold read data one extra cycle so the controller samples it in READ_DATA.
                        r_read_latency <= 2'd3;
                        r_read_pending <= 1'b1;
                    end

                    3'b100: begin
                        logic [21:0] write_addr;
                        logic [15:0] write_word;

                        write_addr = {r_open_bank, r_open_row, i_a[7:0]};
                        write_word = mem.exists(int'(write_addr)) ? mem[int'(write_addr)] : 16'h0000;
                        if (!i_ldqm)
                            write_word[7:0] = io_sd_dq[7:0];
                        if (!i_udqm)
                            write_word[15:8] = io_sd_dq[15:8];
                        mem[int'(write_addr)] = write_word;
                    end

                    default: begin
                    end
                endcase
            end

            if (r_read_pending) begin
                if (r_read_latency == 2'd0)
                    r_read_pending <= 1'b0;
                else
                    r_read_latency <= r_read_latency - 2'd1;
            end
        end
    end

    always_comb begin
        if (r_read_pending && (r_read_latency <= 2'd2)) begin
            r_dq_oe  = 1'b1;
            r_dq_out = mem.exists(int'(r_read_addr)) ? mem[int'(r_read_addr)] : 16'h0000;
        end else begin
            r_dq_oe  = 1'b0;
            r_dq_out = 16'h0000;
        end
    end

endmodule : sdram_bfm

module top_tb;

    reg         clk;
    reg         rst_n;
    wire [3:0]  leds;
    reg  [3:0]  ckey;
    wire [3:0]  dig;
    wire [7:0]  seg;
    wire        beep;
    reg         ir;
    tri         i2c_scl;
    tri         i2c_sda;
    tri         scl;
    tri         sda;
    wire        uart_txd;
    reg         uart_rxd;
    reg         ps_clock;
    reg         ps_data;
    wire        vga_hsync;
    wire        vga_vsync;
    wire        vga_r;
    wire        vga_g;
    wire        vga_b;
    wire        lcd_rw;
    wire        lcd_rs;
    wire        lcd_en;
    wire [7:0]  lcd_d;
    wire        sd_clk;
    wire        sd_cke;
    wire        sd_cs_n;
    wire        sd_ras_n;
    wire        sd_cas_n;
    wire        sd_we_n;
    wire        sd_ldqm;
    wire        sd_udqm;
    wire [1:0]  sd_bs;
    wire [11:0] sd_a;
    tri  [15:0] sd_dq;

    sdram_bfm u_sdram_bfm (
        .i_clk   ( sd_clk   ),
        .i_rstn  ( rst_n    ),
        .i_cke   ( sd_cke   ),
        .i_cs_n  ( sd_cs_n  ),
        .i_ras_n ( sd_ras_n ),
        .i_cas_n ( sd_cas_n ),
        .i_we_n  ( sd_we_n  ),
        .i_ldqm  ( sd_ldqm  ),
        .i_udqm  ( sd_udqm  ),
        .i_bs    ( sd_bs    ),
        .i_a     ( sd_a     ),
        .io_sd_dq ( sd_dq   )
    );

    fpga_top dut (
        .clk       ( clk       ),
        .rst_n     ( rst_n     ),
        .leds      ( leds      ),
        .ckey      ( ckey      ),
        .dig       ( dig       ),
        .seg       ( seg       ),
        .beep      ( beep      ),
        .ir        ( ir        ),
        .i2c_scl   ( i2c_scl   ),
        .i2c_sda   ( i2c_sda   ),
        .scl       ( scl       ),
        .sda       ( sda       ),
        .uart_txd  ( uart_txd  ),
        .uart_rxd  ( uart_rxd  ),
        .ps_clock  ( ps_clock  ),
        .ps_data   ( ps_data   ),
        .vga_hsync ( vga_hsync ),
        .vga_vsync ( vga_vsync ),
        .vga_r     ( vga_r     ),
        .vga_g     ( vga_g     ),
        .vga_b     ( vga_b     ),
        .lcd_rw    ( lcd_rw    ),
        .lcd_rs    ( lcd_rs    ),
        .lcd_en    ( lcd_en    ),
        .lcd_d     ( lcd_d     ),
        .sd_clk    ( sd_clk    ),
        .sd_cke    ( sd_cke    ),
        .sd_cs_n   ( sd_cs_n   ),
        .sd_ras_n  ( sd_ras_n  ),
        .sd_cas_n  ( sd_cas_n  ),
        .sd_we_n   ( sd_we_n   ),
        .sd_ldqm   ( sd_ldqm   ),
        .sd_udqm   ( sd_udqm   ),
        .sd_bs     ( sd_bs     ),
        .sd_a      ( sd_a      ),
        .sd_dq     ( sd_dq     )
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    logic seen_vec_fffc;
    logic seen_vec_fffd;
    logic seen_apb_write_1080;
    logic seen_apb_write_1081;
    logic seen_led_fetch_low;
    logic seen_led_periph_low;
    logic seen_ps2_irq;
    logic seen_ps2_rx_valid;
    logic seen_uart_rx_valid;

    task automatic ps2_send_bit(input logic b);
        begin
            ps_data = b;
            #60ns;
            ps_clock = 1'b0;
            #60ns;
            ps_clock = 1'b1;
            #60ns;
        end
    endtask

    task automatic ps2_send_byte(
        input logic [7:0] data,
        input logic       force_bad_parity = 1'b0,
        input logic       force_bad_stop = 1'b0
    );
        logic parity;
        int bit_idx;
        begin
            parity = ~(^data);
            if (force_bad_parity)
                parity = ~parity;

            ps2_send_bit(1'b0);

            for (bit_idx = 0; bit_idx < 8; bit_idx++)
                ps2_send_bit(data[bit_idx]);

            ps2_send_bit(parity);
            ps2_send_bit(force_bad_stop ? 1'b0 : 1'b1);

            ps_clock = 1'b1;
            ps_data  = 1'b1;
            #100ns;
        end
    endtask

    task automatic uart_send_byte(input logic [7:0] data);
        localparam int UART_BIT_TIME_NS = 104_167;
        int bit_idx;
        begin
            uart_rxd = 1'b1;
            #(UART_BIT_TIME_NS);
            uart_rxd = 1'b0;
            #(UART_BIT_TIME_NS);

            for (bit_idx = 0; bit_idx < 8; bit_idx++) begin
                uart_rxd = data[bit_idx];
                #(UART_BIT_TIME_NS);
            end

            uart_rxd = 1'b1;
            #(UART_BIT_TIME_NS);
        end
    endtask

    task automatic uart_wait_for_data(
        input logic [7:0] expected,
        input int         timeout_cycles = 8000
    );
        int c;
        begin
            for (c = 0; c < timeout_cycles; c = c + 1) begin
                @(posedge dut.w_cpu_clk);
                if (dut.u_apb_peripherals.u_apb_uart.r_rx_valid)
                    break;
            end

            if (!dut.u_apb_peripherals.u_apb_uart.r_rx_valid)
                $fatal(1, "UART traffic timeout: expected 0x%02h", expected);

            if (dut.u_apb_peripherals.u_apb_uart.r_rx_data !== expected)
                $fatal(1, "UART traffic mismatch: expected 0x%02h got 0x%02h",
                       expected, dut.u_apb_peripherals.u_apb_uart.r_rx_data);

            // Emulate software consuming RXDATA so the next frame is not counted as overrun-only behavior.
            force dut.u_apb_peripherals.u_apb_uart.r_rx_valid = 1'b0;
            @(posedge dut.w_cpu_clk);
            release dut.u_apb_peripherals.u_apb_uart.r_rx_valid;
        end
    endtask

    always_ff @(posedge dut.w_cpu_clk or negedge rst_n) begin : SMOKE_MONITOR
        if (!rst_n) begin
            seen_vec_fffc  <= 1'b0;
            seen_vec_fffd  <= 1'b0;
            seen_apb_write_1080 <= 1'b0;
            seen_apb_write_1081 <= 1'b0;
            seen_led_fetch_low <= 1'b0;
            seen_led_periph_low <= 1'b0;
            seen_ps2_irq <= 1'b0;
            seen_ps2_rx_valid <= 1'b0;
            seen_uart_rx_valid <= 1'b0;
        end
        else begin
            if (dut.w_cpu_6502_rd_wr_n && (dut.w_cpu_6502_adr == 16'hFFFC))
                seen_vec_fffc <= 1'b1;

            if (dut.w_cpu_6502_rd_wr_n && (dut.w_cpu_6502_adr == 16'hFFFD))
                seen_vec_fffd <= 1'b1;

            if (!dut.w_cpu_6502_rd_wr_n && dut.w_periph_hsel
             && (dut.w_cpu_6502_adr == 16'h1080)
             && (dut.w_cpu_d_HADDR == 32'h1000_0080))
                seen_apb_write_1080 <= 1'b1;

                if (!dut.w_cpu_6502_rd_wr_n && dut.w_periph_hsel
             && (dut.w_cpu_6502_adr == 16'h1081)
             && (dut.w_cpu_d_HADDR == 32'h1000_0081))
                seen_apb_write_1081 <= 1'b1;

            if (!leds[1])
                seen_led_fetch_low <= 1'b1;

            if (!leds[3])
                seen_led_periph_low <= 1'b1;

            if (dut.w_periph_irq[0])
                seen_ps2_irq <= 1'b1;

            if (dut.u_apb_peripherals.u_apb_ps2.r_rx_valid)
                seen_ps2_rx_valid <= 1'b1;

            if (dut.u_apb_peripherals.u_apb_uart.r_rx_valid)
                seen_uart_rx_valid <= 1'b1;
        end
    end : SMOKE_MONITOR

    initial begin
        ckey     = 4'hF;
        ir       = 1'b1;
        uart_rxd = 1'b1;
        ps_clock = 1'b1;
        ps_data  = 1'b1;

        rst_n = 1'b0;
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        repeat (16) @(posedge dut.w_cpu_clk);

        begin : WAIT_SMOKE
            integer k;
            bit done;
            done = 1'b0;
            for (k = 0; k < 10000; k = k + 1) begin
                @(posedge dut.w_cpu_clk);
                if (seen_vec_fffc && seen_vec_fffd && seen_apb_write_1080 && seen_apb_write_1081
                 && seen_led_fetch_low && seen_led_periph_low) begin
                    $display("PASS: CPU I/O smoke complete (fetch, APB writes, LED activity)");
                    $display("INFO: seen FFFC=%0b FFFD=%0b APB1080=%0b APB1081=%0b LED_FETCH=%0b LED_PERIPH=%0b",
                             seen_vec_fffc, seen_vec_fffd, seen_apb_write_1080, seen_apb_write_1081,
                             seen_led_fetch_low, seen_led_periph_low);
                    done = 1'b1;
                    break;
                end
            end

            if (!done) begin
                $fatal(1,
                       "CPU smoke timed out: FFFC=%0b FFFD=%0b APB1080=%0b APB1081=%0b LED_FETCH=%0b LED_PERIPH=%0b",
                       seen_vec_fffc, seen_vec_fffd, seen_apb_write_1080, seen_apb_write_1081,
                       seen_led_fetch_low, seen_led_periph_low);
            end

            force dut.u_apb_peripherals.u_apb_ps2.r_irq_enable = 1'b1;

            uart_send_byte(8'hA5);
            repeat (5000) @(posedge dut.w_cpu_clk);

            if (!dut.u_apb_peripherals.u_apb_uart.r_rx_valid)
                $fatal(1, "UART smoke timed out: rx_valid never asserted");

            if (dut.u_apb_peripherals.u_apb_uart.r_rx_data !== 8'hA5)
                $fatal(1, "UART smoke mismatch: expected 0xA5 got 0x%02h", dut.u_apb_peripherals.u_apb_uart.r_rx_data);

            seen_uart_rx_valid = 1'b1;
            $display("PASS: UART smoke complete (rx_valid, data)");
            $display("INFO: seen UART_RX_VALID=%0b RX_DATA=0x%02h",
                     seen_uart_rx_valid, dut.u_apb_peripherals.u_apb_uart.r_rx_data);

            begin : UART_ARTIFICIAL_TRAFFIC
                int idx;
                logic [7:0] uart_payload [0:7];

                uart_payload[0] = 8'h55;
                uart_payload[1] = 8'hAA;
                uart_payload[2] = 8'h00;
                uart_payload[3] = 8'hFF;
                uart_payload[4] = 8'h1C;
                uart_payload[5] = 8'hE0;
                uart_payload[6] = 8'hF0;
                uart_payload[7] = 8'h7F;

                for (idx = 0; idx < 8; idx = idx + 1) begin
                    uart_send_byte(uart_payload[idx]);
                    uart_wait_for_data(uart_payload[idx]);
                    repeat ($urandom_range(50, 300)) @(posedge dut.w_cpu_clk);
                end

                $display("PASS: UART artificial traffic burst complete (8 frames)");
            end

            ps2_send_byte(8'h5A, 1'b0, 1'b0);
            repeat (200) @(posedge dut.w_cpu_clk);

            if (!dut.u_apb_peripherals.u_apb_ps2.r_rx_valid)
                $fatal(1, "PS/2 smoke timed out: rx_valid never asserted");

            if (dut.u_apb_peripherals.u_apb_ps2.r_rx_data !== 8'h5A)
                $fatal(1, "PS/2 smoke mismatch: expected 0x5A got 0x%02h", dut.u_apb_peripherals.u_apb_ps2.r_rx_data);

            if (!dut.w_periph_irq[0])
                $fatal(1, "PS/2 smoke mismatch: IRQ did not assert");

            $display("PASS: PS/2 smoke complete (rx_valid, data, irq)");
            $display("INFO: seen PS2_IRQ=%0b PS2_RX_VALID=%0b RX_DATA=0x%02h",
                     seen_ps2_irq, seen_ps2_rx_valid, dut.u_apb_peripherals.u_apb_ps2.r_rx_data);

            begin : PS2_ARTIFICIAL_TRAFFIC
                // Typical keyboard make/break-like stream plus error injections.
                // This controller keeps one latched byte and flags overflow on additional
                // valid frames until software pops DATA, so we check overflow semantics.
                force dut.u_apb_peripherals.u_apb_ps2.r_rx_valid = 1'b0;
                force dut.u_apb_peripherals.u_apb_ps2.r_irq_pending = 1'b0;
                force dut.u_apb_peripherals.u_apb_ps2.r_rx_overflow = 1'b0;
                force dut.u_apb_peripherals.u_apb_ps2.r_rx_parity_error = 1'b0;
                force dut.u_apb_peripherals.u_apb_ps2.r_rx_framing_error = 1'b0;
                @(posedge dut.w_cpu_clk);
                release dut.u_apb_peripherals.u_apb_ps2.r_rx_valid;
                release dut.u_apb_peripherals.u_apb_ps2.r_irq_pending;
                release dut.u_apb_peripherals.u_apb_ps2.r_rx_overflow;
                release dut.u_apb_peripherals.u_apb_ps2.r_rx_parity_error;
                release dut.u_apb_peripherals.u_apb_ps2.r_rx_framing_error;

                ps2_send_byte(8'h1C, 1'b0, 1'b0);
                repeat (200) @(posedge dut.w_cpu_clk);
                if (dut.u_apb_peripherals.u_apb_ps2.r_rx_data !== 8'h1C)
                    $fatal(1, "PS/2 stream mismatch at make code: got 0x%02h",
                           dut.u_apb_peripherals.u_apb_ps2.r_rx_data);

                ps2_send_byte(8'hF0, 1'b0, 1'b0);
                repeat (200) @(posedge dut.w_cpu_clk);
                if (!dut.u_apb_peripherals.u_apb_ps2.r_rx_overflow)
                    $fatal(1, "PS/2 stream mismatch: overflow not set after second frame");

                ps2_send_byte(8'h1C, 1'b0, 1'b0);
                repeat (200) @(posedge dut.w_cpu_clk);
                if (!dut.u_apb_peripherals.u_apb_ps2.r_rx_overflow)
                    $fatal(1, "PS/2 stream mismatch: overflow unexpectedly cleared");

                if (dut.u_apb_peripherals.u_apb_ps2.r_rx_data !== 8'h1C)
                    $fatal(1, "PS/2 stream mismatch: first latched byte changed to 0x%02h",
                           dut.u_apb_peripherals.u_apb_ps2.r_rx_data);

                // Bad parity should raise parity error.
                ps2_send_byte(8'h33, 1'b1, 1'b0);
                repeat (200) @(posedge dut.w_cpu_clk);
                if (!dut.u_apb_peripherals.u_apb_ps2.r_rx_parity_error)
                    $fatal(1, "PS/2 error traffic mismatch: parity error not set");

                // Bad stop should raise framing error.
                ps2_send_byte(8'h77, 1'b0, 1'b1);
                repeat (200) @(posedge dut.w_cpu_clk);
                if (!dut.u_apb_peripherals.u_apb_ps2.r_rx_framing_error)
                    $fatal(1, "PS/2 error traffic mismatch: framing error not set");

                $display("PASS: PS/2 artificial traffic complete (stream + error injection)");
            end

            #100;
            $finish;
        end
    end

    endmodule : top_tb
    `default_nettype wire
