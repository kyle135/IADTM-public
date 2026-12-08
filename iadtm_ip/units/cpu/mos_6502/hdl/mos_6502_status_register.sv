//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_status_register.sv
//  Module:      mos_6502_status_register
//  Description:
//      Processor status register (P) next-value computation and write-enable
//      generation for the MOS 6502. Handles per-bit flag updates from ALU
//      results, flag-control instructions (CLC/SEC/CLV/CLI/SEI/CLD/SED),
//      stack pulls (PLA/PLP/RTI), and the SO (Set Overflow) pin edge.
//
//      SO: i_so_n is asynchronous, so it passes two synchronizing flops; a
//      high-to-low change of the synchronized level sets V (bit 6) and nothing
//      else, two to three clocks after the pin falls. Holding SO low sets V once;
//      a later CLV stays clear until SO goes high and falls again. If the edge
//      lands in a cycle that also writes P, V is set on top of that write.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_status_register
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // SO pin edge detection                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_so_n,                // Active-low SO input
    //------------------------------------------//---------------------------------------
    // Current register state                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_reg_p,              // Current P register value
    //------------------------------------------//---------------------------------------
    // ALU results and flags                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_alu_y,              // ALU result (for N/Z source)
    input  wire          i_alu_z,              // ALU zero flag
    input  wire          i_alu_c,              // ALU carry flag
    input  wire          i_alu_v,              // ALU overflow flag
    //------------------------------------------//---------------------------------------
    // Bus data (for PLA/PLP/RTI)               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_bus_rdata,          // Latched bus read data
    //------------------------------------------//---------------------------------------
    // Instruction decode flags                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]   i_instr_class,        // Decoded instruction class
    input  wire          i_is_pla,             // PLA instruction
    input  wire          i_is_plp,             // PLP instruction
    input  wire          i_is_clc,             // CLC instruction
    input  wire          i_is_sec,             // SEC instruction
    input  wire          i_is_clv,             // CLV instruction
    input  wire          i_is_cli,             // CLI instruction
    input  wire          i_is_sei,             // SEI instruction
    input  wire          i_is_cld,             // CLD instruction
    input  wire          i_is_sed,             // SED instruction
    input  wire          i_is_status_ctl,      // Any flag-control instruction
    //------------------------------------------//---------------------------------------
    // Control unit signals                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [4:0]   i_ctrl_state,         // Control FSM state
    input  wire          i_ctrl_we_p,          // Control unit P write-enable
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_p_next,             // Next P register value
    output logic         o_we_p,               // P write-enable (ctrl or SO edge)
    output logic         o_so_set              // SO edge this cycle: V is being set
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic         r_so_meta;           // SO synchronizer, first stage
    logic         r_so_sync;           // SO synchronizer, second stage
    logic         r_so_prev;           // Synchronized SO, one clock earlier
    logic         w_so_fall;           // SO falling edge detected
    logic [D-1:0] w_flag_source;       // N/V/Z source: bus data on PLA/PLP, ALU result otherwise
    logic [D-1:0] c_p_next;            // Combinational next-P before SO override
    logic         w_unused;            // Sink for unused flag-source bits

    //-----------------------------------------------------------------------------------
    // SO edge detection
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : SO_EDGE
        if (!i_rst_n) begin
            r_so_meta <= 1'b1;
            r_so_sync <= 1'b1;
            r_so_prev <= 1'b1;
        end
        else begin
            r_so_meta <= i_so_n;
            r_so_sync <= r_so_meta;
            r_so_prev <= r_so_sync;
        end
    end : SO_EDGE

    assign w_so_fall = r_so_prev && ~r_so_sync;
    assign o_we_p    = i_ctrl_we_p || w_so_fall;
    assign o_so_set  = w_so_fall;

    //-----------------------------------------------------------------------------------
    // Flag source mux: PLA/PLP load from bus, all others from ALU result
    //-----------------------------------------------------------------------------------
    assign w_flag_source = (i_is_pla || i_is_plp) ? i_bus_rdata : i_alu_y;

    // Sink unread flag-source bits (only [7] and [6] are used) to silence UNUSED lint
    assign w_unused = &{1'b0, w_flag_source[5:0]};

    //-----------------------------------------------------------------------------------
    // P next-value computation
    //-----------------------------------------------------------------------------------
    always_comb begin : P_NEXT_DECODE
        c_p_next = i_reg_p;

        c_p_next[7] = w_flag_source[7];            // N: result bit 7
        c_p_next[5] = 1'b1;                        // bit 5 always 1
        c_p_next[1] = (i_is_pla || i_is_plp) ? (i_bus_rdata == '0) : (w_flag_source == '0); // Z
        c_p_next[6] = i_reg_p[6];                  // V: default unchanged

        case (i_instr_class)
            4'd6, 4'd7: begin
                c_p_next[6] = i_alu_v;             // ADC/SBC: V from ALU overflow
            end
            4'd12: begin
                c_p_next[7] = i_bus_rdata[7];      // BIT: N from operand bit 7
                c_p_next[6] = i_bus_rdata[6];      // BIT: V from operand bit 6
            end
            default: begin
                c_p_next[6] = i_reg_p[6];
            end
        endcase

        case (i_instr_class)
            4'd6, 4'd7, 4'd11, 4'd15: begin
                c_p_next[0] = i_alu_c;             // ADC/SBC/CMP/ASL-class ops: C from ALU
            end
            default: begin
                c_p_next[0] = i_reg_p[0];
            end
        endcase

        if      (i_is_clc) c_p_next[0] = 1'b0;    // CLC
        else if (i_is_sec) c_p_next[0] = 1'b1;    // SEC

        if      (i_is_clv) c_p_next[6] = 1'b0;    // CLV

        if      (i_is_cli) c_p_next[2] = 1'b0;    // CLI
        else if (i_is_sei) c_p_next[2] = 1'b1;    // SEI

        if      (i_is_cld) c_p_next[3] = 1'b0;    // CLD
        else if (i_is_sed) c_p_next[3] = 1'b1;    // SED

        if (i_is_status_ctl) begin
            c_p_next[7] = i_reg_p[7];              // N unchanged on flag-ctrl insns
            c_p_next[1] = i_reg_p[1];              // Z unchanged on flag-ctrl insns
        end

        // RTI (state 19) or PLP: load all bits directly from bus
        if (i_ctrl_state == 5'd19 || i_is_plp)
            c_p_next = i_bus_rdata;

        // BRK entry: preserve current status and force interrupt-disable.
        if (i_ctrl_state == 5'd15) begin
            c_p_next    = i_reg_p;
            c_p_next[5] = 1'b1;
            c_p_next[2] = 1'b1;
        end
    end : P_NEXT_DECODE

    // SO edge: set V (bit 6). Without a control-unit write, P is otherwise unchanged;
    // the instruction's flag decode (c_p_next) applies only when it writes P itself.
    assign o_p_next = !w_so_fall  ? c_p_next
                    : i_ctrl_we_p ? {c_p_next[7], 1'b1, c_p_next[5:0]}
                    :               {i_reg_p[7],  1'b1, i_reg_p[5:0]};

endmodule : mos_6502_status_register
`default_nettype wire
