//---------------------------------------------------------------------------------------
// File Name: nes_dmc_dma.sv
// Module:      nes_dmc_dma
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   NES FPGA
//  Description:
//      CPU-bus fetch sequencer for DMC sample bytes, as the 2A03 runs it (nesdev "DMA").
//      Get and put cycles alternate (i_get: this CPU cycle is a get, the parity OAM DMA
//      reads on). A load request ($4015 enabling the DMC with its buffer empty) first
//      tries to halt the CPU on a get cycle, a reload (the buffer emptied) on a put. The
//      CPU honours RDY only on a read, so a try on a write cycle fails and the next cycle
//      tries again, whatever its parity. The halt is decided in the cycle it takes
//      (o_act is combinational on i_cpu_rd), then: a dummy cycle, an alignment cycle
//      only if the dummy was a get, and the get that reads the sample. A load therefore
//      takes 3 cycles and a reload 4. In the halt, dummy and alignment cycles the halted
//      CPU's read stays on the bus (o_get low), so its side effects repeat ($2007,
//      $4016/$4017, $2002); only the get cycle drives the DMC address.
//---------------------------------------------------------------------------------------
`default_nettype none
module nes_dmc_dma
(   //----------------------------------------------//-----------------------------------
    // Global Signals                               // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire        i_clk,                       // Clock
    input  wire        i_rst_n,                     // Reset (active low)
    //----------------------------------------------//-----------------------------------
    // DMA Signals                                  // Descriptions
    //----------------------------------------------//-----------------------------------
    input  wire         i_req,                      // DMA request (level, from the APU)
    input  wire         i_req_load,                 // The request is a load (halt on a get)
    input  wire         i_get,                      // This CPU cycle is a get cycle
    input  wire         i_cpu_rd,                   // The CPU reads in this cycle
    input  wire         i_block,                    // OAM DMA owns the bus: wait
    input  wire  [15:0] i_src_adr,                  // DMA source address
    input  wire  [ 7:0] i_src_dat,                  // DMA source data
    output logic        o_act,                      // DMA active: the CPU is halted this cycle
    output logic        o_get,                      // The get cycle: the bus reads o_bus_adr
    output logic [15:0] o_bus_adr,                  // DMA bus address
    output logic        o_dat_val,                  // DMA data valid
    output logic [ 7:0] o_dat                       // DMA data
);

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {                      // DMA state machine states
        DMA_IDLE,                                   // Idle (the halt cycle is decided here)
        DMA_DUMMY,                                  // Mandatory dummy cycle
        DMA_ALIGN,                                  // Alignment cycle (the dummy was a get)
        DMA_GET                                     // The sample read
    } dma_state_t;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    dma_state_t  r_state;
    logic        r_retry;                           // A halt try failed on a write: retry
    logic        w_try;                             // A halt try is due in this cycle
    logic        w_halt;                            // The halt cycle is this one

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always_comb begin
        w_try     = (r_state == DMA_IDLE) && i_req && !i_block &&
                    (r_retry || (i_req_load ? i_get : !i_get));
        w_halt    = w_try && i_cpu_rd;
        o_act     = w_halt || (r_state != DMA_IDLE);
        o_get     = (r_state == DMA_GET);
        o_bus_adr = i_src_adr;
        o_dat_val = (r_state == DMA_GET);
        o_dat     = i_src_dat;
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state <= DMA_IDLE;
            r_retry <= 1'b0;
        end else begin
            case (r_state)
                DMA_IDLE: begin
                    if (w_halt) begin
                        r_state <= DMA_DUMMY;
                        r_retry <= 1'b0;
                    end else if (w_try) begin
                        r_retry <= 1'b1;            // the CPU was writing
                    end else if (!i_req) begin
                        r_retry <= 1'b0;
                    end
                end
                DMA_DUMMY: r_state <= i_get ? DMA_ALIGN : DMA_GET;
                DMA_ALIGN: r_state <= DMA_GET;
                DMA_GET:   r_state <= DMA_IDLE;
                default:   r_state <= DMA_IDLE;
            endcase
        end
    end

endmodule : nes_dmc_dma
`default_nettype wire
