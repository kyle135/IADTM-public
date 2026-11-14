// ============================================================================
// UART receiver, 8N1. 'valid' pulses for one clock when 'data' is new.
// ============================================================================
module uart_rx #(parameter integer DIV = 5208)(
    input  wire       clk,
    input  wire       rx,
    output reg  [7:0] data  = 8'h00,
    output reg        valid = 1'b0
);
    reg [1:0]  sync  = 2'b11;
    always @(posedge clk) sync <= {sync[0], rx};
    wire rxd = sync[1];

    reg [1:0]  state = 2'd0;
    reg [15:0] cnt   = 16'd0;
    reg [2:0]  bitn  = 3'd0;
    reg [7:0]  sh    = 8'h00;

    always @(posedge clk) begin
        valid <= 1'b0;
        case (state)
            2'd0: if (!rxd) begin cnt <= DIV/2; state <= 2'd1; end
            2'd1: if (cnt == 0) begin
                      if (!rxd) begin cnt <= DIV-1; bitn <= 3'd0; state <= 2'd2; end
                      else state <= 2'd0;
                  end else cnt <= cnt - 1'b1;
            2'd2: if (cnt == 0) begin
                      sh  <= {rxd, sh[7:1]};
                      cnt <= DIV-1;
                      if (bitn == 3'd7) state <= 2'd3; else bitn <= bitn + 1'b1;
                  end else cnt <= cnt - 1'b1;
            2'd3: if (cnt == 0) begin
                      state <= 2'd0;
                      if (rxd) begin data <= sh; valid <= 1'b1; end
                  end else cnt <= cnt - 1'b1;
        endcase
    end
endmodule
