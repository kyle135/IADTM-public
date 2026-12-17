// Author: Kyle D. Gilsdorf
// ============================================================================
// SPI mode 0 byte engine (CPOL = 0, CPHA = 0), MSB first.
// Pulse 'start' to send 'din'; 'done' pulses when 'dout' holds the reply.
// SCLK period = 2 * HALF clocks. MOSI idles high.
// ============================================================================
module spi_byte #(parameter integer HALF = 100)(
    input  wire       clk,
    input  wire       start,
    input  wire [7:0] din,
    output reg  [7:0] dout = 8'hFF,
    output reg        done = 1'b0,
    output reg        sclk = 1'b0,
    output reg        mosi = 1'b1,
    input  wire       miso
);
    reg [1:0] miso_s = 2'b11;
    always @(posedge clk) miso_s <= {miso_s[0], miso};

    reg [7:0] sh     = 8'hFF;
    reg [2:0] n      = 3'd0;
    reg [7:0] cnt    = 8'd0;
    reg       active = 1'b0;

    always @(posedge clk) begin
        done <= 1'b0;
        if (!active) begin
            if (start) begin
                active <= 1'b1; sh <= din; mosi <= din[7];
                n <= 3'd0; cnt <= 8'd0; sclk <= 1'b0;
            end
        end else if (cnt == HALF-1) begin
            cnt <= 8'd0;
            if (!sclk) begin                         // rising edge: sample MISO
                sclk <= 1'b1;
                sh   <= {sh[6:0], miso_s[1]};
            end else begin                           // falling edge: next bit
                sclk <= 1'b0;
                if (n == 3'd7) begin
                    active <= 1'b0; done <= 1'b1; dout <= sh; mosi <= 1'b1;
                end else begin
                    n <= n + 1'b1; mosi <= sh[7];
                end
            end
        end else
            cnt <= cnt + 1'b1;
    end
endmodule
