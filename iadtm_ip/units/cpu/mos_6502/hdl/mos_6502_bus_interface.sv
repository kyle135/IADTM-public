//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_bus_interface.sv
//  Module:      mos_6502_bus_interface
//  Description:
//      External bus pin mapping and address/data mux for the MOS 6502.
//      Computes the effective bus address and write data for every control
//      state (stack, vector, indirect-pointer, and effective-address phases)
//      and drives the external address, data, and R/W pins.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_bus_interface
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address width in bits
    parameter integer D = 8                     // Data width in bits
)  (//------------------------------------------//---------------------------------------
    // Control FSM state                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [4:0]   i_ctrl_state,          // Control FSM state
    input  wire          i_reset_vector_active, // Use reset vector addresses in vector states
    input  wire          i_nmi_vector_active,   // Use NMI vector addresses
    input  wire          i_hardware_interrupt,  // Push status with B clear
    //------------------------------------------//---------------------------------------
    // Instruction decode flags                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_is_pha,              // PHA instruction
    input  wire          i_is_php,              // PHP instruction
    input  wire          i_is_pla,              // PLA instruction
    input  wire          i_is_plp,              // PLP instruction
    input  wire          i_dec_is_stx,          // STX instruction
    input  wire          i_dec_is_sty,          // STY instruction
    input  wire          i_izx_mode,            // Indexed-indirect (IZX) mode
    //------------------------------------------//---------------------------------------
    // Register values                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_reg_a,              // Accumulator
    input  wire  [D-1:0] i_reg_x,              // X register
    input  wire  [D-1:0] i_reg_y,              // Y register
    input  wire  [D-1:0] i_reg_sp,             // Stack pointer
    input  wire  [D-1:0] i_reg_p,              // Processor status
    //------------------------------------------//---------------------------------------
    // Operand and indirect latches             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_op_lo,              // Latched operand low byte
    input  wire  [D-1:0] i_op_hi,              // Latched operand high byte
    input  wire  [A-1:0] i_eff_addr_preliminary,// Indexed address before carry correction
    input  wire  [A-1:0] i_eff_addr_final,     // Indexed effective address
    input  wire  [A-1:0] i_pc_stack_base,      // PC value for stack push (JSR/BRK)
    input  wire  [D-1:0] i_rmw_q,              // Latched RMW ALU result
    input  wire  [D-1:0] i_rmw_rdata,          // Byte the RMW read (for the dummy write)
    //------------------------------------------//---------------------------------------
    // Memory control strobes                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_mem_read,            // Memory read strobe
    input  wire          i_mem_write,           // Memory write strobe
    //------------------------------------------//---------------------------------------
    // External data bus                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_read_data,           // Data returned from memory
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [A-1:0] o_addr,                // External address bus
    output logic [D-1:0] o_write_data,          // External write-data bus
    output logic         o_rd_wr_n,             // 1=read/idle, 0=write
    output logic [D-1:0] o_data_to_cpu          // Data forwarded to CPU datapath
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic w_mem_read_unused;

    //-----------------------------------------------------------------------------------
    // Bus address mux
    //-----------------------------------------------------------------------------------
    always_comb begin : BUS_ADDR_MUX
        // Default: use indexed effective address
        o_addr = i_eff_addr_final;

        if (i_ctrl_state == 5'd3)
            o_addr = {8'h00, i_op_lo};
        else if (((i_ctrl_state == 5'd5) && !i_izx_mode) || (i_ctrl_state == 5'd30))
            o_addr = i_eff_addr_preliminary;
        else if ((i_ctrl_state == 5'd5) && i_izx_mode)
            o_addr = {8'h00, i_op_lo};

        // Stack push: PHA/PHP in execute state
        if ((i_ctrl_state == 5'd5) && (i_is_pha || i_is_php))
            o_addr = {8'h01, i_reg_sp};
        // Stack pop: PLA/PLP in execute state (pre-increment SP)
        else if ((i_ctrl_state == 5'd5) && (i_is_pla || i_is_plp))
            o_addr = {8'h01, (i_reg_sp + D'(8'd1))};
        // JSR push hi / BRK push hi
        else if (i_ctrl_state == 5'd7  || i_ctrl_state == 5'd8  ||
                 i_ctrl_state == 5'd13 || i_ctrl_state == 5'd14 ||
                 i_ctrl_state == 5'd15)
            o_addr = {8'h01, i_reg_sp};
        // RTS/PLA/PLP: dummy read of the stack at S before the pull
        else if (i_ctrl_state == 5'd31)
            o_addr = {8'h01, i_reg_sp};
        // RTS/RTI pop
        else if (i_ctrl_state == 5'd10 || i_ctrl_state == 5'd11 ||
                 i_ctrl_state == 5'd19 || i_ctrl_state == 5'd20 ||
                 i_ctrl_state == 5'd21)
            o_addr = {8'h01, (i_reg_sp + D'(8'd1))};
        // BRK/IRQ vector low
        else if (i_ctrl_state == 5'd16)
            o_addr = i_reset_vector_active ? A'(16'hFFFC) :
                     (i_nmi_vector_active ? A'(16'hFFFA) : A'(16'hFFFE));
        // Vector low byte: reset uses FFFC, BRK/IRQ uses FFFE.
        // BRK/IRQ vector high
        else if (i_ctrl_state == 5'd17)
            o_addr = i_reset_vector_active ? A'(16'hFFFD) :
                     (i_nmi_vector_active ? A'(16'hFFFB) : A'(16'hFFFF));
        // Vector high byte: reset uses FFFD, BRK/IRQ uses FFFF.
        // JMP indirect: pointer low byte
        else if (i_ctrl_state == 5'd25)
            o_addr = {i_op_hi, i_op_lo};
        // JMP indirect: pointer high byte
        else if (i_ctrl_state == 5'd26)
            o_addr = {i_op_hi, (i_op_lo + D'(8'd1))};
        // IZX/IZY: read zero-page pointer low
        else if (i_ctrl_state == 5'd28)
            o_addr = i_izx_mode ? {8'h00, (i_op_lo + i_reg_x)}
                                : {8'h00, i_op_lo};
        // IZX/IZY: read zero-page pointer high
        else if (i_ctrl_state == 5'd29)
            o_addr = i_izx_mode ? {8'h00, (i_op_lo + i_reg_x + D'(8'd1))}
                                : {8'h00, (i_op_lo + D'(8'd1))};
    end : BUS_ADDR_MUX

    //-----------------------------------------------------------------------------------
    // Bus write-data mux
    //-----------------------------------------------------------------------------------
    always_comb begin : BUS_WDATA_MUX
        // Default: write accumulator
        o_write_data = i_reg_a;

        if ((i_ctrl_state == 5'd5) && i_is_php)
            o_write_data = i_reg_p | 8'h30;        // PHP: push P with B/U bits set
        else if ((i_ctrl_state == 5'd5) && i_is_pha)
            o_write_data = i_reg_a;                // PHA: push A
        else if (((i_ctrl_state == 5'd5) || (i_ctrl_state == 5'd6)) && i_dec_is_stx)
            o_write_data = i_reg_x;                // STX: write X
        else if (((i_ctrl_state == 5'd5) || (i_ctrl_state == 5'd6)) && i_dec_is_sty)
            o_write_data = i_reg_y;                // STY: write Y
        else if (i_ctrl_state == 5'd7 || i_ctrl_state == 5'd13)
            o_write_data = i_pc_stack_base[15:8];  // Push PC high
        else if (i_ctrl_state == 5'd8 || i_ctrl_state == 5'd14)
            o_write_data = i_pc_stack_base[7:0];   // Push PC low
        else if (i_ctrl_state == 5'd15)
            o_write_data = i_hardware_interrupt ? ((i_reg_p | 8'h20) & 8'hEF)
                                                : (i_reg_p | 8'h30);
        else if (i_ctrl_state == 5'd23)
            o_write_data = i_rmw_rdata;             // RMW dummy write: the byte it read
        else if (i_ctrl_state == 5'd24)
            o_write_data = i_rmw_q;                // RMW write-back
    end : BUS_WDATA_MUX

    //-----------------------------------------------------------------------------------
    // R/W pin and data-to-CPU
    //-----------------------------------------------------------------------------------
    assign w_mem_read_unused = i_mem_read;
    assign o_rd_wr_n         = ~i_mem_write;
    assign o_data_to_cpu     = i_read_data;

endmodule : mos_6502_bus_interface
`default_nettype wire
