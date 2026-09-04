//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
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

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : IRQ_NMI_TRACK
        if (!i_rst_n) begin                              // On reset
            o_irq_pending <= 1'b0;                      // Clear IRQ pending flag on reset
            o_nmi_pending <= 1'b0;                      // Clear NMI pending flag on reset
            r_nmi_q       <= 1'b1;                      // Initialize NMI tracking flip-flop 
        end
        else begin
            o_irq_pending <= (~i_irq_n) && i_irq_enable;// IRQ is pending if i_irq_n is low and interrupts are enabled
            if (r_nmi_q && (~i_nmi_n))
                o_nmi_pending <= 1'b1;
            else if (i_accept)
                o_nmi_pending <= 1'b0;
            r_nmi_q       <= i_nmi_n;                   // Update NMI tracking flip-flop with current NMI level for next cycle's edge detection
        end
    end : IRQ_NMI_TRACK

endmodule : mos_6502_interrupt_unit
`default_nettype wire
