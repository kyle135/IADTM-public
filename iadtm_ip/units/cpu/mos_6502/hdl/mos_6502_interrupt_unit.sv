//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_interrupt_unit.sv
//  Module:      mos_6502_interrupt_unit
//  Description:
//      IRQ and NMI pending detector for the MOS 6502 skeleton. IRQ is level-
//      sensitive and masked by interrupt-enable state. NMI is edge-detected.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_interrupt_unit
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  i_clk,                         // System clock
    input  wire  i_rst_n,                        // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Interrupt inputs                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  i_irq_n,                       // Active-low IRQ input
    input  wire  i_nmi_n,                       // Active-low NMI input
    input  wire  i_irq_enable,                  // IRQ mask control
    input  wire  i_accept,                      // Interrupt accepted at instruction boundary
    input  wire  i_stall,                       // Core held by RDY (DMA, wait states)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic o_irq_pending,                 // Latched IRQ pending
    output logic o_nmi_pending                  // Latched NMI edge pending
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic r_nmi_q;                      // Previous-cycle NMI level for edge detect
    logic r_irq_q;                      // IRQ line and I flag as of the previous cycle
    logic r_nmi_edge;                   // NMI edge seen, not yet visible to the poll

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : IRQ_NMI_TRACK
        if (!i_rst_n) begin                              // On reset
            o_irq_pending <= 1'b0;                      // Clear IRQ pending flag on reset
            r_irq_q       <= 1'b0;
            r_nmi_edge    <= 1'b0;
            o_nmi_pending <= 1'b0;                      // Clear NMI pending flag on reset
            r_nmi_q       <= 1'b1;                      // Initialize NMI tracking flip-flop 
        end
        else begin
            // The 6502 polls IRQ at the end of an instruction's second-to-last
            // cycle, so an IRQ that first asserts in the last cycle waits for the
            // next instruction. The control unit tests o_irq_pending in the cycle
            // after the last one, so it carries the line (and the I flag) from two
            // cycles back. One i_clk is one CPU cycle: every board ties M2 high.
            // While RDY holds the core (sprite or DMC DMA) it does not poll: the
            // instruction after the DMA still acts on the poll made before it
            // (cpu_interrupts_v2/4-irq_and_dma), so the pipeline holds.
            if (!i_stall) begin
                r_irq_q       <= (~i_irq_n) && i_irq_enable;
                o_irq_pending <= r_irq_q;
            end
            // NMI is polled at the same point as IRQ: an edge detected in an
            // instruction's last cycle is serviced after the next instruction.
            // r_nmi_edge holds the edge for one cycle before o_nmi_pending shows it.
            // (a one-cycle pulse, held through a RDY stall; an accept in that
            // cycle must not drop it)
            r_nmi_edge <= (r_nmi_q && (~i_nmi_n)) || (i_stall && r_nmi_edge);
            if (r_nmi_edge && !i_stall)
                o_nmi_pending <= 1'b1;
            else if (i_accept)
                o_nmi_pending <= 1'b0;
            r_nmi_q       <= i_nmi_n;                   // Update NMI tracking flip-flop with current NMI level for next cycle's edge detection
        end
    end : IRQ_NMI_TRACK

endmodule : mos_6502_interrupt_unit
`default_nettype wire
