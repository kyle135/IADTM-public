`timescale 1ns / 1ps
// PCIe BAR0 scratchpad loopback — Arria 10 GX, 128-bit Avalon-ST
// 3DW TLPs fit in a single 128-bit beat (sop=eop=1).
// DW layout: [127:96]=DW0 [95:64]=DW1 [63:32]=DW2 [31:0]=DW3

module pcie_bar0_loopback_avst #(
    parameter [31:0] BAR0_BASE = 32'hFE00_0000,
    parameter        BAR0_BITS = 12
) (
    input  wire         clk,
    input  wire         rstn,

    input  wire [127:0] rx_data,
    input  wire         rx_valid,
    input  wire         rx_sop,
    input  wire         rx_eop,
    input  wire         rx_err,
    input  wire [  1:0] rx_empty,
    output wire         rx_ready,

    output reg  [127:0] tx_data,
    output reg          tx_valid,
    output reg          tx_sop,
    output reg          tx_eop,
    output reg          tx_err,
    input  wire         tx_ready,

    output reg  [127:0] fwd_data,
    output reg          fwd_valid,
    output reg          fwd_sop,
    output reg          fwd_eop,
    output reg          fwd_err,
    output reg  [  1:0] fwd_empty,
    input  wire         fwd_ready,

    input  wire [127:0] ddr_tx_data,
    input  wire         ddr_tx_valid,
    input  wire         ddr_tx_sop,
    input  wire         ddr_tx_eop,
    input  wire         ddr_tx_err,
    output wire         ddr_tx_ready
);

    localparam [1:0] S_IDLE    = 2'd0;
    localparam [1:0] S_SCRATCH = 2'd1;
    localparam [1:0] S_CPL     = 2'd2;
    localparam [1:0] S_FWD     = 2'd3;

    reg [  1:0] state;
    reg [ 15:0] r_req_id;
    reg [  7:0] r_tag;
    reg [ 31:0] r_addr;
    reg [ 31:0] r_rd_data;
    reg [127:0] r_fwd_buf;
    reg [  1:0] r_fwd_empty;

    wire [31:0] w_addr     = rx_data[63:32];
    wire        w_bar0_hit = (w_addr[31:BAR0_BITS] == BAR0_BASE[31:BAR0_BITS]);
    wire        w_is_mrd   = (rx_data[127:120] == 8'h00);
    wire        w_is_mwr   = (rx_data[127:120] == 8'h40);

    // 256x32-bit scratchpad (M20K on Arria 10 GX)
    reg [31:0] r_scratch [0:255];

    wire w_cpl_busy = (state == S_CPL);
    assign ddr_tx_ready = !w_cpl_busy && tx_ready;
    assign rx_ready     = (state == S_IDLE);

    always @(posedge clk) begin
        if (!rstn) begin
            state       <= S_IDLE;
            r_req_id    <= 16'd0;
            r_tag       <=  8'd0;
            r_addr      <= 32'd0;
            r_rd_data   <= 32'd0;
            r_fwd_buf   <= 128'd0;
            r_fwd_empty <= 2'd0;
            tx_data     <= 128'd0;
            tx_valid    <= 1'b0;
            tx_sop      <= 1'b0;
            tx_eop      <= 1'b0;
            tx_err      <= 1'b0;
            fwd_data    <= 128'd0;
            fwd_valid   <= 1'b0;
            fwd_sop     <= 1'b0;
            fwd_eop     <= 1'b0;
            fwd_err     <= 1'b0;
            fwd_empty   <= 2'd0;
        end else begin
            tx_valid  <= 1'b0;
            fwd_valid <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (rx_valid && rx_sop && rx_eop && !rx_err) begin
                        if (w_bar0_hit && w_is_mwr) begin
                            r_scratch[w_addr[9:2]] <= rx_data[31:0];
                        end else if (w_bar0_hit && w_is_mrd) begin
                            r_req_id  <= rx_data[95:80];
                            r_tag     <= rx_data[79:72];
                            r_addr    <= w_addr;
                            r_rd_data <= r_scratch[w_addr[9:2]];
                            state     <= S_SCRATCH;
                        end else begin
                            r_fwd_buf   <= rx_data;
                            r_fwd_empty <= rx_empty;
                            state       <= S_FWD;
                        end
                    end
                end

                S_SCRATCH: state <= S_CPL;

                S_CPL: begin
                    if (tx_ready) begin
                        tx_data  <= {
                            32'h4A00_0001,
                            32'h0000_0004,
                            r_req_id, r_tag, 1'b0, r_addr[6:0],
                            r_rd_data
                        };
                        tx_valid <= 1'b1;
                        tx_sop   <= 1'b1;
                        tx_eop   <= 1'b1;
                        tx_err   <= 1'b0;
                        state    <= S_IDLE;
                    end
                end

                S_FWD: begin
                    if (fwd_ready) begin
                        fwd_data  <= r_fwd_buf;
                        fwd_valid <= 1'b1;
                        fwd_sop   <= 1'b1;
                        fwd_eop   <= 1'b1;
                        fwd_err   <= 1'b0;
                        fwd_empty <= r_fwd_empty;
                        state     <= S_IDLE;
                    end
                end

                default: state <= S_IDLE;
            endcase

            if (!w_cpl_busy && ddr_tx_valid) begin
                tx_data  <= ddr_tx_data;
                tx_valid <= 1'b1;
                tx_sop   <= ddr_tx_sop;
                tx_eop   <= ddr_tx_eop;
                tx_err   <= ddr_tx_err;
            end
        end
    end

endmodule
