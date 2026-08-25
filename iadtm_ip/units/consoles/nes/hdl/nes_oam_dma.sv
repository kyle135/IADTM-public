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
(   //----------------------------------------------//-----------------------------------
    // Global Signals                               // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire         i_clk,                      // Clock
    input  wire         i_rst_n,                    // Reset (active low)
    //----------------------------------------------//-----------------------------------
    // DMA Signals                                  // Descriptions
    //----------------------------------------------//-----------------------------------    
    input  wire         i_start,                    // Start DMA transfer
    input  wire  [ 7:0] i_page,                     // DMA source page address
    input  wire  [ 7:0] i_oam_start_adr,            // DMA OAM start address
    input  wire  [ 7:0] i_src_dat,                  // DMA source data
    output logic        o_act,                      // DMA active
    output logic [15:0] o_src_adr,                  // DMA source address
    output logic        o_oam_wr,                   // DMA OAM write enable
    output logic [ 7:0] o_oam_adr,                  // DMA OAM address
    output logic [ 7:0] o_oam_dat                   // DMA OAM data
);

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {                      // DMA state machine states
        DMA_IDLE,                                   // Idle state
        DMA_req,                                    // Request state
        DMA_WAIT,                                   // Wait state
        DMA_wr                                      // Write state
    } dma_state_t;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    dma_state_t r_state;                            // Current state of the DMA state machine
    logic [7:0] r_page;                             // DMA source page address
    logic [7:0] r_offset;                           // Offset into the DMA source page address
    logic [7:0] r_oam_start_adr;                    // DMA OAM start address

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_act = (r_state != DMA_IDLE);
        o_src_adr = {r_page, r_offset};
        o_oam_wr = (r_state == DMA_wr);
        o_oam_adr = r_oam_start_adr + r_offset;
        o_oam_dat = i_src_dat;
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state          <= DMA_IDLE;
            r_page           <= 8'h00;
            r_offset         <= 8'h00;
            r_oam_start_adr <= 8'h00;
        end else begin
            case (r_state)
                DMA_IDLE: begin
                    if (i_start) begin
                        r_state          <= DMA_req;
                        r_page           <= i_page;
                        r_offset         <= 8'h00;
                        r_oam_start_adr <= i_oam_start_adr;
                    end
                end
                DMA_req: r_state <= DMA_WAIT;
                DMA_WAIT:    r_state <= DMA_wr;
                DMA_wr: begin
                    if (r_offset == 8'hFF) begin
                        r_state <= DMA_IDLE;
                    end else begin
                        r_offset <= r_offset + 8'd1;
                        r_state  <= DMA_req;
                    end
                end
                default: r_state <= DMA_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire