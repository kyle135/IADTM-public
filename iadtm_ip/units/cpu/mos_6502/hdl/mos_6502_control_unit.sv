//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502_control_unit.sv
//  Module:      mos_6502_control_unit
//  Description:
//      Microcycle and control-state machine for the MOS 6502 skeleton. This
//      version drives fetch/decode/execute sequencing for a minimal opcode set.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_control_unit
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic       i_clk,                   // System clock
    input  logic       i_rstn,                  // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  logic       i_m2,                    // 6502 phase-two gate
    input  logic       i_ir_valid,              // Instruction register valid
    input  logic       i_irq_pending,           // IRQ pending qualifier
    input  logic       i_nmi_pending,           // NMI pending qualifier
    input  logic [7:0] i_opcode,                // Current instruction opcode
    input  logic       i_is_branch,             // Branch-class instruction
    input  logic       i_is_jump,               // Jump-class instruction
    input  logic       i_is_store,              // Store-class instruction
    input  logic       i_is_rmw,               // Read-modify-write class instruction
    input  logic [3:0] i_dec_alu_op,            // Decoder-selected ALU opcode
    input  logic [2:0] i_addr_mode,             // Decoder-selected address mode
    input  logic [2:0] i_reg_dest,              // Destination register from decoder
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic       o_pc_inc,                // Program counter increment
    output logic       o_pc_load,               // Program counter load
    output logic       o_ir_load,               // Instruction register load
    output logic       o_mem_read,              // Memory read strobe
    output logic       o_mem_write,             // Memory write strobe
    output logic       o_we_a,                  // Register A write enable
    output logic       o_we_x,                  // Register X write enable
    output logic       o_we_y,                  // Register Y write enable
    output logic       o_we_sp,                 // Register SP write enable
    output logic       o_we_p,                  // Register P write enable
    output logic       o_op_lo_load,            // Operand low-byte latch enable
    output logic       o_op_hi_load,            // Operand high-byte latch enable
    output logic [3:0] o_alu_op,                // ALU opcode to datapath
    output logic [2:0] o_addr_mode,             // Address mode to address unit
    output logic [4:0] o_state                  // Current control state
);

    localparam logic [2:0] AM_IMPLIED   = 3'd0;
    localparam logic [2:0] AM_IMMEDIATE = 3'd1;

    localparam logic [2:0] REG_A    = 3'd0;
    localparam logic [2:0] REG_X    = 3'd1;
    localparam logic [2:0] REG_Y    = 3'd2;
    localparam logic [2:0] REG_SP   = 3'd3;
    localparam logic [2:0] REG_NONE = 3'd7;
    localparam logic [2:0] AM_ZP        = 3'd2;
    localparam logic [2:0] AM_ZPX       = 3'd3;
    localparam logic [2:0] AM_ZPY       = 3'd4;
    localparam logic [2:0] AM_IZX       = 3'd5;
    localparam logic [2:0] AM_IZY       = 3'd6;
    localparam logic [2:0] AM_ABSOLUTE  = 3'd7;

    typedef enum logic [4:0] {
        S_RESET       = 5'd0,
        S_FETCH       = 5'd1,
        S_DECODE      = 5'd2,
        S_OP_LO       = 5'd3,
        S_OP_HI       = 5'd4,
        S_EXECUTE_0   = 5'd5,
        S_WRITEBACK   = 5'd6,
        S_JSR_PUSH_HI = 5'd7,
        S_JSR_PUSH_LO = 5'd8,
        S_JSR_LOAD    = 5'd9,
        S_RTS_POP_LO  = 5'd10,
        S_RTS_POP_HI  = 5'd11,
        S_RTS_LOAD    = 5'd12,
        S_BRK_PUSH_HI = 5'd13,
        S_BRK_PUSH_LO = 5'd14,
        S_BRK_PUSH_P  = 5'd15,
        S_BRK_VEC_LO  = 5'd16,
        S_BRK_VEC_HI  = 5'd17,
        S_BRK_LOAD    = 5'd18,
        S_RTI_POP_P   = 5'd19,
        S_RTI_POP_LO  = 5'd20,
        S_RTI_POP_HI  = 5'd21,
        S_RTI_LOAD    = 5'd22,
        S_RMW_EXECUTE = 5'd23,   // RMW: ALU op on bus data
        S_RMW_WRITE   = 5'd24    // RMW: write result back to memory
    } state_t;

    state_t r_state;
    state_t c_state_nxt;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : STATE_REG
        if (!i_rstn)
            r_state <= S_RESET;
        else
            r_state <= c_state_nxt;
    end : STATE_REG

    assign o_state = r_state;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always @* begin : NEXT_STATE_DECODE
        c_state_nxt = r_state;

        case (r_state)
            S_RESET: begin
                c_state_nxt = S_FETCH;
            end

            S_FETCH: begin
                if (i_m2)
                    c_state_nxt = S_DECODE;
            end

            S_DECODE: begin
                case (i_addr_mode)
                    AM_IMPLIED: begin
                        c_state_nxt = S_EXECUTE_0;
                    end

                    AM_IMMEDIATE,
                    AM_ZP,
                    AM_ZPX,
                    AM_ZPY,
                    AM_IZX,
                    AM_IZY: begin
                        c_state_nxt = S_OP_LO;
                    end

                    AM_ABSOLUTE: begin
                        c_state_nxt = S_OP_LO;
                    end

                    default: begin
                        c_state_nxt = S_EXECUTE_0;
                    end
                endcase
            end

            S_OP_LO: begin
                if (i_addr_mode == AM_ABSOLUTE)
                    c_state_nxt = S_OP_HI;
                else
                    c_state_nxt = S_EXECUTE_0;
            end

            S_OP_HI: begin
                c_state_nxt = S_EXECUTE_0;
            end

            S_EXECUTE_0: begin
                if (i_opcode == 8'h20) begin
                    c_state_nxt = S_JSR_PUSH_HI;
                end else if (i_opcode == 8'h60) begin
                    c_state_nxt = S_RTS_POP_LO;
                end else if (i_opcode == 8'h00) begin
                    c_state_nxt = S_BRK_PUSH_HI;
                end else if (i_opcode == 8'h40) begin
                    c_state_nxt = S_RTI_POP_P;
                end else if (i_is_store || ((i_addr_mode == AM_IMMEDIATE) && !i_is_branch)
                             || (i_addr_mode == AM_IMPLIED))
                    c_state_nxt = S_FETCH;
                else if (i_is_rmw)
                    c_state_nxt = S_RMW_EXECUTE;
                else
                    c_state_nxt = S_WRITEBACK;
            end

            S_WRITEBACK: begin
                c_state_nxt = S_FETCH;
            end

            S_JSR_PUSH_HI: begin
                c_state_nxt = S_JSR_PUSH_LO;
            end

            S_JSR_PUSH_LO: begin
                c_state_nxt = S_JSR_LOAD;
            end

            S_JSR_LOAD: begin
                c_state_nxt = S_FETCH;
            end

            S_RTS_POP_LO: begin
                c_state_nxt = S_RTS_POP_HI;
            end

            S_RTS_POP_HI: begin
                c_state_nxt = S_RTS_LOAD;
            end

            S_RTS_LOAD: begin
                c_state_nxt = S_FETCH;
            end

            S_BRK_PUSH_HI: begin
                c_state_nxt = S_BRK_PUSH_LO;
            end

            S_BRK_PUSH_LO: begin
                c_state_nxt = S_BRK_PUSH_P;
            end

            S_BRK_PUSH_P: begin
                c_state_nxt = S_BRK_VEC_LO;
            end

            S_BRK_VEC_LO: begin
                c_state_nxt = S_BRK_VEC_HI;
            end

            S_BRK_VEC_HI: begin
                c_state_nxt = S_BRK_LOAD;
            end

            S_BRK_LOAD: begin
                c_state_nxt = S_FETCH;
            end

            S_RTI_POP_P: begin
                c_state_nxt = S_RTI_POP_LO;
            end

            S_RTI_POP_LO: begin
                c_state_nxt = S_RTI_POP_HI;
            end

            S_RTI_POP_HI: begin
                c_state_nxt = S_RTI_LOAD;
            end

            S_RTI_LOAD: begin
                c_state_nxt = S_FETCH;
            end

            S_RMW_EXECUTE: begin
                c_state_nxt = S_RMW_WRITE;
            end

            S_RMW_WRITE: begin
                c_state_nxt = S_FETCH;
            end

            default: begin
                c_state_nxt = S_FETCH;
            end
        endcase
    end : NEXT_STATE_DECODE

    always @* begin : OUTPUT_DECODE
        o_pc_inc    = 1'b0;
        o_pc_load   = 1'b0;
        o_ir_load   = 1'b0;
        o_mem_read  = 1'b0;
        o_mem_write = 1'b0;
        o_we_a      = 1'b0;
        o_we_x      = 1'b0;
        o_we_y      = 1'b0;
        o_we_sp     = 1'b0;
        o_we_p      = 1'b0;
        o_op_lo_load = 1'b0;
        o_op_hi_load = 1'b0;
        o_alu_op    = i_dec_alu_op;
        o_addr_mode = i_addr_mode;

        case (r_state)
            S_FETCH: begin
                o_addr_mode = AM_IMPLIED;
                o_mem_read  = i_m2;
                o_ir_load   = i_m2;
                o_pc_inc    = i_m2;
            end

            S_OP_LO: begin
                o_addr_mode  = AM_IMPLIED;
                o_mem_read   = i_m2;
                o_pc_inc     = i_m2;
                o_op_lo_load = i_m2;
            end

            S_OP_HI: begin
                o_addr_mode  = AM_IMPLIED;
                o_mem_read   = i_m2;
                o_pc_inc     = i_m2;
                o_op_hi_load = i_m2;
            end

            S_EXECUTE_0: begin
                if (i_opcode == 8'h20) begin
                    c_state_nxt = S_JSR_PUSH_HI;
                end else if (i_opcode == 8'h60) begin
                    c_state_nxt = S_RTS_POP_LO;
                end else if (i_opcode == 8'h00) begin
                    c_state_nxt = S_BRK_PUSH_HI;
                end else if (i_opcode == 8'h40) begin
                    c_state_nxt = S_RTI_POP_P;
                end else if (i_opcode == 8'h4C) begin
                    o_pc_load   = 1'b1;
                end else if ((i_opcode == 8'h48) || (i_opcode == 8'h08)) begin
                    // PHA / PHP — push A or P to stack
                    o_mem_write = i_m2;
                    o_we_sp     = i_m2;
                end else if ((i_opcode == 8'h68) || (i_opcode == 8'h28)) begin
                    // PLA / PLP — pull from stack into A or P
                    o_mem_read  = i_m2;
                    o_we_a      = i_m2 && (i_opcode == 8'h68);
                    o_we_p      = i_m2;
                    o_we_sp     = i_m2;
                end else if (i_is_store) begin
                    o_mem_write = i_m2;
                end else if ((i_opcode == 8'h18) || (i_opcode == 8'h38) || (i_opcode == 8'h58) ||
                             (i_opcode == 8'h78) || (i_opcode == 8'hB8) || (i_opcode == 8'hD8) ||
                             (i_opcode == 8'hF8)) begin
                    // CLC/SEC/CLI/SEI/CLV/CLD/SED — status-only writes
                    o_we_p = 1'b1;
                end else if ((i_opcode == 8'hAA) || (i_opcode == 8'hA8)) begin
                    // TAX / TAY — copy A into X or Y, update flags
                    o_we_x  = (i_opcode == 8'hAA);
                    o_we_y  = (i_opcode == 8'hA8);
                    o_we_p  = 1'b1;
                end else if ((i_opcode == 8'h8A) || (i_opcode == 8'h98)) begin
                    // TXA / TYA — copy X or Y into A, update flags
                    o_we_a  = 1'b1;
                    o_we_p  = 1'b1;
                end else if (i_opcode == 8'hBA) begin
                    // TSX — copy SP into X, update flags
                    o_we_x  = 1'b1;
                    o_we_p  = 1'b1;
                end else if (i_opcode == 8'h9A) begin
                    // TXS — copy X into SP, no flags
                    o_we_sp = 1'b1;
                end else if ((i_opcode == 8'hE8) || (i_opcode == 8'hC8) ||
                             (i_opcode == 8'hCA) || (i_opcode == 8'h88)) begin
                    // INX / INY / DEX / DEY — inc/dec X or Y, update flags
                    o_we_x  = (i_opcode == 8'hE8) || (i_opcode == 8'hCA);
                    o_we_y  = (i_opcode == 8'hC8) || (i_opcode == 8'h88);
                    o_we_p  = 1'b1;
                end else if ((i_opcode == 8'h0A) || (i_opcode == 8'h4A) ||
                             (i_opcode == 8'h2A) || (i_opcode == 8'h6A)) begin
                    // ASL A / LSR A / ROL A / ROR A — accumulator shift/rotate
                    o_we_a  = 1'b1;
                    o_we_p  = 1'b1;
                end else if (i_addr_mode == AM_IMMEDIATE) begin
                    // CMP/CPX/CPY (alu_op 4'h7) update flags only; all other
                    // immediate ops write their destination register.
                    o_we_a = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_A);
                    o_we_x = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_X);
                    o_we_y = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_Y);
                    o_we_p = 1'b1;
                end else begin
                    o_mem_read = i_m2;
                end
            end

            S_WRITEBACK: begin
                if (i_is_branch) begin
                    o_pc_load = i_ir_valid;
                end else begin
                    // Memory-read result writeback
                    o_we_a  = (i_reg_dest == REG_A);
                    o_we_x  = (i_reg_dest == REG_X);
                    o_we_y  = (i_reg_dest == REG_Y);
                    o_we_p  = 1'b1;
                end
            end

            S_JSR_PUSH_HI: begin
                o_mem_write = i_m2;
                o_we_sp     = i_m2;
            end

            S_JSR_PUSH_LO: begin
                o_mem_write = i_m2;
                o_we_sp     = i_m2;
            end

            S_JSR_LOAD: begin
                o_pc_load = 1'b1;
            end

            S_RTS_POP_LO: begin
                o_mem_read   = i_m2;
                o_we_sp      = i_m2;
                o_op_lo_load = i_m2;
            end

            S_RTS_POP_HI: begin
                o_mem_read   = i_m2;
                o_we_sp      = i_m2;
                o_op_hi_load = i_m2;
            end

            S_RTS_LOAD: begin
                o_pc_load = 1'b1;
            end

            S_BRK_PUSH_HI: begin
                o_mem_write = i_m2;
                o_we_sp     = i_m2;
            end

            S_BRK_PUSH_LO: begin
                o_mem_write = i_m2;
                o_we_sp     = i_m2;
            end

            S_BRK_PUSH_P: begin
                o_mem_write = i_m2;
                o_we_sp     = i_m2;
            end

            S_BRK_VEC_LO: begin
                o_mem_read   = i_m2;
                o_op_lo_load = i_m2;
            end

            S_BRK_VEC_HI: begin
                o_mem_read   = i_m2;
                o_op_hi_load = i_m2;
            end

            S_BRK_LOAD: begin
                o_pc_load = 1'b1;
            end

            S_RTI_POP_P: begin
                o_mem_read = i_m2;
                o_we_sp    = i_m2;
                o_we_p     = i_m2;
            end

            S_RTI_POP_LO: begin
                o_mem_read   = i_m2;
                o_we_sp      = i_m2;
                o_op_lo_load = i_m2;
            end

            S_RTI_POP_HI: begin
                o_mem_read   = i_m2;
                o_we_sp      = i_m2;
                o_op_hi_load = i_m2;
            end

            S_RTI_LOAD: begin
                o_pc_load = 1'b1;
            end

            S_RMW_EXECUTE: begin
                o_mem_read = i_m2;
                o_we_p = 1'b1;
            end

            S_RMW_WRITE: begin
                o_mem_write = i_m2;
            end

            default: begin
            end
        endcase

        // Interrupt path is reserved for future sequencing.
        if (i_irq_pending || i_nmi_pending) begin
            o_pc_inc  = 1'b0;
            o_ir_load = 1'b0;
        end
    end : OUTPUT_DECODE

endmodule : mos_6502_control_unit
`default_nettype wire
