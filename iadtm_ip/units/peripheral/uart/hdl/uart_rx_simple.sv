//---------------------------------------------------------------------------------------
//  File:        uart_rx_simple.sv
//  Description: Minimal 8N1 UART receiver with single-byte valid pulse.
//---------------------------------------------------------------------------------------
`default_nettype none
module uart_rx_simple
#(
    parameter integer CLK_FREQ = 25_000_000,
    parameter integer BAUD     = 9_600
) (
    input  wire       i_clk,
    input  wire       i_rst_n,
    input  wire       i_rxd,
    output reg [7:0]  o_data,
    output reg        o_valid
);

    localparam integer CLKS_PER_BIT = (CLK_FREQ / BAUD);
    localparam integer HALF_BIT     = (CLKS_PER_BIT / 2);

    typedef enum logic [1:0] {
        ST_IDLE  = 2'd0,
        ST_START = 2'd1,
        ST_DATA  = 2'd2,
        ST_STOP  = 2'd3
    } state_t;

    state_t r_state;
    reg [15:0] r_clk_cnt;
    reg [2:0]  r_bit_idx;
    reg [7:0]  r_shift;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state   <= ST_IDLE;
            r_clk_cnt <= 16'd0;
            r_bit_idx <= 3'd0;
            r_shift   <= 8'd0;
            o_data    <= 8'd0;
            o_valid   <= 1'b0;
        end
        else begin
            o_valid <= 1'b0;

            unique case (r_state)
                ST_IDLE: begin
                    r_clk_cnt <= 16'd0;
                    r_bit_idx <= 3'd0;
                    if (!i_rxd)
                        r_state <= ST_START;
                end

                ST_START: begin
                    if (r_clk_cnt == HALF_BIT[15:0]) begin
                        r_clk_cnt <= 16'd0;
                        if (!i_rxd)
                            r_state <= ST_DATA;
                        else
                            r_state <= ST_IDLE;
                    end
                    else begin
                        r_clk_cnt <= r_clk_cnt + 16'd1;
                    end
                end

                ST_DATA: begin
                    if (r_clk_cnt == (CLKS_PER_BIT-1)) begin
                        r_clk_cnt <= 16'd0;
                        r_shift[r_bit_idx] <= i_rxd;
                        if (r_bit_idx == 3'd7)
                            r_state <= ST_STOP;
                        else
                            r_bit_idx <= r_bit_idx + 3'd1;
                    end
                    else begin
                        r_clk_cnt <= r_clk_cnt + 16'd1;
                    end
                end

                ST_STOP: begin
                    if (r_clk_cnt == (CLKS_PER_BIT-1)) begin
                        r_clk_cnt <= 16'd0;
                        r_state   <= ST_IDLE;
                        if (i_rxd) begin
                            o_data  <= r_shift;
                            o_valid <= 1'b1;
                        end
                    end
                    else begin
                        r_clk_cnt <= r_clk_cnt + 16'd1;
                    end
                end

                default: begin
                    r_state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule : uart_rx_simple
`default_nettype wire
