//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_pkg.sv
//  Module:      z80_pkg
//  Description:
//      Shared Z80 state, execution, and register-select encodings used by the
//      top-level integration shell and helper submodules.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
package z80_pkg;

    //-----------------------------------------------------------------------------------
    //  Type definitions
    //-----------------------------------------------------------------------------------
    typedef logic [3:0] z80_state_t;                    // Expanded to 4 bits for more control states
    typedef logic [5:0] z80_exec_t;                     // Expanded to 6 bits for more exec classes
    typedef logic [2:0] z80_reg_sel_t;                  // 3-bit register selector (for 8 registers: A, B, C, D, E, H, L, and (HL))
    typedef logic [1:0] z80_rrpair_sel_t;               // 16-bit register pair selector

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // CPU control states                               //-------------------------------
    localparam z80_state_t S_FETCH     = 4'd0;          // Instruction fetch state
    localparam z80_state_t S_PREFIX    = 4'd1;          // Prefix processing state (for multi-byte opcode prefixes)
    localparam z80_state_t S_DECODE    = 4'd2;          // Instruction decode state (for opcode decoding and control signal generation)
    localparam z80_state_t S_EXEC      = 4'd3;          // Execution state (for instruction execution and memory access)
    localparam z80_state_t S_MEM_RD    = 4'd4;          // Memory read state (for memory-read instructions and memory-read phases of instruction execution)
    localparam z80_state_t S_MEM_WR    = 4'd5;          // Memory write state (for memory-write instructions and memory-write phases of instruction execution)
    localparam z80_state_t S_IO_RD     = 4'd6;          // I/O read state (for I/O-read instructions and I/O-read phases of instruction execution)
    localparam z80_state_t S_IO_WR     = 4'd7;          // I/O write state (for I/O-write instructions and I/O-write phases of instruction execution)
    localparam z80_state_t S_HALT      = 4'd8;          // Halt state (for halted condition, waiting for interrupt or reset)
    localparam z80_state_t S_OP_FETCH1  = 4'd9;          // First opcode fetch state (for multi-byte opcode fetches, such as for prefixed opcodes)
    localparam z80_state_t S_OP_FETCH2  = 4'd10;         // Second opcode fetch state (for multi-byte opcode fetches, such as for prefixed opcodes)
    localparam z80_state_t S_STACK_WR1  = 4'd11;         // Stack write cycle 1: high byte -> (SP-1); address driven on bus
    localparam z80_state_t S_STACK_WR2  = 4'd12;         // Stack write cycle 2: low byte  -> (SP-2); SP updated to SP-2
    localparam z80_state_t S_STACK_RD1  = 4'd13;         // Stack read  cycle 1: low byte  <- (SP);   latch low byte
    localparam z80_state_t S_STACK_RD2  = 4'd14;         // Stack read  cycle 2: high byte <- (SP+1); SP updated to SP+2
    // Instruction execution classes                    //-------------------------------
    localparam z80_exec_t X_NOP            = 6'd0;      // No operation (for unrecognized opcodes or as default)
    localparam z80_exec_t X_HALT           = 6'd1;      // 8-bit register operations
    localparam z80_exec_t X_LD_R_R         = 6'd2;      // LD R, R' (40-7F, excluding 76) - Load Register from Register
    localparam z80_exec_t X_LD_R_IMM8      = 6'd3;      // LD R, n (06, 0E, 16, 1E, 26, 2E, 3E) - Load Register from Immediate 8-bit Value
    localparam z80_exec_t X_ADD_A_R        = 6'd4;      // ADD A, R (80-87, excluding 86) - Add Register to Accumulator
    localparam z80_exec_t X_SUB_R          = 6'd5;      // SUB R (90-97, excluding 96) - Subtract Register from Accumulator
    localparam z80_exec_t X_AND_R          = 6'd6;      // AND Register with Accumulator
    localparam z80_exec_t X_XOR_R          = 6'd7;      // XOR Register with Accumulator
    localparam z80_exec_t X_OR_R           = 6'd8;      // OR Register with Accumulator
    localparam z80_exec_t X_CP_R           = 6'd9;      // Compare Register with Accumulator
    localparam z80_exec_t X_INC_R          = 6'd10;     // INC R (04, 0C, 14, 1C, 24, 2C, 3C) - Increment Register
    localparam z80_exec_t X_DEC_R          = 6'd11;     // DEC R (05, 0D, 15, 1D, 25, 2D, 3D) - Decrement Register
    localparam z80_exec_t X_JP             = 6'd12;     // JP nn (C3) - Jump to Immediate 16-bit Address
    localparam z80_exec_t X_JR             = 6'd13;     // JR e (18) - Relative Jump by Signed Immediate 8-bit Offset
    localparam z80_exec_t X_LD_A_MEM_HL    = 6'd14;     // LD A, (HL) (7E) - Load Accumulator from Memory at Address in HL
    localparam z80_exec_t X_LD_MEM_HL_A    = 6'd15;     // LD (HL), A (77) - Load Memory at Address in HL from Accumulator
    localparam z80_exec_t X_ADD_A_IMM8     = 6'd16;     // ADD A, n (C6) - Add Immediate 8-bit Value to Accumulator
    localparam z80_exec_t X_SUB_IMM8       = 6'd17;     // SUB n (D6) - Subtract Immediate 8-bit Value from Accumulator
    localparam z80_exec_t X_AND_IMM8       = 6'd18;     // AND Immediate 8-bit Value with Accumulator
    localparam z80_exec_t X_XOR_IMM8       = 6'd19;     // XOR Immediate 8-bit Value with Accumulator
    localparam z80_exec_t X_OR_IMM8        = 6'd20;     // OR Immediate 8-bit Value with Accumulator
    localparam z80_exec_t X_CP_IMM8        = 6'd21;     // CP n (FE) - Compare Immediate 8-bit Value with Accumulator
    localparam z80_exec_t X_LD_MEM_HL_IMM8 = 6'd22;     // LD (HL), n (36) - Load Memory at Address in HL from Immediate 8-bit Value
    localparam z80_exec_t X_JP_CC          = 6'd23;     // Conditional jump operations (with relative or absolute addressing)
    localparam z80_exec_t X_JR_CC          = 6'd24;     // Conditional jump operations (with relative addressing)
    localparam z80_exec_t X_LD_R_MEM_HL    = 6'd25;     // LD R, (HL) (46-7E, excluding 76) - Load Register from Memory at Address in HL
    localparam z80_exec_t X_INC_MEM_HL     = 6'd26;     // INC (HL) (34) - Increment Memory at Address in HL`
    localparam z80_exec_t X_DEC_MEM_HL     = 6'd27;     // DEC (HL) (35) - Decrement Memory at Address in HL
    localparam z80_exec_t X_LD_A_MEM_NN    = 6'd28;     // LD A, (nn) (3A) - Load Accumulator from Memory at Address nn
    localparam z80_exec_t X_LD_MEM_NN_A    = 6'd29;     // LD (nn), A (32) - Load Memory at Address nn from Accumulator
    localparam z80_exec_t X_JP_HL          = 6'd30;     // JP (HL) (E9) - Jump to Address in HL
    localparam z80_exec_t X_DJNZ           = 6'd31;     // DJNZ e (10) - Decrement B and Jump if Not Zero
    // 16-bit register operations                       //-------------------------------
    localparam z80_exec_t X_INC_RR         = 6'd32;     // INC RR (03, 0B, 13, 1B) - Increment Register Pair
    localparam z80_exec_t X_DEC_RR         = 6'd33;     // DEC RR (0B, 1B, 2B, 3B) - Decrement Register Pair
    localparam z80_exec_t X_LD_RR_IMM16    = 6'd34;     // LD RR, nn (01, 11, 21, 31) - Load Register Pair from Immediate 16-bit Value
    localparam z80_exec_t X_LD_SP_HL       = 6'd35;     // LD SP, HL (F9) - Load Stack Pointer from HL
    localparam z80_exec_t X_ADD_HL_RR      = 6'd36;     // ADD HL, RR (09, 19, 29, 39) - Add Register Pair to HL
    // Stack operations                                 //--------------------------------
    localparam z80_exec_t X_PUSH_RR        = 6'd37;     // PUSH RR (C5, D5, E5, F5) - Push Register Pair onto Stack
    localparam z80_exec_t X_POP_RR         = 6'd38;     // POP RR (C1, D1, E1, F1) - Pop Register Pair from Stack
    localparam z80_exec_t X_CALL           = 6'd39;     // CALL nn (CD) - Call Subroutine at Immediate 16-bit Address
    localparam z80_exec_t X_RET            = 6'd40;     // RET (C9) - Return from Subroutine
    // Shift/Rotate operations                          //-------------------------------
    localparam z80_exec_t X_RLCA           = 6'd41;     // RLCA (07) - Rotate Accumulator Left Circular
    localparam z80_exec_t X_RRCA           = 6'd42;     // RRCA (0F) - Rotate Accumulator Right Circular
    localparam z80_exec_t X_RLA            = 6'd43;     // RLA (17) - Rotate Accumulator Left
    localparam z80_exec_t X_RRA            = 6'd44;     // RRA (1F) - Rotate Accumulator Right
    localparam z80_exec_t X_SLA            = 6'd45;     // SLA (CB 20-27, 2F, 30-37, 3F) - Shift Left Arithmetic
    localparam z80_exec_t X_SRA            = 6'd46;     // SRA (CB 28-2F, 38-3F) - Shift Right Arithmetic
    localparam z80_exec_t X_SRL            = 6'd47;     // SRL (CB 38-3F) - Shift Right Logical
    // Bit operations (with CB prefix)                  //-------------------------------
    localparam z80_exec_t X_BIT            = 6'd48;     // Bit set/reset operations (with CB prefix)
    localparam z80_exec_t X_SET            = 6'd49;     // Bit reset operations (with CB prefix)
    localparam z80_exec_t X_RES            = 6'd50;     // Exchange operations 
    // Register exchange                                //-------------------------------
    localparam z80_exec_t X_EX_DE_HL       = 6'd51;     // EX DE, HL (EB) - Exchange DE and HL register values
    localparam z80_exec_t X_EXX            = 6'd52;     // Exchange AF, AF' and BC, DE, HL with their shadow registers (with or without prefix)
    // Restart/I/O                                      //-------------------------------
    localparam z80_exec_t X_RST            = 6'd53;     // RST (C7, CF, D7, DF, E7, EF, F7, FF) - Restart
    localparam z80_exec_t X_IN             = 6'd54;     // IN (DB, ED 40-7F) - Input from Port
    localparam z80_exec_t X_OUT            = 6'd55;     // OUT (D3, ED 41-7F) - Output to Port
    // CB-prefix extended rotate operations (all registers)  //--------------------
    localparam z80_exec_t X_RLC_R          = 6'd56;     // RLC R (CB 00-07) - Rotate Left Circular (register)
    localparam z80_exec_t X_RRC_R          = 6'd57;     // RRC R (CB 08-0F) - Rotate Right Circular (register)
    localparam z80_exec_t X_RL_R           = 6'd58;     // RL R (CB 10-17) - Rotate Left through Carry (register)
    localparam z80_exec_t X_RR_R           = 6'd59;     // RR R (CB 18-1F) - Rotate Right through Carry (register)
    localparam z80_exec_t X_SLA_R          = 6'd60;     // SLA R (CB 20-27) - Shift Left Arithmetic (register) [duplicate of X_SLA]
    localparam z80_exec_t X_SRA_R          = 6'd61;     // SRA R (CB 28-2F) - Shift Right Arithmetic (register) [duplicate of X_SRA]
    localparam z80_exec_t X_SRL_R          = 6'd62;     // SRL R (CB 38-3F) - Shift Right Logical (register) [duplicate of X_SRL]
    localparam z80_exec_t X_RES_BIT        = 6'd63;     // RES b,R (CB 80-BF) - Reset Bit (alias for X_RES to distinguish from BIT)
    localparam z80_exec_t X_LD_HL_MEM_NN   = 6'd63;     // LD HL,(nn) (2A) - Load HL from absolute memory address nn
    // 8-bit register selectors                         //-------------------------------
    localparam z80_reg_sel_t REG_B  = 3'd0;             // B register
    localparam z80_reg_sel_t REG_C  = 3'd1;             // C register
    localparam z80_reg_sel_t REG_D  = 3'd2;             // D register
    localparam z80_reg_sel_t REG_E  = 3'd3;             // E register
    localparam z80_reg_sel_t REG_H  = 3'd4;             // H register
    localparam z80_reg_sel_t REG_L  = 3'd5;             // L register
    localparam z80_reg_sel_t REG_HL = 3'd6;             // (HL) indirect register (used for certain instructions that operate on memory at address in HL)
    localparam z80_reg_sel_t REG_A  = 3'd7;             // A register (accumulator)
    // 16-bit register-pair selectors                   //-------------------------------
    localparam z80_rrpair_sel_t RRPAIR_BC = 2'd0;       // BC register pair
    localparam z80_rrpair_sel_t RRPAIR_DE = 2'd1;       // HL and SP pairs defined in z80_control_unit for special handling
    localparam z80_rrpair_sel_t RRPAIR_HL = 2'd2;       // RRPAIR_SP = 2'd3 defined in z80_control_unit for special handling of SP in LD RR, nn
    localparam z80_rrpair_sel_t RRPAIR_SP = 2'd3;       // SP register pair (for LD SP, HL and LD RR, nn when RR=SP)

endpackage : z80_pkg
`default_nettype wire
