//---------------------------------------------------------------------------------------
//  File:        nes_oam_dma.sv
//  Module:      nes_oam_dma
//  Description:
//      OAM DMA sequencer for CPU writes to $4014. The source address remains stable
//      for two clocks to match the registered CPU RAM read path before each OAM write.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module nes_oam_dma
(
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_start,
    input  wire [7:0]  i_page,
    input  wire [7:0]  i_oam_start_addr,
    input  wire [7:0]  i_source_data,
    output logic       o_active,
    output logic [15:0] o_source_addr,
    output logic       o_oam_wr,
    output logic [7:0] o_oam_addr,
    output logic [7:0] o_oam_data
);

    typedef enum logic [1:0] {
        DMA_IDLE,
        DMA_REQUEST,
        DMA_WAIT,
        DMA_WRITE
    } dma_state_t;

    dma_state_t r_state;
    logic [7:0] r_page;
    logic [7:0] r_offset;
    logic [7:0] r_oam_start_addr;

    always_comb begin
        o_active      = (r_state != DMA_IDLE);
        o_source_addr = {r_page, r_offset};
        o_oam_wr      = (r_state == DMA_WRITE);
        o_oam_addr    = r_oam_start_addr + r_offset;
        o_oam_data    = i_source_data;
    end

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state          <= DMA_IDLE;
            r_page           <= 8'h00;
            r_offset         <= 8'h00;
            r_oam_start_addr <= 8'h00;
        end else begin
            case (r_state)
                DMA_IDLE: begin
                    if (i_start) begin
                        r_state          <= DMA_REQUEST;
                        r_page           <= i_page;
                        r_offset         <= 8'h00;
                        r_oam_start_addr <= i_oam_start_addr;
                    end
                end
                DMA_REQUEST: r_state <= DMA_WAIT;
                DMA_WAIT:    r_state <= DMA_WRITE;
                DMA_WRITE: begin
                    if (r_offset == 8'hFF) begin
                        r_state <= DMA_IDLE;
                    end else begin
                        r_offset <= r_offset + 8'd1;
                        r_state  <= DMA_REQUEST;
                    end
                end
                default: r_state <= DMA_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire