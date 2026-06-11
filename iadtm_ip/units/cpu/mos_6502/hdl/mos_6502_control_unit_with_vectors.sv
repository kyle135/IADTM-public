//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_control_unit_with_vectors.sv
//  Module:      mos_6502_control_unit_with_vectors
//  Description:
//      6502 control unit extended with vector and reset sequencing. Handles
//      reset vector fetch, interrupt/NMI vector fetch, and proper state transitions
//      for system initialization and interrupt entry.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_control_unit_with_vectors
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address bus width
    parameter integer D = 8                     // Data bus width
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rstn,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_m2,                  // 6502 phase-two gate
    input  wire          i_ir_valid,            // Instruction register valid
    input  wire          i_irq_pending,         // IRQ pending qualifier
    input  wire          i_nmi_pending,         // NMI pending qualifier
    input  wire  [3:0]   i_instr_class,         // Instruction class from decoder
    input  wire  [2:0]   i_addr_mode,           // Addressing mode from decoder
    input  wire  [2:0]   i_reg_dest,            // Destination register
    input  wire          i_is_write,            // Memory write cycle needed
    input  wire          i_is_rmw,              // Read-modify-write cycle needed
    input  wire  [3:0]   i_alu_op,              // ALU operation from decoder
    input  wire          i_is_branch,           // Branch instruction detected
    input  wire          i_branch_taken,        // Branch condition true
    input  wire  [A-1:0] i_branch_target,       // Branch target PC
    input  wire          i_is_jump,             // Jump instruction detected
    input  wire          i_is_indirect_jump,    // JMP ($xxxx) instruction
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_pc_inc,              // Program counter increment
    output logic         o_pc_load,             // Program counter load with address
    output logic         o_pc_load_vector,      // Load PC from vector (vs. normal)
    output logic         o_ir_load,             // Instruction register load
    output logic         o_mem_read,            // Memory read strobe
    output logic         o_mem_write,           // Memory write strobe
    output logic         o_we_a,                // Register A write enable
    output logic         o_we_x,                // Register X write enable
    output logic         o_we_y,                // Register Y write enable
    output logic         o_we_sp,               // Register SP write enable
    output logic         o_we_p,                // Register P write enable
    output logic         o_op_lo_load,          // Operand low-byte latch enable
    output logic         o_op_hi_load,          // Operand high-byte latch enable
    output logic         o_ind_lo_load,         // Indirect target low-byte latch enable
    output logic         o_ind_hi_load,         // Indirect target high-byte latch enable
    output logic         o_indirect_hi_fetch,   // Address bus should read pointer+1
    output logic [3:0]   o_alu_op,              // ALU opcode to datapath
    output logic [7:0]   o_flag_mask,           // Flag write mask (which flags to update)
    output logic         o_in_reset,            // System in reset phase
    output logic         o_in_vector_fetch,     // System fetching interrupt vector
    output logic [A-1:0] o_branch_target        // Branch target for PC load
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Instruction classes
    localparam logic [3:0] CLS_LDA = 4'd0;
    localparam logic [3:0] CLS_LDX = 4'd1;
    localparam logic [3:0] CLS_LDY = 4'd2;
    localparam logic [3:0] CLS_STA = 4'd3;
    localparam logic [3:0] CLS_STX = 4'd4;
    localparam logic [3:0] CLS_STY = 4'd5;
    localparam logic [3:0] CLS_ADC = 4'd6;
    localparam logic [3:0] CLS_SBC = 4'd7;
    localparam logic [3:0] CLS_AND = 4'd8;
    localparam logic [3:0] CLS_ORA = 4'd9;
    localparam logic [3:0] CLS_EOR = 4'd10;
    localparam logic [3:0] CLS_CMP = 4'd11;
    localparam logic [3:0] CLS_BIT = 4'd12;
    localparam logic [3:0] CLS_INC = 4'd13;
    localparam logic [3:0] CLS_DEC = 4'd14;
    localparam logic [3:0] CLS_ASL = 4'd15;

    // Addressing modes
    localparam logic [2:0] AM_IMP = 3'd0;
    localparam logic [2:0] AM_IMM = 3'd1;
    localparam logic [2:0] AM_ZP  = 3'd2;
    localparam logic [2:0] AM_ZPX = 3'd3;
    localparam logic [2:0] AM_ZPY = 3'd4;
    localparam logic [2:0] AM_IZX = 3'd5;
    localparam logic [2:0] AM_IZY = 3'd6;
    localparam logic [2:0] AM_ABS = 3'd7;

    // Register destinations
    localparam logic [2:0] REG_A  = 3'd0;
    localparam logic [2:0] REG_X  = 3'd1;
    localparam logic [2:0] REG_Y  = 3'd2;
    localparam logic [2:0] REG_SP = 3'd3;
    localparam logic [2:0] REG_P  = 3'd4;
    localparam logic [2:0] REG_PC = 3'd5;
    localparam logic [2:0] REG_NONE = 3'd7;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    // FSM States — extended for vector fetch
    typedef enum logic [4:0] {
        S_RESET       = 5'd0,     // Reset state
        S_VECTOR_LO   = 5'd1,     // Fetch vector low byte
        S_VECTOR_HI   = 5'd2,     // Fetch vector high byte
        S_VECTOR_LOAD = 5'd3,     // Load PC from vector
        S_FETCH       = 5'd4,     // Fetch opcode from PC
        S_DECODE      = 5'd5,     // Decode opcode
        S_ADDR_LO     = 5'd6,     // Fetch address low byte
        S_ADDR_HI     = 5'd7,     // Fetch address high byte
        S_ADDR_IDX    = 5'd8,     // Apply index offset
        S_READ        = 5'd9,     // Read data from address
        S_EXECUTE     = 5'd10,    // Execute ALU operation
        S_WRITE       = 5'd11,    // Write result back to memory
        S_IND_LO      = 5'd12,    // Read indirect address low
        S_IND_HI      = 5'd13,    // Read indirect address high
        S_IND_IDX     = 5'd14,    // Apply index to indirect
        S_DONE        = 5'd15     // Instruction complete, return to fetch
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t r_state;                    // FSM current state
    state_t c_state_nxt;                // FSM next state
    logic   c_is_load;                  // Load-class instruction
    logic   c_is_store;                 // Store-class instruction
    logic   c_is_rmw;                   // Read-modify-write instruction
    logic   c_is_implied;               // Implied addressing mode
    logic   c_reset_just_released;      // One-shot reset release strobe

    // One-shot reset release detector
    logic   r_rstn_prev;                // Registered previous i_rstn value

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    // Detect reset release (transition from 0 to 1)
    assign c_reset_just_released = i_rstn && ~r_rstn_prev;

    // Instruction classification
    assign c_is_load   = (i_instr_class == CLS_LDA) ||
                         (i_instr_class == CLS_LDX) ||
                         (i_instr_class == CLS_LDY);

    assign c_is_store  = (i_instr_class == CLS_STA) ||
                         (i_instr_class == CLS_STX) ||
                         (i_instr_class == CLS_STY);

    assign c_is_rmw    = i_is_rmw;
    assign c_is_implied = (i_addr_mode == AM_IMP);

    // FSM state machine
    always_comb begin : NEXT_STATE
        c_state_nxt = r_state;

        case (r_state)
            S_RESET: begin
                if (i_rstn)
                    c_state_nxt = S_FETCH;
            end

            S_VECTOR_LO: begin
                if (i_m2)
                    c_state_nxt = S_VECTOR_HI;
            end

            S_VECTOR_HI: begin
                if (i_m2)
                    c_state_nxt = S_VECTOR_LOAD;
            end

            S_VECTOR_LOAD: begin
                c_state_nxt = S_FETCH;
            end

            S_FETCH: begin
                if (i_m2)
                    c_state_nxt = S_DECODE;
            end

            S_DECODE: begin
                case (i_addr_mode)
                    AM_IMP: begin
                        c_state_nxt = S_EXECUTE;
                    end
                    AM_IMM, AM_ZP: begin
                        c_state_nxt = S_ADDR_LO;
                    end
                    AM_ZPX, AM_ZPY: begin
                        c_state_nxt = S_ADDR_LO;
                    end
                    AM_ABS: begin
                        c_state_nxt = S_ADDR_LO;
                    end
                    AM_IZX, AM_IZY: begin
                        c_state_nxt = S_ADDR_LO;
                    end
                    default: begin
                        c_state_nxt = S_EXECUTE;
                    end
                endcase
            end

            S_ADDR_LO: begin
                case (i_addr_mode)
                    AM_IMM: begin
                        c_state_nxt = S_EXECUTE;
                    end
                    AM_ZP: begin
                        if (c_is_store || c_is_rmw)
                            c_state_nxt = S_EXECUTE;
                        else
                            c_state_nxt = S_READ;
                    end
                    AM_ZPX, AM_ZPY: begin
                        c_state_nxt = S_ADDR_IDX;
                    end
                    AM_ABS: begin
                        c_state_nxt = S_ADDR_HI;
                    end
                    AM_IZX: begin
                        c_state_nxt = S_IND_LO;
                    end
                    AM_IZY: begin
                        c_state_nxt = S_IND_LO;
                    end
                    default: begin
                        c_state_nxt = S_EXECUTE;
                    end
                endcase
            end

            S_ADDR_HI: begin
                if (i_is_jump) begin
                    if (i_is_indirect_jump)
                        c_state_nxt = S_IND_LO;
                    else
                        c_state_nxt = S_DONE;
                end else if (c_is_store || c_is_rmw) begin
                    c_state_nxt = S_EXECUTE;
                end else begin
                    c_state_nxt = S_READ;
                end
            end

            S_ADDR_IDX: begin
                if (c_is_store || c_is_rmw)
                    c_state_nxt = S_EXECUTE;
                else
                    c_state_nxt = S_READ;
            end

            S_READ: begin
                c_state_nxt = S_EXECUTE;
            end

            S_EXECUTE: begin
                if (c_is_rmw)
                    c_state_nxt = S_WRITE;
                else if (c_is_store)
                    c_state_nxt = S_WRITE;
                else
                    c_state_nxt = S_DONE;
            end

            S_WRITE: begin
                c_state_nxt = S_DONE;
            end

            S_IND_LO: begin
                if (i_is_jump && i_is_indirect_jump)
                    c_state_nxt = S_IND_HI;
                else
                    c_state_nxt = S_IND_HI;
            end

            S_IND_HI: begin
                if (i_is_jump && i_is_indirect_jump)
                    c_state_nxt = S_DONE;
                else if (i_addr_mode == AM_IZX)
                    c_state_nxt = S_EXECUTE;
                else
                    c_state_nxt = S_IND_IDX;
            end

            S_IND_IDX: begin
                if (c_is_store || c_is_rmw)
                    c_state_nxt = S_EXECUTE;
                else
                    c_state_nxt = S_READ;
            end

            S_DONE: begin
                // Check for pending interrupts after instruction
                if (i_nmi_pending || i_irq_pending)
                    c_state_nxt = S_VECTOR_LO;
                else
                    c_state_nxt = S_FETCH;
            end

            default: begin
                c_state_nxt = S_FETCH;
            end
        endcase
    end : NEXT_STATE

    // Output decoder
    always_comb begin : OUTPUT_DECODE
        o_pc_inc            = 1'b0;
        o_pc_load           = 1'b0;
        o_pc_load_vector    = 1'b0;
        o_ir_load           = 1'b0;
        o_mem_read          = 1'b0;
        o_mem_write         = 1'b0;
        o_we_a              = 1'b0;
        o_we_x              = 1'b0;
        o_we_y              = 1'b0;
        o_we_sp             = 1'b0;
        o_we_p              = 1'b0;
        o_op_lo_load        = 1'b0;
        o_op_hi_load        = 1'b0;
        o_ind_lo_load       = 1'b0;
        o_ind_hi_load       = 1'b0;
        o_indirect_hi_fetch = 1'b0;
        o_alu_op            = 4'h0;
        o_flag_mask         = 8'h00;
        o_in_reset          = (r_state == S_RESET);
        o_in_vector_fetch   = (r_state == S_VECTOR_LO) || (r_state == S_VECTOR_HI);

        case (r_state)
            S_RESET: begin
                o_in_reset = 1'b1;
            end

            S_VECTOR_LO: begin
                o_mem_read   = 1'b1;
                o_op_lo_load = 1'b1;
            end

            S_VECTOR_HI: begin
                o_mem_read   = 1'b1;
                o_op_hi_load = 1'b1;
            end

            S_VECTOR_LOAD: begin
                o_pc_load        = 1'b1;
                o_pc_load_vector = 1'b1;
            end

            S_FETCH: begin
                if (i_m2) begin
                    o_mem_read = 1'b1;
                    o_ir_load  = 1'b1;
                end
            end

            S_DECODE: begin
                o_mem_read = 1'b1;
            end

            S_ADDR_LO: begin
                o_mem_read   = 1'b1;
                o_op_lo_load = 1'b1;
                o_pc_inc     = 1'b1;
            end

            S_ADDR_HI: begin
                o_mem_read   = 1'b1;
                o_op_hi_load = 1'b1;
                o_pc_inc     = 1'b1;
            end

            S_ADDR_IDX: begin
                // Indexed address computation (combinational in address unit)
            end

            S_READ: begin
                o_mem_read = 1'b1;
            end

            S_EXECUTE: begin
                o_alu_op = i_alu_op;
                
                if (c_is_load || (i_instr_class == CLS_ADC) || (i_instr_class == CLS_SBC) ||
                    (i_instr_class == CLS_AND) || (i_instr_class == CLS_ORA) || (i_instr_class == CLS_EOR)) begin
                    case (i_reg_dest)
                        REG_A: o_we_a = 1'b1;
                        REG_X: o_we_x = 1'b1;
                        REG_Y: o_we_y = 1'b1;
                        default: o_we_a = 1'b1;
                    endcase
                end
                
                // Set flag mask based on instruction class
                // Mask bits: [N, V, -, B, D, I, Z, C] = [7, 6, 5, 4, 3, 2, 1, 0]
                case (i_instr_class)
                    CLS_LDA, CLS_LDX, CLS_LDY, CLS_INC, CLS_DEC:
                        o_flag_mask = 8'h82;    // Update N, Z
                    CLS_ADC, CLS_SBC:
                        o_flag_mask = 8'hC3;    // Update N, V, Z, C
                    CLS_AND, CLS_ORA, CLS_EOR:
                        o_flag_mask = 8'h82;    // Update N, Z
                    CLS_CMP:
                        o_flag_mask = 8'h83;    // Update N, Z, C
                    CLS_BIT:
                        o_flag_mask = 8'hC2;    // Update N, V, Z
                    CLS_ASL:
                        o_flag_mask = 8'h83;    // Update N, Z, C
                    default:
                        o_flag_mask = 8'h00;    // No flags updated
                endcase
                
                if (o_flag_mask != 8'h00)
                    o_we_p = 1'b1;
            end

            S_WRITE: begin
                o_mem_write = 1'b1;
            end

            S_IND_LO: begin
                o_mem_read   = 1'b1;
                if (i_is_jump && i_is_indirect_jump)
                    o_ind_lo_load = 1'b1;
                else
                    o_op_lo_load  = 1'b1;
            end

            S_IND_HI: begin
                o_mem_read   = 1'b1;
                if (i_is_jump && i_is_indirect_jump) begin
                    o_ind_hi_load       = 1'b1;
                    o_indirect_hi_fetch = 1'b1;
                end else begin
                    o_op_hi_load = 1'b1;
                end
            end

            S_DONE: begin
                // Branch: if condition is true, load branch target; otherwise increment PC normally
                if (i_is_branch && i_branch_taken) begin
                    o_pc_load = 1'b1;
                end else if (i_is_jump) begin
                    o_pc_load = 1'b1;
                end else begin
                    o_pc_inc = 1'b1;
                end
            end

            default: begin
            end
        endcase
        
        // Drive branch target output for use in PC mux
        o_branch_target = i_branch_target;
    end : OUTPUT_DECODE

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : STATE_REG
        if (!i_rstn)
            r_state <= S_RESET;
        else
            r_state <= c_state_nxt;
    end : STATE_REG

    always_ff @(posedge i_clk, negedge i_rstn) begin : RESET_DETECTOR
        if (!i_rstn)
            r_rstn_prev <= 1'b0;
        else
            r_rstn_prev <= i_rstn;
    end : RESET_DETECTOR

endmodule : mos_6502_control_unit_with_vectors
`default_nettype wire
