// Author: Kyle D. Gilsdorf
`timescale 1ns / 1ps
//============================================================================
// Module:  periph_top
// Description: Peripheral Subsystem Top-Level (AHB Slave)
//
// Receives the CPU p_* AHB master port and decodes it to individual
// peripheral slaves within the 64 KB peripheral window.
//
// Address map  (CPU data-bus decoder puts this at 0x1000_0000..0x1000_FFFF):
//   Offset 0x0000..0x003F   GPIO     64 B
//   Offset 0x0040..0x007F   UART0    64 B
//   Offset 0x0080..0x00BF   Timer0   64 B
//   Offset 0x00C0..0xFFFF   Reserved
//
// AHB pipeline:
//   Address phase : HSEL, HADDR, HWRITE, HTRANS sampled and registered.
//   Data phase    : HWDATA valid; registered address/write used to commit.
//   HREADY = 1 always (single-cycle register access).
//
// GPIO register map (relative to peripheral window base):
//   0x00  GPIO_DATA_OUT  R/W  Output data register
//   0x04  GPIO_DIR       R/W  Direction register (1=output, 0=input)
//   0x08  GPIO_DATA_IN   R    Current pad-input snapshot
//
// UART0 register map:
//   0x40  UART_DATA  W=load TX byte; R=read RX byte
//   0x44  UART_STAT  R   bit0=tx_idle, bit1=rx_valid
//   0x48  UART_CTRL  R/W bit0=rx_irq_en (stored, not yet wired to interrupt)
//   0x4C  UART_DIV   R/W 16-bit baud-rate divisor (clk_cycles_per_bit − 1)
//                        Default 0x01B1 → 115200 baud at ~50 MHz
//
// Timer0 register map:
//   0x80  TIMER_CNT   R/W  32-bit up-counter (write to preset)
//   0x84  TIMER_CMP   R/W  Compare register (sets TIMER_STAT when CNT == CMP)
//   0x88  TIMER_CTRL  R/W  bit0=enable, bit1=irq_enable, bit2=auto_reload
//   0x8C  TIMER_STAT  R/W  bit0=match pending: set when CNT == CMP while enabled, holds until
//                          1 is written to it. timer0_irq = irq_enable & pending
//============================================================================

module periph_top
#(  //-------------------------------//------------------------------------------------
    // Parameters                    // Descriptions
    //-------------------------------//------------------------------------------------
    parameter int A = 32,            // AHB address width
    parameter int D = 32             // AHB data width
)(  //-------------------------------//------------------------------------------------
    // Global Signals                // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         clk,         // System clock (same domain as CPU complex)
    input  wire         rst_n,        // Active-low asynchronous reset
    //-------------------------------//------------------------------------------------
    // AHB Slave Port (from CPU p_*) // Descriptions
    //-------------------------------//------------------------------------------------
    input  wire         HSEL,        // Peripheral window select, active high
    input  wire         HWRITE,      // Write enable, active high
    input  wire [  1:0] HTRANS,      // Transfer type (IDLE/BUSY/NONSEQ/SEQ)
    input  wire [  2:0] HSIZE,       // Transfer size (0=8-bit, 1=16-bit, 2=32-bit)
    input  wire [A-1:0] HADDR,       // Transfer address
    input  wire [D-1:0] HWDATA,      // Write data from CPU
    output wire [D-1:0] HRDATA,      // Read data to CPU
    output wire         HREADY,      // Transfer complete, active high
    //-------------------------------//------------------------------------------------
    // GPIO                          // Descriptions
    //-------------------------------//------------------------------------------------
    output wire [31:0]  gpio_out,    // GPIO output data (to pads via OE)
    output wire [31:0]  gpio_oe,     // GPIO output enable per bit (1=output)
    input  wire [31:0]  gpio_in,     // GPIO input data (from pads)
    //-------------------------------//------------------------------------------------
    // UART0                         // Descriptions
    //-------------------------------//------------------------------------------------
    output wire         uart0_txd,   // UART0 serial transmit
    input  wire         uart0_rxd,   // UART0 serial receive
    output wire         uart0_irq,   // UART0 RX interrupt (level, active high; rx_irq_en & rx_valid)
    //-------------------------------//------------------------------------------------
    // Timer0                        // Descriptions
    //-------------------------------//------------------------------------------------
    output wire         timer0_irq,   // Timer0 interrupt output (level, active high)
    //-------------------------------//------------------------------------------------
    // CPU Hardware Interrupt Bus    // Descriptions
    //-------------------------------//------------------------------------------------
    output wire [  5:0] cpu_irq       // hw_irq[5:0] to CPU CP0 (HW0=timer0, HW1=uart0)
);

    //=========================================================================
    // AHB Address-Phase Pipeline
    //=========================================================================
    // Register address-phase signals so:
    //   - HWDATA (write data phase) can be committed to the correct register
    //   - HRDATA (read data phase) is driven from registered address
    //
    // Read protocol (2-cycle, zero extra logic in the master critical path):
    //   Cycle N   (address phase): HSEL=1, HTRANS=NONSEQ/SEQ, !HWRITE
    //             → slave registers HADDR → drives HREADY=0 to insert 1 wait state
    //   Cycle N+1 (data phase):    HREADY=1, HRDATA valid from ahb_addr_r
    //
    // Write protocol (unchanged, 1-cycle, HREADY always 1 for writes):
    //   Cycle N   (address phase): HSEL=1, HTRANS=NONSEQ/SEQ, HWRITE=1, HREADY=1
    //   Cycle N+1 (data phase):    write strobe fires on ahb_addr_r / ahb_sel_r
    //-------------------------------------------------------------------------
    reg         ahb_sel_r;
    reg         ahb_write_r;
    reg [A-1:0] ahb_addr_r;
    // 1-cycle read wait state: asserted in the address phase of a read,
    // de-asserted the following cycle (= data phase, HRDATA now valid).
    reg         hready_r;             // registered HREADY output

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ahb_sel_r   <= 1'b0;
            ahb_write_r <= 1'b0;
            ahb_addr_r  <= '0;
            hready_r    <= 1'b1;
        end else begin
            // Hold the transfer through its wait state: the address phase ended with it, and
            // the master may already show IDLE or another address (as behind ahb_arbiter).
            if (hready_r) begin
                ahb_sel_r   <= HSEL & HTRANS[1];
                ahb_write_r <= HWRITE;
                ahb_addr_r  <= HADDR;
            end
            // Insert 1 wait state at the start of any read transaction:
            //   hready_r goes LOW when a new read address phase is seen.
            //   It returns HIGH next cycle (= data phase), at which point
            //   HRDATA is valid from the now-registered ahb_addr_r.
            hready_r    <= !(HSEL & HTRANS[1] & !HWRITE & hready_r);
        end
    end

    //=========================================================================
    // Address Decode
    //=========================================================================
    // All selects and read data come from registers loaded in the address phase
    // so that HRDATA is a pure data-phase response with no combinatorial path
    // from the live (DMMU-driven) HADDR back to rd_b_dat.
    //-------------------------------------------------------------------------

    // Registered selects (data phase), for the write strobes
    wire sel_gpio_r   = ahb_sel_r & (ahb_addr_r[15:6] == 10'h000);
    wire sel_uart0_r  = ahb_sel_r & (ahb_addr_r[15:6] == 10'h001);
    wire sel_timer0_r = ahb_sel_r & (ahb_addr_r[15:6] == 10'h002);

    // Fine-grained write strobes (data phase) — unchanged
    wire wr_gpio_data_out = sel_gpio_r   & ahb_write_r & (ahb_addr_r[5:2] == 4'h0);  // 0x00
    wire wr_gpio_dir      = sel_gpio_r   & ahb_write_r & (ahb_addr_r[5:2] == 4'h1);  // 0x04

    wire wr_uart_data     = sel_uart0_r  & ahb_write_r & (ahb_addr_r[5:2] == 4'h0);  // 0x40
    wire wr_uart_ctrl     = sel_uart0_r  & ahb_write_r & (ahb_addr_r[5:2] == 4'h2);  // 0x48
    wire wr_uart_div      = sel_uart0_r  & ahb_write_r & (ahb_addr_r[5:2] == 4'h3);  // 0x4C

    wire wr_timer_cnt     = sel_timer0_r & ahb_write_r & (ahb_addr_r[5:2] == 4'h0);  // 0x80
    wire wr_timer_cmp     = sel_timer0_r & ahb_write_r & (ahb_addr_r[5:2] == 4'h1);  // 0x84
    wire wr_timer_ctrl    = sel_timer0_r & ahb_write_r & (ahb_addr_r[5:2] == 4'h2);  // 0x88
    wire wr_timer_stat    = sel_timer0_r & ahb_write_r & (ahb_addr_r[5:2] == 4'h3);  // 0x8C

    // Fine-grained read selects, one-hot. They are decoded from HADDR in the address phase and
    // registered with ahb_addr_r, so the data phase is only the AND-OR mux below: decoding the
    // registered address there as well missed 10 ns at sky130's slow corner (HW-041).
    wire rd_addr_phase = HSEL & HTRANS[1] & !HWRITE;
    reg  rd_gpio_data_out_r;
    reg  rd_gpio_dir_r;
    reg  rd_gpio_data_in_r;
    reg  rd_uart_data_r;
    reg  rd_uart_stat_r;
    reg  rd_uart_ctrl_r;
    reg  rd_uart_div_r;
    reg  rd_timer_cnt_r;
    reg  rd_timer_cmp_r;
    reg  rd_timer_ctrl_r;
    reg  rd_timer_stat_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_gpio_data_out_r <= 1'b0;
            rd_gpio_dir_r      <= 1'b0;
            rd_gpio_data_in_r  <= 1'b0;
            rd_uart_data_r     <= 1'b0;
            rd_uart_stat_r     <= 1'b0;
            rd_uart_ctrl_r     <= 1'b0;
            rd_uart_div_r      <= 1'b0;
            rd_timer_cnt_r     <= 1'b0;
            rd_timer_cmp_r     <= 1'b0;
            rd_timer_ctrl_r    <= 1'b0;
            rd_timer_stat_r    <= 1'b0;
        end else if (hready_r) begin
            rd_gpio_data_out_r <= rd_addr_phase & (HADDR[15:2] == {10'h000, 4'h0});
            rd_gpio_dir_r      <= rd_addr_phase & (HADDR[15:2] == {10'h000, 4'h1});
            rd_gpio_data_in_r  <= rd_addr_phase & (HADDR[15:2] == {10'h000, 4'h2});
            rd_uart_data_r     <= rd_addr_phase & (HADDR[15:2] == {10'h001, 4'h0});
            rd_uart_stat_r     <= rd_addr_phase & (HADDR[15:2] == {10'h001, 4'h1});
            rd_uart_ctrl_r     <= rd_addr_phase & (HADDR[15:2] == {10'h001, 4'h2});
            rd_uart_div_r      <= rd_addr_phase & (HADDR[15:2] == {10'h001, 4'h3});
            rd_timer_cnt_r     <= rd_addr_phase & (HADDR[15:2] == {10'h002, 4'h0});
            rd_timer_cmp_r     <= rd_addr_phase & (HADDR[15:2] == {10'h002, 4'h1});
            rd_timer_ctrl_r    <= rd_addr_phase & (HADDR[15:2] == {10'h002, 4'h2});
            rd_timer_stat_r    <= rd_addr_phase & (HADDR[15:2] == {10'h002, 4'h3});
        end
    end

    //=========================================================================
    // GPIO
    //=========================================================================
    reg [31:0] gpio_data_out_r;
    reg [31:0] gpio_dir_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpio_data_out_r <= 32'h0;
            gpio_dir_r      <= 32'h0;
        end else begin
            if (wr_gpio_data_out) gpio_data_out_r <= HWDATA[31:0];
            if (wr_gpio_dir)      gpio_dir_r      <= HWDATA[31:0];
        end
    end

    assign gpio_out = gpio_data_out_r;
    assign gpio_oe  = gpio_dir_r;

    //=========================================================================
    // UART0 — 8N1, configurable baud rate
    //=========================================================================

    // Configuration registers
    reg  [ 7:0] uart0_ctrl_r;        // bit0 = rx_irq_en
    reg  [15:0] uart0_div_r;         // baud divisor (clk_cycles_per_bit − 1)

    //-------------------------------------------------------------------------
    // TX state machine
    //   IDLE → START (hold start bit) → DATA (8 bits, LSB first) → STOP
    //-------------------------------------------------------------------------
    localparam TX_IDLE  = 2'd0;
    localparam TX_START = 2'd1;
    localparam TX_DATA  = 2'd2;
    localparam TX_STOP  = 2'd3;

    reg [ 1:0] tx_state_r;
    reg [ 9:0] tx_shift_r;           // {stop, d[7:0], start}
    reg [ 2:0] tx_bit_cnt_r;
    reg [15:0] tx_baud_cnt_r;
    reg        tx_out_r;
    wire       tx_idle = (tx_state_r == TX_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state_r    <= TX_IDLE;
            tx_shift_r    <= 10'h3FF;
            tx_bit_cnt_r  <= 3'd0;
            tx_baud_cnt_r <= 16'd0;
            tx_out_r      <= 1'b1;
            uart0_ctrl_r  <= 8'h0;
            uart0_div_r   <= 16'h01B1;
        end else begin
            if (wr_uart_ctrl) uart0_ctrl_r <= HWDATA[7:0];
            if (wr_uart_div)  uart0_div_r  <= HWDATA[15:0];

            case (tx_state_r)
                TX_IDLE: begin
                    tx_out_r <= 1'b1;
                    if (wr_uart_data) begin
                        tx_shift_r    <= {1'b1, HWDATA[7:0], 1'b0};
                        tx_baud_cnt_r <= uart0_div_r;
                        tx_out_r      <= 1'b0;       // start bit
                        tx_bit_cnt_r  <= 3'd0;
                        tx_state_r    <= TX_START;
                    end
                end

                TX_START: begin
                    tx_out_r <= 1'b0;
                    if (tx_baud_cnt_r == 16'd0) begin
                        tx_baud_cnt_r <= uart0_div_r;
                        tx_out_r      <= tx_shift_r[1];
                        tx_shift_r    <= {1'b1, tx_shift_r[9:1]};
                        tx_bit_cnt_r  <= 3'd0;
                        tx_state_r    <= TX_DATA;
                    end else begin
                        tx_baud_cnt_r <= tx_baud_cnt_r - 16'd1;
                    end
                end

                TX_DATA: begin
                    if (tx_baud_cnt_r == 16'd0) begin
                        tx_baud_cnt_r <= uart0_div_r;
                        if (tx_bit_cnt_r == 3'd7) begin
                            tx_out_r   <= 1'b1;      // stop bit
                            tx_state_r <= TX_STOP;
                        end else begin
                            tx_bit_cnt_r <= tx_bit_cnt_r + 3'd1;
                            tx_out_r     <= tx_shift_r[1];
                            tx_shift_r   <= {1'b1, tx_shift_r[9:1]};
                        end
                    end else begin
                        tx_baud_cnt_r <= tx_baud_cnt_r - 16'd1;
                    end
                end

                TX_STOP: begin
                    tx_out_r <= 1'b1;
                    if (tx_baud_cnt_r == 16'd0)
                        tx_state_r <= TX_IDLE;
                    else
                        tx_baud_cnt_r <= tx_baud_cnt_r - 16'd1;
                end

                default: tx_state_r <= TX_IDLE;
            endcase
        end
    end

    //-------------------------------------------------------------------------
    // RX state machine — center-sample 8N1
    //   IDLE → START (wait ½ baud to center) → DATA (8 bits) → DONE
    //-------------------------------------------------------------------------
    localparam RX_IDLE  = 2'd0;
    localparam RX_START = 2'd1;
    localparam RX_DATA  = 2'd2;
    localparam RX_DONE  = 2'd3;

    reg [ 1:0] rx_state_r;
    reg [ 7:0] rx_shift_r;
    reg [ 2:0] rx_bit_cnt_r;
    reg [15:0] rx_baud_cnt_r;
    reg [ 7:0] rx_data_r;
    reg        rx_valid_r;

    assign uart0_txd  = tx_out_r;
    assign uart0_irq  = uart0_ctrl_r[0] & rx_valid_r;  // rx_irq_en & rx received

    // 2-FF synchroniser for uart0_rxd
    reg rxd_s0, rxd_s1, rxd_prev;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rxd_s0        <= 1'b1;
            rxd_s1        <= 1'b1;
            rxd_prev      <= 1'b1;
            rx_state_r    <= RX_IDLE;
            rx_shift_r    <= 8'h0;
            rx_bit_cnt_r  <= 3'd0;
            rx_baud_cnt_r <= 16'd0;
            rx_data_r     <= 8'h0;
            rx_valid_r    <= 1'b0;
        end else begin
            rxd_s0   <= uart0_rxd;
            rxd_s1   <= rxd_s0;
            rxd_prev <= rxd_s1;

            // Clear rx_valid when UART_DATA is read (address phase)
            if (rd_uart_data_r)
                rx_valid_r <= 1'b0;

            case (rx_state_r)
                RX_IDLE: begin
                    // Falling edge = start bit
                    if (rxd_prev && !rxd_s1) begin
                        rx_baud_cnt_r <= {1'b0, uart0_div_r[15:1]}; // ½ baud
                        rx_bit_cnt_r  <= 3'd0;
                        rx_state_r    <= RX_START;
                    end
                end

                RX_START: begin
                    if (rx_baud_cnt_r == 16'd0) begin
                        if (!rxd_s1) begin   // still low → valid start bit
                            rx_baud_cnt_r <= uart0_div_r;
                            rx_state_r    <= RX_DATA;
                        end else begin       // glitch, abort
                            rx_state_r    <= RX_IDLE;
                        end
                    end else begin
                        rx_baud_cnt_r <= rx_baud_cnt_r - 16'd1;
                    end
                end

                RX_DATA: begin
                    if (rx_baud_cnt_r == 16'd0) begin
                        rx_baud_cnt_r <= uart0_div_r;
                        rx_shift_r    <= {rxd_s1, rx_shift_r[7:1]};
                        if (rx_bit_cnt_r == 3'd7)
                            rx_state_r <= RX_DONE;
                        else
                            rx_bit_cnt_r <= rx_bit_cnt_r + 3'd1;
                    end else begin
                        rx_baud_cnt_r <= rx_baud_cnt_r - 16'd1;
                    end
                end

                RX_DONE: begin
                    // Wait for stop bit period then commit
                    if (rx_baud_cnt_r == 16'd0) begin
                        rx_data_r  <= rx_shift_r;
                        rx_valid_r <= 1'b1;
                        rx_state_r <= RX_IDLE;
                    end else begin
                        rx_baud_cnt_r <= rx_baud_cnt_r - 16'd1;
                    end
                end

                default: rx_state_r <= RX_IDLE;
            endcase
        end
    end

    //=========================================================================
    // Timer0 — 32-bit up-counter with compare and optional auto-reload
    //=========================================================================
    reg [31:0] timer_cnt_r;
    reg [31:0] timer_cmp_r;
    reg [ 2:0] timer_ctrl_r;   // {auto_reload, irq_enable, enable}
    reg        timer_pend_r;   // a match not yet cleared by software

    wire timer_en        = timer_ctrl_r[0];
    wire timer_irq_en    = timer_ctrl_r[1];
    wire timer_auto_rld  = timer_ctrl_r[2];
    wire timer_match     = (timer_cnt_r == timer_cmp_r);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            timer_cnt_r  <= 32'h0;
            timer_cmp_r  <= 32'h0;
            timer_ctrl_r <= 3'h0;
            timer_pend_r <= 1'b0;
        end else begin
            if (wr_timer_cmp)  timer_cmp_r  <= HWDATA[31:0];
            if (wr_timer_ctrl) timer_ctrl_r <= HWDATA[2:0];

            // The count equals CMP for one clock only, so the match is held for the CPU.
            // A match in the clock of a clear is a new one and stays pending.
            if (timer_en && timer_match)         timer_pend_r <= 1'b1;
            else if (wr_timer_stat && HWDATA[0]) timer_pend_r <= 1'b0;

            // CPU write to CNT takes priority over increment
            if (wr_timer_cnt) begin
                timer_cnt_r <= HWDATA[31:0];
            end else if (timer_en) begin
                if (timer_match && timer_auto_rld)
                    timer_cnt_r <= 32'h0;
                else
                    timer_cnt_r <= timer_cnt_r + 32'h1;
            end
        end
    end

    assign timer0_irq = timer_irq_en & timer_pend_r;

    //=========================================================================
    // AHB Read-Data Mux
    //=========================================================================
    // Driven from registered (data-phase) decode: HRDATA is valid when HREADY=1.
    // All paths are combinational from the registered one-hot selects — no live HADDR
    // dependency, breaking the DMMU→AHB→HRDATA→rd_b_dat timing chain.
    //-------------------------------------------------------------------------
    assign HRDATA =
        ({D{rd_gpio_data_out_r}} & {{(D-32){1'b0}}, gpio_data_out_r}) |
        ({D{rd_gpio_dir_r     }} & {{(D-32){1'b0}}, gpio_dir_r}) |
        ({D{rd_gpio_data_in_r }} & {{(D-32){1'b0}}, gpio_in}) |
        ({D{rd_uart_data_r    }} & {{(D- 8){1'b0}}, rx_data_r}) |
        ({D{rd_uart_stat_r    }} & {{(D- 2){1'b0}}, rx_valid_r, tx_idle}) |
        ({D{rd_uart_ctrl_r    }} & {{(D- 8){1'b0}}, uart0_ctrl_r}) |
        ({D{rd_uart_div_r     }} & {{(D-16){1'b0}}, uart0_div_r}) |
        ({D{rd_timer_cnt_r    }} & {{(D-32){1'b0}}, timer_cnt_r}) |
        ({D{rd_timer_cmp_r    }} & {{(D-32){1'b0}}, timer_cmp_r}) |
        ({D{rd_timer_ctrl_r   }} & {{(D- 3){1'b0}}, timer_ctrl_r}) |
        ({D{rd_timer_stat_r   }} & {{(D- 1){1'b0}}, timer_pend_r});

    // hw_irq bus: HW0=timer0 (IP[2]), HW1=uart0 (IP[3]), HW5:HW2 unassigned
    assign cpu_irq = {4'h0, uart0_irq, timer0_irq};

    assign HREADY = hready_r; // 0 on read address phase, 1 on read data phase (and always for writes)

endmodule
