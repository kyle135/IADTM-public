//---------------------------------------------------------------------------------------
// File Name: nes_dmc_dma.sv
// Module:      nes_dmc_dma
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   NES FPGA
//  Description:
//      CPU-bus fetch sequencer for DMC sample bytes. The source address remains stable
//      for two clocks to match the registered CPU RAM read path.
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
    input  wire         i_req,                      // DMA request
    input  wire  [15:0] i_src_adr,                  // DMA source address
    input  wire  [ 7:0] i_src_dat,                  // DMA source data
    output logic        o_act,                      // DMA active
    output logic [15:0] o_bus_adr,                  // DMA bus address
    output logic        o_dat_val,                  // DMA data valid
    output logic [ 7:0] o_dat                       // DMA data
);

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {                      // DMA state machine states
        DMA_IDLE,                                   // Idle state
        DMA_REQ,                                    // Request state
        DMA_WAIT,                                    // Wait state
        DMA_CAPTURE                                  // Capture state
    } dma_state_t;


    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    dma_state_t r_state;
    logic [15:0] r_src_adr;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_act = (r_state != DMA_IDLE);
        o_bus_adr = r_src_adr;
        o_dat_val = (r_state == DMA_CAPTURE);
        o_dat = i_src_dat;
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_state       <= DMA_IDLE;
            r_src_adr <= 16'h0000;
        end else begin
            case (r_state)
                DMA_IDLE: begin
                    if (i_req) begin
                        r_state <= DMA_REQ;
                        r_src_adr <= i_src_adr;
                    end
                end
                DMA_REQ: r_state <= DMA_WAIT;
                DMA_WAIT:    r_state <= DMA_CAPTURE;
                DMA_CAPTURE: r_state <= DMA_IDLE;
                default:     r_state <= DMA_IDLE;
            endcase
        end
    end

endmodule : nes_dmc_dma
`default_nettype wire
