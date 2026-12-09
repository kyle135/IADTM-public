//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Descriptions: 
//-----------------------------------------------------------------------------
import mips32_1_hdl_pkg::*;
`default_nettype wire
import math_common_pkg::clog2;
module instruction_decoder
#(  //----------------------------------------//-------------------------------
    // Parameters                             // Description(s)
    //----------------------------------------//-------------------------------
    parameter integer D = 32,                 // Data path width in bits
    parameter integer A = 32,                 // Address width in bits
    parameter integer I = 16,                 // Immediate field width in bits
    parameter integer T = 26,                 // Target field width in bits
    parameter integer R = 32,                 // Number of GPR registers
    parameter integer O = clog2(R),          // GPR Address width in bits
    parameter integer Op = 6,                 // Op code width in bits
    parameter integer Fu = 6                  // Function code width in bits
)  (//----------------------------------------//-------------------------------
    // Global Signals                         // Description(s)
    //----------------------------------------//-------------------------------
    input  wire          i_clk,                 // Core Clock
    input  wire          i_rst_n,                // Asynchronous Reset, Synchronous Set (Active-Low)
    //----------------------------------------//-------------------------------
    // Pipeline Control                       // Description(s)
    //----------------------------------------//-------------------------------
    output wire          if_stall,            // Stall the IF/ID Pipeline Register
    output wire          if_flush,            // Flush the IF/ID Pipeline Register
    input  wire          rd_stall,            // Stall the ID/RD Pipeline Register
    input  wire          rd_flush,            // Flush the ID/RD Pipeline Register
    //----------------------------------------//-------------------------------
    // Inputs                                 // Description(s)
    //----------------------------------------//-------------------------------
    input  wire [ D-1:0] if_instruction,      // The thing we are decoding.
    input  wire          if_instruction_valid,// Indicates that the instruction is valid.
    input  wire [ D-1:0] if_program_counter,  // Program counter
    //----------------------------------------//-------------------------------
    // Decoded instruction Outputs            // Description(s)
    //----------------------------------------//-------------------------------
    output reg  [D-1:0] id_instruction,       // The thing we are decoding.
    output reg          id_instruction_valid, // Indicates that the instruction is valid.    
    output reg  [O-1:0] id_a_adr,             // GPR A Address
    output reg  [O-1:0] id_b_adr,             // GPR B Address
    output reg  [O-1:0] id_c_adr,             // GPR Write Address
    output reg  [I-1:0] id_immediate,         // Immediate value
    output reg  [A-1:0] id_program_counter,    // Program counter
    output reg          id_zero,              // instruction is zero
    output reg          id_jump,              // jump instruction
    output reg  [T-1:0] id_target,            // Target address for jumps
    output reg          id_branch             // branch instruction
    // output Op_t         id_Op,             // Operation code
    // output Func_t       id_Func            // Function code
);

    //-----------------------------------------------------------------------------------
    // Local Signals
    //-----------------------------------------------------------------------------------
    logic [OpCodeSiz-1:0] if_op;
    logic [FunctionCodeSiz-1:0] if_func;
    logic [D-1:0] if_word;              // if_instruction, or a NOP when it is not valid

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // A bubble decodes as a NOP (sll $0,$0,0): no register write, jump, branch or memory
    // access. instruction_memory keeps its last word on if_instruction while
    // if_instruction_valid is low (a line refill), and RD, EX and the PC logic act on the
    // decoded fields without checking the valid bit, so the stale word would otherwise
    // execute again on every cycle of the refill (BUG-028).
    assign if_word  = if_instruction_valid ? if_instruction : {D{1'b0}};
    assign if_op    = if_word[OpCodeLoc + OpCodeSiz - 1:OpCodeLoc];
    assign if_func  = if_word[FunctionCodeLoc + FunctionCodeSiz - 1:FunctionCodeLoc];
    assign if_flush = rd_flush;
    assign if_stall = rd_stall;

    //-----------------------------------------------------------------------------------
    // MIPS32 instruction Encoding Reference
    //-----------------------------------------------------------------------------------
    // Field Key:  a = rs [25:21] -> id_a_adr       h = shamt [10:6]
    //             b = rt [20:16] -> id_b_adr       i = immediate [15:0] -> id_immediate
    //             c = rd [15:11] -> id_c_adr       o = offset [15:0] -> id_immediate
    //             T = target [25:0] -> id_target    x = code/don't-care bits
    //
    // This decoder extracts: id_a_adr, id_b_adr, id_c_adr, id_immediate, id_target, id_zero
    // This decoder computes: id_jump (J/JAL/JR/JALR), id_branch (BEQ/BNE/BLEZ/BGTZ/REGIMM/likely)
    //
    // R-Type: op(6) | rs(5) | rt(5) | rd(5)  | shamt(5) | funct(6) = 32 bits
    // I-Type: op(6) | rs(5) | rt(5) | immediate(16)                = 32 bits
    // J-Type: op(6) | target(26)                                    = 32 bits
    //
    // ┌──────────┬───┬───────────────────────────────────┬──────┬────────┐
    // | Inst.    | T |  Encoding (32 bits)               | jump | branch |
    // ├──────────┴───┴───────────────────────────────────┴──────┴────────┤
    // | Arithmetic instructions                                          |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | ADD      | R | 000000aaaaabbbbbccccc00000100000  |  0   |   0    |
    // | ADDI     | I | 001000aaaaabbbbbiiiiiiiiiiiiiiii  |  0   |   0    |
    // | ADDIU    | I | 001001aaaaabbbbbiiiiiiiiiiiiiiii  |  0   |   0    |
    // | ADDU     | R | 000000aaaaabbbbbccccc00000100001  |  0   |   0    |
    // | CLO      | R | 011100aaaaabbbbbccccc00000100001  |  0   |   0    |
    // | CLZ      | R | 011100aaaaabbbbbccccc00000100000  |  0   |   0    |
    // | DIV      | R | 000000aaaaabbbbb0000000000011010  |  0   |   0    |
    // | DIVU     | R | 000000aaaaabbbbb0000000000011011  |  0   |   0    |
    // | MADD     | R | 011100aaaaabbbbb0000000000000000  |  0   |   0    |
    // | MADDU    | R | 011100aaaaabbbbb0000000000000001  |  0   |   0    |
    // | MSUB     | R | 011100aaaaabbbbb0000000000000100  |  0   |   0    |
    // | MSUBU    | R | 011100aaaaabbbbb0000000000000101  |  0   |   0    |
    // | MUL      | R | 011100aaaaabbbbbccccc00000000010  |  0   |   0    |
    // | MULT     | R | 000000aaaaabbbbb0000000000011000  |  0   |   0    |
    // | MULTU    | R | 000000aaaaabbbbb0000000000011001  |  0   |   0    |
    // | SLT      | R | 000000aaaaabbbbbccccc00000101010  |  0   |   0    |
    // | SLTI     | I | 001010aaaaabbbbbiiiiiiiiiiiiiiii  |  0   |   0    |
    // | SLTIU    | I | 001011aaaaabbbbbiiiiiiiiiiiiiiii  |  0   |   0    |
    // | SLTU     | R | 000000aaaaabbbbbccccc00000101011  |  0   |   0    |
    // | SUB      | R | 000000aaaaabbbbbccccc00000100010  |  0   |   0    |
    // | SUBU     | R | 000000aaaaabbbbbccccc00000100011  |  0   |   0    |
    // ├──────────┴---┴───────────────────────────────────┴──────┴────────┤
    // | branch instructions                                              |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | BEQ      | I | 000100aaaaabbbbboooooooooooooooo  |  0   |   1    |
    // | BEQL     | I | 010100aaaaabbbbboooooooooooooooo  |  0   |   1    |
    // | BGEZ     | I | 000001aaaaa00001oooooooooooooooo  |  0   |   1    |
    // | BGEZAL   | I | 000001aaaaa10001oooooooooooooooo  |  0   |   1    |
    // | BGTZ     | I | 000111aaaaa00000oooooooooooooooo  |  0   |   1    |
    // | BGTZL    | I | 010111aaaaa00000oooooooooooooooo  |  0   |   1    |
    // | BLEZ     | I | 000110aaaaa00000oooooooooooooooo  |  0   |   1    |
    // | BLEZL    | I | 010110aaaaa00000oooooooooooooooo  |  0   |   1    |
    // | BLTZ     | I | 000001aaaaa00000oooooooooooooooo  |  0   |   1    |
    // | BLTZAL   | I | 000001aaaaa10000oooooooooooooooo  |  0   |   1    |
    // | BNE      | I | 000101aaaaabbbbboooooooooooooooo  |  0   |   1    |
    // | BNEL     | I | 010101aaaaabbbbboooooooooooooooo  |  0   |   1    |
    // ├──────────┴---┴───────────────────────────────────┴──────┴────────┤
    // | jump instructions                                                |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | J        | J | 000010TTTTTTTTTTTTTTTTTTTTTTTTTT  |  1   |   0    |
    // | JAL      | J | 000011TTTTTTTTTTTTTTTTTTTTTTTTTT  |  1   |   0    |
    // | JALR     | R | 000000aaaaa00000ccccc00000001001  |  1   |   0    |
    // | JR       | R | 000000aaaaa000000000000000001000  |  1   |   0    |
    // ├──────────┴---┴───────────────────────────────────┴──────┴────────┤
    // | Load/Store instructions                                          |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | LB       | I | 100000aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | LBU      | I | 100100aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | LH       | I | 100001aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | LHU      | I | 100101aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | LL       | I | 110000aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | LUI      | I | 00111100000bbbbbiiiiiiiiiiiiiiii  |  0   |   0    |
    // | LW       | I | 100011aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | LWL      | I | 100010aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | LWR      | I | 100110aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | SB       | I | 101000aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | SC       | I | 111000aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | SH       | I | 101001aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | SW       | I | 101011aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | SWL      | I | 101010aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // | SWR      | I | 101110aaaaabbbbboooooooooooooooo  |  0   |   0    |
    // ├──────────┴---┴───────────────────────────────────┴──────┴────────┤
    // | Logical instructions                                             |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | AND      | R | 000000aaaaabbbbbccccc00000100100  |  0   |   0    |
    // | ANDI     | I | 001100aaaaabbbbbiiiiiiiiiiiiiiii  |  0   |   0    |
    // | NOR      | R | 000000aaaaabbbbbccccc00000100111  |  0   |   0    |
    // | OR       | R | 000000aaaaabbbbbccccc00000100101  |  0   |   0    |
    // | ORI      | I | 001101aaaaabbbbbiiiiiiiiiiiiiiii  |  0   |   0    |
    // | XOR      | R | 000000aaaaabbbbbccccc00000100110  |  0   |   0    |
    // | XORI     | I | 001110aaaaabbbbbiiiiiiiiiiiiiiii  |  0   |   0    |
    // ├──────────┴---┴───────────────────────────────────┴──────┴────────┤
    // | Shift instructions                                               |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | SLL      | R | 00000000000bbbbbccccchhhhh000000  |  0   |   0    |
    // | SLLV     | R | 000000aaaaabbbbbccccc00000000100  |  0   |   0    |
    // | SRA      | R | 00000000000bbbbbccccchhhhh000011  |  0   |   0    |
    // | SRAV     | R | 000000aaaaabbbbbccccc00000000111  |  0   |   0    |
    // | SRL      | R | 00000000000bbbbbccccchhhhh000010  |  0   |   0    |
    // | SRLV     | R | 000000aaaaabbbbbccccc00000000110  |  0   |   0    |
    // ├──────────┴---┴───────────────────────────────────┴──────┴────────┤
    // | Move instructions                                                |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | MFHI     | R | 0000000000000000ccccc00000010000  |  0   |   0    |
    // | MFLO     | R | 0000000000000000ccccc00000010010  |  0   |   0    |
    // | MOVF     | R | 000000aaaaabbb00ccccc00000000001  |  0   |   0    |
    // | MOVN     | R | 000000aaaaabbbbbccccc00000001011  |  0   |   0    |
    // | MOVT     | R | 000000aaaaabbb01ccccc00000000001  |  0   |   0    |
    // | MOVZ     | R | 000000aaaaabbbbbccccc00000001010  |  0   |   0    |
    // | MTHI     | R | 000000aaaaa000000000000000010001  |  0   |   0    |
    // | MTLO     | R | 000000aaaaa000000000000000010011  |  0   |   0    |
    // ├──────────┴---┴───────────────────────────────────┴──────┴────────┤
    // | Sign-Extend instructions                                         |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | SEB      | R | 01111100000bbbbbccccc10000100000  |  0   |   0    |
    // | SEH      | R | 01111100000bbbbbccccc11000100000  |  0   |   0    |
    // ├──────────┴---┴───────────────────────────────────┴──────┴────────┤
    // | Trap/Special instructions                                        |
    // ├──────────┬───┬───────────────────────────────────┬──────┬────────┤
    // | BREAK    | R | 000000xxxxxxxxxxxxxxxxxxxx001101  |  0   |   0    |
    // | NOP      | R | 00000000000000000000000000000000  |  0   |   0    |
    // | SYSCALL  | R | 000000xxxxxxxxxxxxxxxxxxxx001100  |  0   |   0    |
    // └──────────┴───┴───────────────────────────────────┴──────┴────────┘

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            // Reset state
            id_instruction <= {D{1'b0}};
            id_instruction_valid <= 1'b0;
            id_immediate <= {I{1'b0}};
            id_a_adr <= {O{1'b0}};
            id_b_adr <= {O{1'b0}};
            id_c_adr <= {O{1'b0}};
            id_program_counter <= '0;
            id_zero <= 1'b1;
            id_jump <= 1'b0;
            id_target <= {T{1'b0}};
            id_branch <= 1'b0;
        end else begin
            if (rd_flush) begin
                // Flush the pipeline register.
                id_instruction      <= {D{1'b0}};
                id_instruction_valid <= 1'b0;
                id_immediate        <= {I{1'b0}};
                id_a_adr            <= {O{1'b0}};
                id_b_adr            <= {O{1'b0}};
                id_c_adr            <= {O{1'b0}};
                id_program_counter   <= {A{1'b0}};
                id_zero             <= 1'b1;
                id_jump             <= 1'b0;
                id_target           <= {T{1'b0}};
                id_branch           <= 1'b0;
            end else if (!rd_stall) begin
                // Normal operation, transfer inputs to outputs.
                id_instruction <= if_word;
                id_instruction_valid <= if_instruction_valid;
                id_immediate <= if_word[ImmediateLoc + ImmediateSiz - 1:ImmediateLoc];
                id_a_adr <= if_word[A_Loc + A_Siz - 1:A_Loc];
                id_b_adr <= if_word[B_Loc + B_Siz - 1:B_Loc];
                // RegDst mux: R-type writes to rd [15:11]; I-type writes to rt [20:16]; JAL writes to $ra
                case (if_op)
                    SPECIAL, SPECIAL2: id_c_adr <= if_word[C_Loc + C_Siz - 1:C_Loc];  // rd field
                    // SPECIAL3: BSHFL (WSBH, SEB, SEH) writes rd; EXT and INS write rt
                    SPECIAL3_OP:       id_c_adr <= (if_func == BSHFL_FUNC) ? if_word[C_Loc + C_Siz - 1:C_Loc]
                                                                         : if_word[B_Loc + B_Siz - 1:B_Loc];
                    JAL:               id_c_adr <= 5'd31;                   // $ra
                    default:           id_c_adr <= if_word[B_Loc + B_Siz - 1:B_Loc];  // rt field (I-type)
                endcase
                id_program_counter   <= if_program_counter;
                id_zero <= if_word == 32'b0 ? 1'b1 : 1'b0;
                id_jump <= (if_op == J) ||
                           (if_op == JAL) ||
                           ((if_op == SPECIAL) && (if_func == JR)) ||
                           ((if_op == SPECIAL) && (if_func == JALR)) ? 1'b1 : 1'b0;
                id_target <= if_word[TargetLoc + TargetSiz - 1:TargetLoc];
                id_branch <= (if_op == BEQ)   ||
                             (if_op == BNE)   ||
                             (if_op == BLEZ)  ||
                             (if_op == BGTZ)  ||
                             // BLTZ, BGEZ and their L, AL and ALL forms: REGIMM rt = x00xx.
                             // The other rt codes are the trap-immediates, SYNCI and
                             // reserved encodings, none of them a branch (BUG-054).
                             ((if_op == REGIMM) && (if_word[B_Loc + 3:B_Loc + 2] == 2'b00))||
                             (if_op == BEQL)  ||
                             (if_op == BNEL)  ||
                             (if_op == BLEZL) ||
                             (if_op == BGTZL) ? 1'b1 : 1'b0;
            end
        end
    end



endmodule : instruction_decoder
`default_nettype wire
