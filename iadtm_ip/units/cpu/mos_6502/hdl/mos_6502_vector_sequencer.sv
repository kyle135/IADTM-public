//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_vector_sequencer.sv
//  Module:      mos_6502_vector_sequencer
//  Description:
//      Vector and reset sequencing for the MOS 6502. Handles reset vector fetch
//      (0xFFFC/0xFFFD), interrupt/NMI vectors (0xFFFE/0xFFFF, 0xFFFA/0xFFFB),
//      and BRK vector (0xFFFE/0xFFFF). Manages the initial fetch phase and
//      vector-to-PC initialization.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_vector_sequencer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address bus width
    parameter integer D = 8                     // Data bus width
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_irq_pending,         // IRQ pending qualifier
    input  wire          i_nmi_pending,         // NMI pending qualifier
    input  wire          i_vector_fetch_done,   // Two-byte vector fetch complete
    input  wire  [D-1:0] i_vector_lo,           // Vector low byte (fetched from vector address)
    input  wire  [D-1:0] i_vector_hi,           // Vector high byte (fetched from vector address + 1)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_in_reset,            // System in reset vector fetch phase
    output logic         o_in_irq_vector,       // System fetching IRQ/BRK vector
    output logic         o_in_nmi_vector,       // System fetching NMI vector
    output logic [A-1:0] o_vector_addr_lo,      // Vector address for low byte fetch
    output logic [A-1:0] o_vector_addr_hi,      // Vector address for high byte fetch
    output logic [A-1:0] o_pc_from_vector,      // PC value loaded from fetched vector
    output logic         o_vector_valid         // Vector data is valid for PC load
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Vector ROM addresses (6502 standard)
    localparam logic [A-1:0] VECTOR_RESET   = 16'hFFFC;  // Reset vector at 0xFFFC/0xFFFD
    localparam logic [A-1:0] VECTOR_IRQ     = 16'hFFFE;  // IRQ/BRK vector at 0xFFFE/0xFFFF
    localparam logic [A-1:0] VECTOR_NMI     = 16'hFFFA;  // NMI vector at 0xFFFA/0xFFFB

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    // Vector sequencer states
    typedef enum logic [1:0] {
        S_NORMAL      = 2'd0,     // Normal instruction fetch
        S_VECTOR      = 2'd1,     // Fetching vector from ROM
        S_VECTOR_DONE = 2'd2      // Vector fetch complete, PC ready
    } vec_state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    vec_state_t   r_vec_state;
    vec_state_t   c_vec_state_nxt;
    logic [A-1:0] r_vector_base;
    logic [A-1:0] c_vector_base_nxt;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    // Determine active vector address
    assign o_vector_addr_lo = r_vector_base;
    assign o_vector_addr_hi = r_vector_base + A'(16'd1);

    // PC from vector (little-endian: low byte is low address, high byte is high address)
    assign o_pc_from_vector = {i_vector_hi, i_vector_lo};

    // State machine
    always_comb begin : VECTOR_STATE_MACHINE
        c_vec_state_nxt  = r_vec_state;
        c_vector_base_nxt = r_vector_base;

        case (r_vec_state)
            S_VECTOR: begin
                if (i_vector_fetch_done)
                    c_vec_state_nxt = S_VECTOR_DONE;
            end

            S_VECTOR_DONE: begin
                // Transition to normal mode and check for pending interrupts
                c_vec_state_nxt = S_NORMAL;
            end

            S_NORMAL: begin
                // In normal mode, check for interrupt vectors
                if (i_nmi_pending) begin
                    c_vec_state_nxt = S_VECTOR;
                    c_vector_base_nxt = VECTOR_NMI;
                end
                else if (i_irq_pending) begin
                    c_vec_state_nxt = S_VECTOR;
                    c_vector_base_nxt = VECTOR_IRQ;
                end
            end

            default: begin
                c_vec_state_nxt = S_NORMAL;
            end
        endcase
    end : VECTOR_STATE_MACHINE

    // Output status signals
    assign o_in_reset       = (r_vec_state == S_VECTOR) && (r_vector_base == VECTOR_RESET);
    assign o_in_irq_vector  = (r_vec_state == S_VECTOR) && (r_vector_base == VECTOR_IRQ);
    assign o_in_nmi_vector  = (r_vec_state == S_VECTOR) && (r_vector_base == VECTOR_NMI);
    assign o_vector_valid   = (r_vec_state == S_VECTOR_DONE);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : VECTOR_STATE_REG
        if (!i_rst_n) begin
            r_vec_state   <= S_NORMAL;         // Start executing directly after reset
            r_vector_base <= VECTOR_RESET;     // Preserve reset base for debug/compat
        end
        else begin
            r_vec_state   <= c_vec_state_nxt;
            r_vector_base <= c_vector_base_nxt;
        end
    end : VECTOR_STATE_REG

endmodule : mos_6502_vector_sequencer
`default_nettype wire
