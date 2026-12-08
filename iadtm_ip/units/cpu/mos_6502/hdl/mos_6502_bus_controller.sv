//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_bus_controller.sv
//  Module:      mos_6502_bus_controller
//  Description:
//      Bus protocol controller for the MOS 6502. Manages M2 phase gating, bus
//      timing, wait-state insertion, and external device synchronization. Implements
//      proper two-phase clock (φ1, φ2) coordination and ready signal handling.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_bus_controller
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 8                     // Data bus width
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock (φ2)
    input  wire          i_rst_n,                // Active-low asynchronous reset
    input  wire          i_phi1,                // Phase one clock (φ1)
    input  wire          i_m2_ext,              // External M2 phase gate
    input  wire          i_ir_load,             // Instruction register load (opcode fetch)
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_ready_n,             // External ready signal (active-low)
    input  wire          i_mem_read,            // Memory read strobe
    input  wire          i_mem_write,           // Memory write strobe
    input  wire          i_so_n,                // Set overflow flag input (active-low)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_m2,                  // M2 phase gate (φ2 gated by ready)
    output logic         o_rw_n,                // Read/write control (active-low write)
    output logic         o_sync,                // Sync signal (opcode fetch indicator)
    output logic         o_phi2_stopped,        // Clock stopped (wait-state active)
    output logic         o_so_detected          // Set overflow flag detected
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {
        S_NORMAL      = 2'd0,                   // Normal operation
        S_WAIT_START  = 2'd1,                   // Wait-state initiated
        S_WAIT_ACTIVE = 2'd2                    // In wait-state
    } wait_state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wait_state_t r_wait_state;
    wait_state_t c_wait_state_nxt;
    logic        r_ready_sync;
    logic        r_so_sync;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    // M2 gating: use the external M2 phase gate, qualified by ready and wait state
    assign o_m2 = i_m2_ext && i_ready_n && (r_wait_state == S_NORMAL);

    // Read/write control: write when i_mem_write active, else read
    assign o_rw_n = ~i_mem_write;

    // Sync output: high during opcode fetch cycle (when loading instruction register)
    assign o_sync = i_ir_load;

    // Clock stopped when in wait-state
    assign o_phi2_stopped = (r_wait_state != S_NORMAL);

    // SO level change (unused at the top level: mos_6502_status_register synchronizes
    // SO itself and sets V on its falling edge)
    assign o_so_detected = i_so_n && ~r_so_sync;

    // Wait-state machine
    always_comb begin : WAIT_STATE_FSM
        c_wait_state_nxt = r_wait_state;

        case (r_wait_state)
            S_NORMAL: begin
                // If ready_n goes low (not ready), enter wait
                if (~i_ready_n)
                    c_wait_state_nxt = S_WAIT_START;
            end

            S_WAIT_START: begin
                c_wait_state_nxt = S_WAIT_ACTIVE;
            end

            S_WAIT_ACTIVE: begin
                // Exit wait when ready_n goes high again
                if (i_ready_n)
                    c_wait_state_nxt = S_NORMAL;
            end

            default: begin
                c_wait_state_nxt = S_NORMAL;
            end
        endcase
    end : WAIT_STATE_FSM

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : WAIT_STATE_REG
        if (!i_rst_n)
            r_wait_state <= S_NORMAL;
        else
            r_wait_state <= c_wait_state_nxt;
    end : WAIT_STATE_REG

    // Synchronize external async signals
    always_ff @(posedge i_clk, negedge i_rst_n) begin : READY_SYNC
        if (!i_rst_n) begin
            r_ready_sync <= 1'b1;  // Ready by default
            r_so_sync    <= 1'b1;  // SO inactive
        end
        else begin
            r_ready_sync <= i_ready_n;
            r_so_sync    <= i_so_n;
        end
    end : READY_SYNC

endmodule : mos_6502_bus_controller
`default_nettype wire
