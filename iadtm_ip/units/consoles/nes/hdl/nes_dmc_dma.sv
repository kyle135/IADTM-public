//---------------------------------------------------------------------------------------
//  File:        nes_dmc_dma.sv
//  Module:      nes_dmc_dma
//  Description:
//      CPU-bus fetch sequencer for DMC sample bytes. The source address remains stable
//      for two clocks to match the registered CPU RAM read path.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module nes_dmc_dma
(
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_request,
    input  wire [15:0] i_source_addr,
    input  wire [7:0]  i_source_data,
    output logic       o_active,
    output logic [15:0] o_bus_addr,
    output logic       o_data_valid,
    output logic [7:0] o_data
);

    typedef enum logic [1:0] {
        DMA_IDLE,
        DMA_REQUEST,
        DMA_WAIT,
        DMA_CAPTURE
    } dma_state_t;

    dma_state_t r_state;
    logic [15:0] r_source_addr;

    always_comb begin
        o_active     = (r_state != DMA_IDLE);
        o_bus_addr   = r_source_addr;
        o_data_valid = (r_state == DMA_CAPTURE);
        o_data       = i_source_data;
    end

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state       <= DMA_IDLE;
            r_source_addr <= 16'h0000;
        end else begin
            case (r_state)
                DMA_IDLE: begin
                    if (i_request) begin
                        r_state       <= DMA_REQUEST;
                        r_source_addr <= i_source_addr;
                    end
                end
                DMA_REQUEST: r_state <= DMA_WAIT;
                DMA_WAIT:    r_state <= DMA_CAPTURE;
                DMA_CAPTURE: r_state <= DMA_IDLE;
                default:     r_state <= DMA_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
