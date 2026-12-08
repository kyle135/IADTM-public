//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_status_register.sv
//  Module:      mot_68000_status_register
//  Description:
//      Motorola 68000 status register: the system byte (T=trace, S=supervisor,
//      I2-I0=interrupt priority mask) and the condition-code register CCR
//      (X/N/Z/V/C). Reserved bits (14, 12, 11, 7-5) always read as 0. A whole-SR
//      write serves the privileged instructions (MOVE to SR, ANDI/ORI/EORI to SR,
//      RTE, exception entry); a CCR-only write serves the unprivileged CCR forms.
//      Reset enters supervisor mode with tracing off and interrupts masked
//      (T=0, S=1, I2-I0=7) and clears the CCR.
//
//  Date:        2026-08-29
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_status_register
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 16                    // Status-register width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low synchronous reset
    input  wire          i_ce,                   // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Write ports                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_wr_sr,               // Load whole SR (privileged)
    input  wire  [D-1:0] i_sr_wdat,             // Whole-SR load value
    input  wire          i_wr_ccr,              // Load CCR byte only (unprivileged)
    input  wire  [  7:0] i_ccr_wdat,            // CCR-byte load value
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_sr,                  // Full SR (reserved bits forced 0)
    output logic         o_t,                   // Trace bit
    output logic         o_s,                   // Supervisor bit
    output logic [  2:0] o_ipl_mask,             // Interrupt priority mask I2-I0
    output logic         o_x,                   // Extend flag
    output logic         o_n,                   // Negative flag
    output logic         o_z,                   // Zero flag
    output logic         o_v,                   // Overflow flag
    output logic         o_c,                   // Carry flag
    output logic [  7:0] o_ccr                   // CCR byte (X/N/Z/V/C plus zeroed reserved bits)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [D-1:0] RESET_SR = 16'h2700; // T=0, S=1, I2-I0=7, CCR=0
    localparam logic [D-1:0] SR_MASK  = 16'hA71F; // Valid bits: 15,13,10-8,4-0
    localparam logic [  7:0] CCR_MASK = 8'h1F;    // Valid bits: 4-0

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : SR_REG
        if (!i_rst_n) begin
            o_sr <= RESET_SR;
        end
        else if (i_ce) begin
            if      (i_wr_sr ) o_sr        <= i_sr_wdat & SR_MASK;
            else if (i_wr_ccr) o_sr[7:0]   <= i_ccr_wdat & CCR_MASK;
        end
    end : SR_REG

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_t         = o_sr[15];
    assign o_s         = o_sr[13];
    assign o_ipl_mask  = o_sr[10:8];
    assign o_x         = o_sr[4];
    assign o_n         = o_sr[3];
    assign o_z         = o_sr[2];
    assign o_v         = o_sr[1];
    assign o_c         = o_sr[0];
    assign o_ccr       = o_sr[7:0];

endmodule : mot_68000_status_register
`default_nettype wire
