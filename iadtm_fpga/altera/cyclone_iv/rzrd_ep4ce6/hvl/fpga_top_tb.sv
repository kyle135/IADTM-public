// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module sdram_bfm (
    input  wire        i_clk,
    input  wire        i_rst_n,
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

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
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

    string vcd_path;
    int    vcd_depth;
    bit    vcd_enable;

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
        .i_rst_n  ( rst_n    ),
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

    // Boot ROM ($C000-$FFFF) is block RAM, loaded by u_boot_rom via $readmemh.
    // Path is relative to the sim cwd (board dir); the RTL default "../sw/..."
    // is relative to syn/ for the Quartus flow.
    fpga_top #(
        .ROM_INIT_FILE ( "sw/ehbasic/ehbasic_rom.hex" )
    ) dut (
        .i_clk      ( clk       ),
        .i_rst_n     ( rst_n     ),
        .o_leds     ( leds      ),
        .i_ckey     ( ckey      ),
        .o_dig      ( dig       ),
        .o_seg      ( seg       ),
        .o_beep     ( beep      ),
        .i_ir       ( ir        ),
        .t_i2c_scl  ( i2c_scl   ),
        .t_i2c_sda  ( i2c_sda   ),
        .t_scl      ( scl       ),
        .t_sda      ( sda       ),
        .o_uart_txd ( uart_txd  ),
        .i_uart_rxd ( uart_rxd  ),
        .i_ps_clock ( ps_clock  ),
        .i_ps_data  ( ps_data   ),
        .o_vga_hsync( vga_hsync ),
        .o_vga_vsync( vga_vsync ),
        .o_vga_r    ( vga_r     ),
        .o_vga_g    ( vga_g     ),
        .o_vga_b    ( vga_b     ),
        .o_lcd_rw   ( lcd_rw    ),
        .o_lcd_rs   ( lcd_rs    ),
        .o_lcd_en   ( lcd_en    ),
        .o_lcd_d    ( lcd_d     ),
        .o_sd_clk   ( sd_clk    ),
        .o_sd_cke   ( sd_cke    ),
        .o_sd_cs_n  ( sd_cs_n   ),
        .o_sd_ras_n ( sd_ras_n  ),
        .o_sd_cas_n ( sd_cas_n  ),
        .o_sd_we_n  ( sd_we_n   ),
        .o_sd_ldqm  ( sd_ldqm   ),
        .o_sd_udqm  ( sd_udqm   ),
        .o_sd_bs    ( sd_bs     ),
        .o_sd_a     ( sd_a      ),
        .t_sd_dq    ( sd_dq     )
    );

    initial begin : VCD_SETUP
        vcd_enable = $test$plusargs("vcd");
        if ($value$plusargs("vcdfile=%s", vcd_path))
            vcd_enable = 1'b1;

        if (vcd_enable) begin
            if (vcd_path == "")
                vcd_path = "top_tb.vcd";
            if (!$value$plusargs("vcddepth=%d", vcd_depth))
                vcd_depth = 0;
            $display("INFO: VCD enabled file=%0s depth=%0d", vcd_path, vcd_depth);
            $dumpfile(vcd_path);
            $dumpvars(vcd_depth, top_tb);
        end
    end

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    // No SDRAM preload: in this design the SDRAM backs only the flat user-RAM
    // window $0300-$BFFF, which starts empty (the BFM returns 0 for unwritten
    // words) and is initialised by EhBASIC's cold-start RAM test. The boot ROM
    // ($C000-$FFFF) lives in block RAM and is loaded by u_boot_rom (see the
    // ROM_INIT_FILE override on the dut instance above). The #1 delay guarantees
    // the reset sequencer's @(posedge ehbasic_preload_done) is already waiting.
    logic ehbasic_preload_done;
    initial ehbasic_preload_done = 1'b0;
    initial begin : SDRAM_RAM_INIT
        #1;
        $display("INFO: SDRAM RAM window $0300-$BFFF starts empty; boot ROM in block RAM");
        ehbasic_preload_done = 1'b1;
    end

    logic seen_vec_fffc;
    logic seen_vec_fffd;
    logic seen_apb_write_1080;
    logic seen_apb_write_1048;
    logic seen_led_fetch_low;
    logic seen_led_periph_low;
    logic seen_ps2_irq;
    logic seen_ps2_rx_valid;
    logic seen_uart_rx_valid;
    logic seen_cpu_ps2_uart_echo_5a;
    logic seen_cpu_ps2_data_read;
    logic seen_memory_size_prompt;
    logic [8*11-1:0] uart_tx_tail;      // last 11 bytes received from the uart_txd pin
    int unsigned uart_wire_count;       // bytes received from the uart_txd pin
    int unsigned cpu_uart_tx_write_count;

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
            seen_apb_write_1048 <= 1'b0;
            seen_led_fetch_low <= 1'b0;
            seen_led_periph_low <= 1'b0;
            seen_ps2_irq <= 1'b0;
            seen_ps2_rx_valid <= 1'b0;
            seen_uart_rx_valid <= 1'b0;
            seen_cpu_ps2_uart_echo_5a <= 1'b0;
            seen_cpu_ps2_data_read <= 1'b0;
            seen_memory_size_prompt <= 1'b0;
            cpu_uart_tx_write_count <= 0;
        end
        else begin
            if (dut.w_cpu_rd_wr_n && (dut.w_cpu_adr == 16'hFFFC))
                seen_vec_fffc <= 1'b1;

            if (dut.w_cpu_rd_wr_n && (dut.w_cpu_adr == 16'hFFFD))
                seen_vec_fffd <= 1'b1;

                if (!dut.w_cpu_rd_wr_n && dut.w_periph_sel
                 && (dut.w_cpu_adr == 16'h1080))
                seen_apb_write_1080 <= 1'b1;

                // A peripheral access stalls the CPU until its APB transfer finishes
                // (BUG-016), so count a write once, in the cycle that completes it.
                if (!dut.w_cpu_rd_wr_n && dut.w_periph_sel && dut.w_cpu_ready
                 && (dut.w_cpu_adr == 16'h1080)) begin
                     cpu_uart_tx_write_count <= cpu_uart_tx_write_count + 1;
                end

                // EhBASIC cold start (LAB_COLD) opens with this prompt; the
                // monitor sign-on never contains it.
                if (uart_tx_tail == "Memory size")
                     seen_memory_size_prompt <= 1'b1;

                if (!dut.w_cpu_rd_wr_n && dut.w_periph_sel
                 && (dut.w_cpu_adr == 16'h1080)
                 && (dut.w_cpu_dat_o == 8'h5A))
                     seen_cpu_ps2_uart_echo_5a <= 1'b1;

                if (dut.w_cpu_rd_wr_n && dut.w_periph_sel
                 && (dut.w_cpu_adr == 16'h1040))
                     seen_cpu_ps2_data_read <= 1'b1;

                if (!dut.w_cpu_rd_wr_n && dut.w_periph_sel
                 && (dut.w_cpu_adr == 16'h1048)
                 && dut.w_cpu_dat_o[0])
                seen_apb_write_1048 <= 1'b1;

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

    // Receive the console text from the pin (9600 8N1), as a terminal would. The CPU's
    // writes are not enough: the UART drops one made while it is still sending (BUG-016).
    initial begin : UART_WIRE_MONITOR
        localparam int UART_BIT_TIME_NS = 104_167;
        logic [7:0] b;
        uart_tx_tail    = '0;
        uart_wire_count = 0;
        @(posedge rst_n);
        forever begin
            @(negedge uart_txd);
            #(UART_BIT_TIME_NS / 2);
            if (!uart_txd) begin
                for (int i = 0; i < 8; i++) begin
                    #(UART_BIT_TIME_NS);
                    b[i] = uart_txd;
                end
                #(UART_BIT_TIME_NS);
                if (!uart_txd) $fatal(1, "UART TX: no stop bit after 0x%02h", b);
                uart_tx_tail    = {uart_tx_tail[8*10-1:0], b};
                uart_wire_count = uart_wire_count + 1;
                if (b >= 8'h20 && b < 8'h7F) $write("%c", b);
                else if (b == 8'h0A)         $write("\n");
            end
        end
    end : UART_WIRE_MONITOR

    initial begin
        ckey     = 4'hF;
        ir       = 1'b1;
        uart_rxd = 1'b1;
        ps_clock = 1'b1;
        ps_data  = 1'b1;

        rst_n = 1'b0;
        // Hold reset until SDRAM is preloaded
        @(posedge ehbasic_preload_done);
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        repeat (16) @(posedge dut.w_cpu_clk);

        begin : WAIT_SMOKE
            integer k;
            bit done;
            done = 1'b0;
            // EhBASIC monitor copies ~28 words from SDRAM before first UART write.
            // Each SDRAM word takes ~10 CPU clocks; budget 500k cycles.
            for (k = 0; k < 500000; k = k + 1) begin
                @(posedge dut.w_cpu_clk);
                if (seen_vec_fffc && seen_vec_fffd && seen_led_fetch_low
                 && cpu_uart_tx_write_count >= 1) begin
                    $display("PASS: CPU boot smoke complete (fetch, LED, UART signon)");
                    $display("INFO: FFFC=%0b FFFD=%0b LED_FETCH=%0b UART_TX=%0d",
                             seen_vec_fffc, seen_vec_fffd,
                             seen_led_fetch_low, cpu_uart_tx_write_count);
                    done = 1'b1;
                    break;
                end
            end

            if (!done) begin
                $fatal(1,
                       "EhBASIC boot timed out: FFFC=%0b FFFD=%0b LED_FETCH=%0b UART_TX=%0d",
                       seen_vec_fffc, seen_vec_fffd,
                       seen_led_fetch_low, cpu_uart_tx_write_count);
            end

            // Send 'C' for Cold start via PS/2 so EhBASIC initializes:
            // scan code set 2 make code $21. The monitor translates it to 'c'
            // (PS2_xlat) and forces upper case (BUG-016).
            ps2_send_byte(8'h21, 1'b0, 1'b0);
            repeat (5000) @(posedge dut.w_cpu_clk);

            // Wait for the EhBASIC cold-start "Memory size" prompt. Counting
            // UART writes is not enough: the 31-byte monitor sign-on repeats
            // whenever the monitor reads a key other than C or W.
            begin : WAIT_READY
                integer m;
                done = 1'b0;
                for (m = 0; m < 2000000; m = m + 1) begin
                    @(posedge dut.w_cpu_clk);
                    if (seen_memory_size_prompt) begin
                        done = 1'b1;
                        break;
                    end
                end
                if (done)
                    $display("\nPASS: EhBASIC cold start complete (UART_TX=%0d, received=%0d)",
                             cpu_uart_tx_write_count, uart_wire_count);
                else
                    $fatal(1, "EhBASIC cold start: no \"Memory size\" on the UART pin (UART_TX=%0d, received=%0d)",
                           cpu_uart_tx_write_count, uart_wire_count);
            end

            $display("PASS: EhBASIC simulation complete");
            $display("INFO: UART_TX_WRITES=%0d PS2_IRQ=%0b", cpu_uart_tx_write_count, seen_ps2_irq);

            #100;
            $finish;
        end
    end

    endmodule : top_tb
    `default_nettype wire
