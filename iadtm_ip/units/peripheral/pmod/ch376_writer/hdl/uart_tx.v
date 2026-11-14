// ============================================================================
// UART transmitter, 8N1. Pulse 'start' while !busy to send 'data'.
// 'busy' rises the clock after 'start' and stays high through the stop bit.
// ============================================================================
module uart_tx #(parameter integer DIV = 5208)(
    input  wire       clk,
    input  wire [7:0] data,
    input  wire       start,
    output reg        tx = 1'b1,
    output wire       busy
);
    reg [9:0]  sh   = 10'h3FF;
    reg [3:0]  bits = 4'd0;
    reg [15:0] cnt  = 16'd0;
    assign busy = (bits != 0) || (cnt != 0);

    always @(posedge clk) begin
        if (cnt != 0)
            cnt <= cnt - 1'b1;
        else if (bits != 0) begin
            tx   <= sh[0];
            sh   <= {1'b1, sh[9:1]};
            bits <= bits - 1'b1;
            cnt  <= DIV-1;
        end else if (start) begin
            sh   <= {1'b1, data, 1'b0};
            bits <= 4'd10;
        end
    end
endmodule
