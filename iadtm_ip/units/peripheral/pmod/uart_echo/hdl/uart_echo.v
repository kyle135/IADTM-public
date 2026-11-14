// uart_echo.v - Basys 2 (Spartan-3E) + CP2102 USB-TTL test design
// Echoes every byte received back to the PC and shows it on LED7..LED0.
// 8 data bits, no parity, 1 stop bit (8N1). Default 9600 baud @ 50 MHz.

module uart_echo #(
    parameter CLK_HZ = 50_000_000,   // Basys 2 oscillator default
    parameter BAUD   = 9600
)(
    input  wire       mclk,
    input  wire       rx,            // from CP2102 TXD
    output reg        tx  = 1'b1,    // to   CP2102 RXD (idle high)
    output reg  [7:0] led = 8'h00
);
    localparam integer DIV = CLK_HZ / BAUD;   // clocks per bit (5208)

    // ---------------- Receiver ----------------
    reg [1:0] rx_sync = 2'b11;                // 2-FF synchronizer
    always @(posedge mclk) rx_sync <= {rx_sync[0], rx};
    wire rxd = rx_sync[1];

    reg [1:0]  rx_state = 2'd0;
    reg [15:0] rx_cnt   = 16'd0;
    reg [2:0]  rx_bit   = 3'd0;
    reg [7:0]  rx_shift = 8'd0;
    reg        rx_done  = 1'b0;

    always @(posedge mclk) begin
        rx_done <= 1'b0;
        case (rx_state)
            2'd0: if (!rxd) begin                      // start bit edge
                      rx_cnt   <= DIV/2;
                      rx_state <= 2'd1;
                  end
            2'd1: if (rx_cnt == 0) begin               // middle of start bit
                      if (!rxd) begin
                          rx_cnt   <= DIV-1;
                          rx_bit   <= 3'd0;
                          rx_state <= 2'd2;
                      end else
                          rx_state <= 2'd0;            // glitch, ignore
                  end else rx_cnt <= rx_cnt - 1'b1;
            2'd2: if (rx_cnt == 0) begin               // data bits, LSB first
                      rx_shift <= {rxd, rx_shift[7:1]};
                      rx_cnt   <= DIV-1;
                      if (rx_bit == 3'd7) rx_state <= 2'd3;
                      else                rx_bit   <= rx_bit + 1'b1;
                  end else rx_cnt <= rx_cnt - 1'b1;
            2'd3: if (rx_cnt == 0) begin               // stop bit
                      rx_state <= 2'd0;
                      if (rxd) rx_done <= 1'b1;        // valid frame
                  end else rx_cnt <= rx_cnt - 1'b1;
        endcase
    end

    // ---------------- One-byte buffer ----------------
    reg       pending  = 1'b0;
    reg [7:0] tx_data  = 8'd0;
    reg       tx_take  = 1'b0;

    always @(posedge mclk) begin
        if (rx_done) begin
            tx_data <= rx_shift;
            led     <= rx_shift;
            pending <= 1'b1;
        end else if (tx_take)
            pending <= 1'b0;
    end

    // ---------------- Transmitter ----------------
    reg [9:0]  tx_shift = 10'h3FF;
    reg [3:0]  tx_bits  = 4'd0;
    reg [15:0] tx_cnt   = 16'd0;

    always @(posedge mclk) begin
        tx_take <= 1'b0;
        if (tx_cnt != 0)
            tx_cnt <= tx_cnt - 1'b1;
        else if (tx_bits != 0) begin                   // shift out next bit
            tx       <= tx_shift[0];
            tx_shift <= {1'b1, tx_shift[9:1]};
            tx_bits  <= tx_bits - 1'b1;
            tx_cnt   <= DIV-1;
        end else if (pending && !tx_take) begin        // load new frame
            tx_shift <= {1'b1, tx_data, 1'b0};         // stop, data, start
            tx_bits  <= 4'd10;
            tx_take  <= 1'b1;
        end
    end
endmodule
