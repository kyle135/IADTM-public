//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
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
    typedef logic [4:0] z80_state_t;                    // Control state
    typedef logic [7:0] z80_exec_t;                     // Execution class
    typedef logic [2:0] z80_reg_sel_t;                  // 3-bit register selector (for 8 registers: A, B, C, D, E, H, L, and (HL))
    typedef logic [1:0] z80_rrpair_sel_t;               // 16-bit register pair selector
    typedef logic [1:0] z80_idx_sel_t;                  // Index register selector: IDX_HL / IDX_IX / IDX_IY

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
    localparam z80_state_t S_LDI_WB     = 4'd15;         // LDI/LDD/LDIR/LDDR writeback: write HL± and BC-- after S_MEM_WR
    localparam z80_state_t S_IDX_D      = 5'd16;         // DD/FD CB: read the displacement byte
    localparam z80_state_t S_IDX_OP     = 5'd17;         // DD/FD CB: read the final opcode byte
    localparam z80_state_t S_INT_ACK    = 5'd18;         // Maskable interrupt acknowledge: M1 with IORQ; sample the vector
    localparam z80_state_t S_PAD        = 5'd19;         // Internal T-states: hold the next bus cycle back to its Z80 T-state
    localparam z80_state_t S_INT_RFSH   = 5'd20;         // Interrupt acknowledge or NMI fetch T3-T4: the refresh (IM 1, IM 2, IM 0 with a prefix, NMI)
    localparam z80_state_t S_RFSH       = 5'd21;         // A prefix M1's T3-T4: the refresh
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
    localparam z80_exec_t X_RES_BIT        = 7'd63;     // RES b,R (CB 80-BF) - alias for X_RES (legacy; kept for compat)
    localparam z80_exec_t X_LD_HL_MEM_NN   = 7'd64;     // LD HL,(nn) (2A) - Load HL from absolute memory address nn
    // ED prefix exec classes                           //-------------------------------
    localparam z80_exec_t X_NEG            = 7'd65;     // NEG (ED 44) - Negate Accumulator (A = 0 - A)
    localparam z80_exec_t X_LD_I_A         = 7'd66;     // LD I,A (ED 47) - Load I from A
    localparam z80_exec_t X_LD_R_A         = 7'd67;     // LD R,A (ED 4F) - Load R from A
    localparam z80_exec_t X_LD_A_I         = 7'd68;     // LD A,I (ED 57) - Load A from I
    localparam z80_exec_t X_LD_A_R         = 7'd69;     // LD A,R (ED 5F) - Load A from R
    localparam z80_exec_t X_ADC_HL_RR      = 7'd70;     // ADC HL,rr (ED 4A/5A/6A/7A) - 16-bit Add with Carry
    localparam z80_exec_t X_SBC_HL_RR      = 7'd71;     // SBC HL,rr (ED 42/52/62/72) - 16-bit Subtract with Carry
    localparam z80_exec_t X_LD_MEM_NN_RR   = 7'd72;     // LD (nn),rr (ED 43/53/63/73) - Store register pair to memory
    localparam z80_exec_t X_LD_RR_MEM_NN   = 7'd73;     // LD rr,(nn) (ED 4B/5B/6B/7B) - Load register pair from memory
    localparam z80_exec_t X_LDI            = 7'd74;     // LDI (ED A0) - Load and Increment (DE)←(HL), HL++, DE++, BC--
    localparam z80_exec_t X_LDD            = 7'd75;     // LDD (ED A8) - Load and Decrement (DE)←(HL), HL--, DE--, BC--
    localparam z80_exec_t X_LDIR           = 7'd76;     // LDIR (ED B0) - LDI repeated until BC == 0
    localparam z80_exec_t X_LDDR           = 7'd77;     // LDDR (ED B8) - LDD repeated until BC == 0
    localparam z80_exec_t X_IN_R_C         = 7'd78;     // IN r,(C) (ED 40/48/50/58/60/68/78) - Input register from port
    localparam z80_exec_t X_OUT_C_R        = 7'd79;     // OUT (C),r (ED 41/49/51/59/61/69/79) - Output register to port
    localparam z80_exec_t X_IM             = 7'd80;     // IM n (ED 46/56/5E) - Set interrupt mode
    // DD/FD IX/IY register (non-displacement) exec classes //----------------------------
    localparam z80_exec_t X_LD_IX_IMM16    = 7'd81;     // LD IX,nn (DD 21 nn nn)
    localparam z80_exec_t X_LD_IY_IMM16    = 7'd82;     // LD IY,nn (FD 21 nn nn)
    localparam z80_exec_t X_LD_IX_MEM_NN   = 7'd83;     // LD IX,(nn) (DD 2A nn nn)
    localparam z80_exec_t X_LD_IY_MEM_NN   = 7'd84;     // LD IY,(nn) (FD 2A nn nn)
    localparam z80_exec_t X_LD_MEM_NN_IX   = 7'd85;     // LD (nn),IX (DD 22 nn nn)
    localparam z80_exec_t X_LD_MEM_NN_IY   = 7'd86;     // LD (nn),IY (FD 22 nn nn)
    localparam z80_exec_t X_INC_IX         = 7'd87;     // INC IX (DD 23)
    localparam z80_exec_t X_INC_IY         = 7'd88;     // INC IY (FD 23)
    localparam z80_exec_t X_DEC_IX         = 7'd89;     // DEC IX (DD 2B)
    localparam z80_exec_t X_DEC_IY         = 7'd90;     // DEC IY (FD 2B)
    localparam z80_exec_t X_ADD_IX_RR      = 7'd91;     // ADD IX,rr (DD 09/19/29/39)
    localparam z80_exec_t X_ADD_IY_RR      = 7'd92;     // ADD IY,rr (FD 09/19/29/39)
    localparam z80_exec_t X_LD_SP_IX       = 7'd93;     // LD SP,IX (DD F9)
    localparam z80_exec_t X_LD_SP_IY       = 7'd94;     // LD SP,IY (FD F9)
    localparam z80_exec_t X_PUSH_IX        = 7'd95;     // PUSH IX (DD E5)
    localparam z80_exec_t X_PUSH_IY        = 7'd96;     // PUSH IY (FD E5)
    localparam z80_exec_t X_POP_IX         = 7'd97;     // POP IX (DD E1)
    localparam z80_exec_t X_POP_IY         = 7'd98;     // POP IY (FD E1)
    localparam z80_exec_t X_JP_IX          = 7'd99;     // JP (IX) (DD E9)
    localparam z80_exec_t X_JP_IY          = 7'd100;    // JP (IY) (FD E9)
    // Displacement (IX/IY+d) exec classes             //-------------------------------
    localparam z80_exec_t X_LD_R_IDX_D     = 7'd101;    // LD r,(IX/IY+d)   (DD/FD 46/4E/56/5E/66/6E/7E dd)
    localparam z80_exec_t X_LD_IDX_D_R     = 7'd102;    // LD (IX/IY+d),r   (DD/FD 70-77 dd)
    localparam z80_exec_t X_LD_IDX_D_IMM8  = 7'd103;    // LD (IX/IY+d),n   (DD/FD 36 dd n)
    localparam z80_exec_t X_INC_IDX_D      = 7'd104;    // INC (IX/IY+d)    (DD/FD 34 dd)
    localparam z80_exec_t X_DEC_IDX_D      = 7'd105;    // DEC (IX/IY+d)    (DD/FD 35 dd)
    localparam z80_exec_t X_ADD_A_IDX_D    = 7'd106;    // ADD A,(IX/IY+d)  (DD/FD 86 dd)
    localparam z80_exec_t X_ADC_A_IDX_D    = 7'd107;    // ADC A,(IX/IY+d)  (DD/FD 8E dd)
    localparam z80_exec_t X_SUB_IDX_D      = 7'd108;    // SUB (IX/IY+d)    (DD/FD 96 dd)
    localparam z80_exec_t X_SBC_A_IDX_D    = 7'd109;    // SBC A,(IX/IY+d)  (DD/FD 9E dd)
    localparam z80_exec_t X_AND_IDX_D      = 7'd110;    // AND (IX/IY+d)    (DD/FD A6 dd)
    localparam z80_exec_t X_XOR_IDX_D      = 7'd111;    // XOR (IX/IY+d)    (DD/FD AE dd)
    localparam z80_exec_t X_OR_IDX_D       = 7'd112;    // OR (IX/IY+d)     (DD/FD B6 dd)
    localparam z80_exec_t X_CP_IDX_D       = 7'd113;    // CP (IX/IY+d)     (DD/FD BE dd)
    // Interrupt / exception exec classes               //-------------------------------
    localparam z80_exec_t X_EI             = 7'd114;    // EI (FB) - Enable Interrupts: IFF1=1, IFF2=1 (one-instruction delay)
    localparam z80_exec_t X_DI             = 7'd115;    // DI (F3) - Disable Interrupts: IFF1=0, IFF2=0
    localparam z80_exec_t X_RETI           = 7'd116;    // RETI (ED 4D) - Return from Interrupt: pop PC, IFF1←IFF2
    localparam z80_exec_t X_RETN           = 7'd117;    // RETN (ED 45) - Return from NMI: pop PC, IFF1←IFF2
    localparam z80_exec_t X_INT_IM1        = 7'd118;    // Maskable INT acknowledge (IM0/1): push PC, jump 0x0038, IFF1=0
    localparam z80_exec_t X_INT_NMI        = 7'd119;    // NMI acknowledge: push PC, jump 0x0066, IFF2←IFF1, IFF1=0
    localparam z80_exec_t X_INT_IM0        = 8'd150;    // Maskable INT acknowledge in IM 0: run the instruction the device puts on the bus
    localparam z80_exec_t X_INT_IM2        = 8'd151;    // Maskable INT acknowledge in IM 2: push PC, jump through the {I,vector} table
    localparam z80_exec_t X_SLL_R          = 8'd152;    // SLL R (CB 30-37), undocumented: shift left, bit 0 <- 1
    // Accumulator, flag and memory-through-pair classes //------------------------------
    localparam z80_exec_t X_ADC_R          = 8'd120;    // ADC A,r / ADC A,(HL) (88-8F)
    localparam z80_exec_t X_SBC_R          = 8'd121;    // SBC A,r / SBC A,(HL) (98-9F)
    localparam z80_exec_t X_ADC_IMM8       = 8'd122;    // ADC A,n (CE)
    localparam z80_exec_t X_SBC_IMM8       = 8'd123;    // SBC A,n (DE)
    localparam z80_exec_t X_LD_A_MEM_RR    = 8'd124;    // LD A,(BC) / LD A,(DE) (0A, 1A)
    localparam z80_exec_t X_LD_MEM_RR_A    = 8'd125;    // LD (BC),A / LD (DE),A (02, 12)
    localparam z80_exec_t X_EX_AF          = 8'd126;    // EX AF,AF' (08)
    localparam z80_exec_t X_EX_SP_HL       = 8'd127;    // EX (SP),HL (E3)
    localparam z80_exec_t X_EX_SP_IX       = 8'd128;    // EX (SP),IX (DD E3)
    localparam z80_exec_t X_EX_SP_IY       = 8'd129;    // EX (SP),IY (FD E3)
    localparam z80_exec_t X_RET_CC         = 8'd130;    // RET cc (C0, C8, D0, D8, E0, E8, F0, F8)
    localparam z80_exec_t X_CALL_CC        = 8'd131;    // CALL cc,nn (C4, CC, D4, DC, E4, EC, F4, FC)
    localparam z80_exec_t X_DAA            = 8'd132;    // DAA (27)
    localparam z80_exec_t X_CPL            = 8'd133;    // CPL (2F)
    localparam z80_exec_t X_SCF            = 8'd134;    // SCF (37)
    localparam z80_exec_t X_CCF            = 8'd135;    // CCF (3F)
    localparam z80_exec_t X_RLD            = 8'd136;    // RLD (ED 6F)
    localparam z80_exec_t X_RRD            = 8'd137;    // RRD (ED 67)
    // Block search and block I/O classes               //-------------------------------
    localparam z80_exec_t X_CPI            = 8'd138;    // CPI (ED A1)
    localparam z80_exec_t X_CPD            = 8'd139;    // CPD (ED A9)
    localparam z80_exec_t X_CPIR           = 8'd140;    // CPIR (ED B1)
    localparam z80_exec_t X_CPDR           = 8'd141;    // CPDR (ED B9)
    localparam z80_exec_t X_INI            = 8'd142;    // INI (ED A2)
    localparam z80_exec_t X_IND            = 8'd143;    // IND (ED AA)
    localparam z80_exec_t X_INIR           = 8'd144;    // INIR (ED B2)
    localparam z80_exec_t X_INDR           = 8'd145;    // INDR (ED BA)
    localparam z80_exec_t X_OUTI           = 8'd146;    // OUTI (ED A3)
    localparam z80_exec_t X_OUTD           = 8'd147;    // OUTD (ED AB)
    localparam z80_exec_t X_OTIR           = 8'd148;    // OTIR (ED B3)
    localparam z80_exec_t X_OTDR           = 8'd149;    // OTDR (ED BB)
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
    // Index register selector                          //-------------------------------
    localparam z80_idx_sel_t IDX_HL = 2'd0;             // Use HL (no DD/FD prefix active)
    localparam z80_idx_sel_t IDX_IX = 2'd1;             // Use IX (DD prefix was active)
    localparam z80_idx_sel_t IDX_IY = 2'd2;             // Use IY (FD prefix was active)

    //-----------------------------------------------------------------------------------
    //  Functions
    //-----------------------------------------------------------------------------------
    // Condition codes in opcode order: NZ, Z, NC, C, PO, PE, P, M.
    function automatic logic f_cc_true(input logic [2:0] cc, input logic [7:0] f);
        unique case (cc[2:1])
            2'd0:    f_cc_true = cc[0] ?  f[6] : ~f[6];
            2'd1:    f_cc_true = cc[0] ?  f[0] : ~f[0];
            2'd2:    f_cc_true = cc[0] ?  f[2] : ~f[2];
            default: f_cc_true = cc[0] ?  f[7] : ~f[7];
        endcase
    endfunction

    // CB-prefix classes, which operate on a register or read memory when r = (HL).
    function automatic logic f_is_cb(input z80_exec_t e);
        f_is_cb = (e == X_RLC_R) || (e == X_RRC_R) || (e == X_RL_R) || (e == X_RR_R) ||
                  (e == X_SLA_R) || (e == X_SRA_R) || (e == X_SLL_R) || (e == X_SRL_R) ||
                  (e == X_BIT)   || (e == X_SET)   || (e == X_RES);
    endfunction

    function automatic logic f_is_block_cp(input z80_exec_t e);
        f_is_block_cp = (e == X_CPI) || (e == X_CPD) || (e == X_CPIR) || (e == X_CPDR);
    endfunction

    function automatic logic f_is_block_in(input z80_exec_t e);
        f_is_block_in = (e == X_INI) || (e == X_IND) || (e == X_INIR) || (e == X_INDR);
    endfunction

    function automatic logic f_is_block_out(input z80_exec_t e);
        f_is_block_out = (e == X_OUTI) || (e == X_OUTD) || (e == X_OTIR) || (e == X_OTDR);
    endfunction

    // Block classes that step HL upward.
    function automatic logic f_block_inc(input z80_exec_t e);
        f_block_inc = (e == X_LDI)  || (e == X_LDIR) || (e == X_CPI)  || (e == X_CPIR) ||
                      (e == X_INI)  || (e == X_INIR) || (e == X_OUTI) || (e == X_OTIR);
    endfunction

    function automatic logic f_is_int_ack(input z80_exec_t e);
        f_is_int_ack = (e == X_INT_IM0) || (e == X_INT_IM1) || (e == X_INT_IM2);
    endfunction

endpackage : z80_pkg
`default_nettype wire
