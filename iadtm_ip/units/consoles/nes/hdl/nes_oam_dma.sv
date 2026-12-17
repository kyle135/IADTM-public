//---------------------------------------------------------------------------------------
// File Name: nes_oam_dma.sv
// Module:      nes_oam_dma
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   NES FPGA
//  Description:
//      OAM DMA sequencer for CPU writes to $4014. Transfers consume one halt cycle,
//      an optional alignment cycle, and 256 alternating CPU-bus read/write pairs.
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
    input  wire         i_cpu_cycle_odd,            // CPU cycle parity at request
    input  wire  [ 7:0] i_page,                     // DMA source page address
    input  wire  [ 7:0] i_oam_start_adr,            // DMA OAM start address
    input  wire  [ 7:0] i_src_dat,                  // DMA source data
    output logic        o_act,                      // DMA active
    output logic        o_rd,                       // DMA read cycle (CPU bus read at o_src_adr)
    output logic [15:0] o_src_adr,                  // DMA source address
    output logic        o_oam_wr,                   // DMA OAM write enable
    output logic [ 7:0] o_oam_adr,                  // DMA OAM address
    output logic [ 7:0] o_oam_dat                   // DMA OAM data
);

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                      // DMA state machine states
        DMA_IDLE,                                   // Idle state
        DMA_HALT,                                   // CPU halt cycle
        DMA_ALIGN,                                  // Optional get/put alignment cycle
        DMA_RD,                                     // CPU-bus read cycle
        DMA_WR                                      // Write state
    } dma_state_t;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    dma_state_t r_state;                            // Current state of the DMA state machine
    logic [7:0] r_page;                             // DMA source page address
    logic [7:0] r_offset;                           // Offset into the DMA source page address
    logic [7:0] r_oam_start_adr;                    // DMA OAM start address
    logic       r_need_align;                       // Add one cycle for odd start parity
    logic [7:0] r_dat;                              // Byte read in DMA_RD, written in DMA_WR

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_act = (r_state != DMA_IDLE);
        o_rd  = (r_state == DMA_RD);
        // Get cycle (DMA_RD) reads page:offset; the put cycle (DMA_WR) writes
        // the byte latched at its end. Read data arrives in the same cycle
        // (work RAM reads on the falling clock edge, PRG reads are direct).
        o_src_adr = {r_page, r_offset};
        o_oam_wr = (r_state == DMA_WR);
        o_oam_adr = r_oam_start_adr + r_offset;
        o_oam_dat = r_dat;
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state          <= DMA_IDLE;
            r_page           <= 8'h00;
            r_offset         <= 8'h00;
            r_oam_start_adr <= 8'h00;
            r_need_align     <= 1'b0;
            r_dat            <= 8'h00;
        end else begin
            case (r_state)
                DMA_IDLE: begin
                    if (i_start) begin
                        r_state          <= DMA_HALT;
                        r_page           <= i_page;
                        r_offset         <= 8'h00;
                        r_oam_start_adr <= i_oam_start_adr;
                        r_need_align     <= i_cpu_cycle_odd;
                    end
                end
                DMA_HALT: r_state <= r_need_align ? DMA_ALIGN : DMA_RD;
                DMA_ALIGN: r_state <= DMA_RD;
                DMA_RD: begin
                    r_dat   <= i_src_dat;
                    r_state <= DMA_WR;
                end
                DMA_WR: begin
                    if (r_offset == 8'hFF) begin
                        r_state <= DMA_IDLE;
                    end else begin
                        r_offset <= r_offset + 8'd1;
                        r_state  <= DMA_RD;
                    end
                end
                default: r_state <= DMA_IDLE;
            endcase
        end
    end

endmodule : nes_oam_dma
`default_nettype wire
