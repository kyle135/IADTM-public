//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Descriptions: 
//
//-----------------------------------------------------------------------------
import MIPS32_1_hdl_pkg::*;
`default_nettype none
module InstructionDecoder
#(  //----------------------------------------//-------------------------------
    // Parameters                             // Description(s)
    //----------------------------------------//-------------------------------
    parameter integer D = 32,                 // Data path width in bits
    parameter integer A = 32,                 // Address width in bits
    parameter integer I = 16,                 // Immediate field width in bits
    parameter integer T = 26,                 // Target field width in bits
    parameter integer R = 32,                 // Number of GPR Registers
    parameter integer O = $clog2(R),          // GPR Address width in bits
    parameter integer Op = 6,                 // Op code width in bits
    parameter integer Fu = 6                  // Function code width in bits
)  (//----------------------------------------//-------------------------------
    // Global Signals                         // Description(s)
    //----------------------------------------//-------------------------------
    input  wire          clk,                 // Core Clock
    input  wire          rstn,                // Asynchronous Reset, Synchronous Set (Active-Low)
    //----------------------------------------//-------------------------------
    // Pipeline Control                       // Description(s)
    //----------------------------------------//-------------------------------
    output wire          if_Stall,            // Stall the IF/ID Pipeline Register
    output wire          if_Flush,            // Flush the IF/ID Pipeline Register
    input  wire          rd_Stall,            // Stall the ID/RD Pipeline Register
    input  wire          rd_Flush,            // Flush the ID/RD Pipeline Register
    //----------------------------------------//-------------------------------
    // Inputs                                 // Description(s)
    //----------------------------------------//-------------------------------
    input  wire [ D-1:0] if_Instruction,      // The thing we are decoding.
    input  wire          if_InstructionValid, // Indicates that the instruction is valid.
    input  wire [ D-1:0] if_ProgramCounter,   // Program Counter
    //----------------------------------------//-------------------------------
    // Decoded Instruction Outputs            // Description(s)
    //----------------------------------------//-------------------------------
    output reg  [D-1:0] id_Instruction,       // The thing we are decoding.
    output reg          id_InstructionValid,  // Indicates that the instruction is valid.    
    output reg  [O-1:0] id_a_adr,             // GPR A Address
    output reg  [O-1:0] id_b_adr,             // GPR B Address
    output reg  [O-1:0] id_c_adr,             // GPR Write Address
    output reg  [I-1:0] id_Immediate,         // Immediate value
    output reg  [A-1:0] id_ProgramCounter,    // Program Counter
    output reg          id_Zero,              // Instruction is zero
    output reg          id_Jump,              // Jump instruction
    output reg  [T-1:0] id_Target,            // Target address for jumps
    output reg          id_Branch             // Branch instruction
    // output Op_t         id_Op,                // Operation code
    // output Func_t       id_Func               // Function code    
);

    //---------------------------------------------------------------------------------------------
    // Local Signals
    //---------------------------------------------------------------------------------------------
    Op_t   if_Op;
    Func_t if_Func;

    //---------------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //---------------------------------------------------------------------------------------------
    assign if_Op    = Op_t'(if_Instruction[`OP_LOC]);
    assign if_Func  = Func_t'(if_Instruction[`FUNC_LOC]);
    assign if_Flush = rd_Flush;
    assign if_Stall = rd_Stall;

    //---------------------------------------------------------------------------------------------
    // MIPS32 Instruction Encoding Reference
    //---------------------------------------------------------------------------------------------
    // Field Key:  a = rs [25:21] -> id_a_adr       h = shamt [10:6]
    //             b = rt [20:16] -> id_b_adr       i = immediate [15:0] -> id_Immediate
    //             c = rd [15:11] -> id_c_adr       o = offset [15:0] -> id_Immediate
    //             T = target [25:0] -> id_Target    x = code/don't-care bits
    //
    // This decoder extracts: id_a_adr, id_b_adr, id_c_adr, id_Immediate, id_Target, id_Zero
    // This decoder computes: id_Jump (J/JAL/JR/JALR), id_Branch (BEQ/BNE/BLEZ/BGTZ/REGIMM/likely)
    //
    // R-Type: op(6) | rs(5) | rt(5) | rd(5)  | shamt(5) | funct(6) = 32 bits
    // I-Type: op(6) | rs(5) | rt(5) | immediate(16)                = 32 bits
    // J-Type: op(6) | target(26)                                    = 32 bits
    //
    // .----------.---.-----------------------------------.------.--------.
    // | Inst.    | T |  Encoding (32 bits)               | Jump | Branch |
    // :----------+---+-----------------------------------+------+--------:
    // | Arithmetic Instructions                                          |
    // :----------+---+-----------------------------------+------+--------:
    // | ADD      | R | 000000aaaaabbbbbccccc00000100000  |  0   |   0    |
    // | ADDI     | I | 001000aaaaabbbbbiiiiiiiiiiiiiiii   |  0   |   0    |
    // | ADDIU    | I | 001001aaaaabbbbbiiiiiiiiiiiiiiii   |  0   |   0    |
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
    // | SLTI     | I | 001010aaaaabbbbbiiiiiiiiiiiiiiii   |  0   |   0    |
    // | SLTIU    | I | 001011aaaaabbbbbiiiiiiiiiiiiiiii   |  0   |   0    |
    // | SLTU     | R | 000000aaaaabbbbbccccc00000101011  |  0   |   0    |
    // | SUB      | R | 000000aaaaabbbbbccccc00000100010  |  0   |   0    |
    // | SUBU     | R | 000000aaaaabbbbbccccc00000100011  |  0   |   0    |
    // :----------+---+-----------------------------------+------+--------:
    // | Branch Instructions                                              |
    // :----------+---+-----------------------------------+------+--------:
    // | BEQ      | I | 000100aaaaabbbbboooooooooooooooo   |  0   |   1    |
    // | BEQL     | I | 010100aaaaabbbbboooooooooooooooo   |  0   |   1    |
    // | BGEZ     | I | 000001aaaaa00001oooooooooooooooo   |  0   |   1    |
    // | BGEZAL   | I | 000001aaaaa10001oooooooooooooooo   |  0   |   1    |
    // | BGTZ     | I | 000111aaaaa00000oooooooooooooooo   |  0   |   1    |
    // | BGTZL    | I | 010111aaaaa00000oooooooooooooooo   |  0   |   1    |
    // | BLEZ     | I | 000110aaaaa00000oooooooooooooooo   |  0   |   1    |
    // | BLEZL    | I | 010110aaaaa00000oooooooooooooooo   |  0   |   1    |
    // | BLTZ     | I | 000001aaaaa00000oooooooooooooooo   |  0   |   1    |
    // | BLTZAL   | I | 000001aaaaa10000oooooooooooooooo   |  0   |   1    |
    // | BNE      | I | 000101aaaaabbbbboooooooooooooooo   |  0   |   1    |
    // | BNEL     | I | 010101aaaaabbbbboooooooooooooooo   |  0   |   1    |
    // :----------+---+-----------------------------------+------+--------:
    // | Jump Instructions                                                |
    // :----------+---+-----------------------------------+------+--------:
    // | J        | J | 000010TTTTTTTTTTTTTTTTTTTTTTTTTT   |  1   |   0    |
    // | JAL      | J | 000011TTTTTTTTTTTTTTTTTTTTTTTTTT   |  1   |   0    |
    // | JALR     | R | 000000aaaaa00000ccccc00000001001  |  1   |   0    |
    // | JR       | R | 000000aaaaa000000000000000001000  |  1   |   0    |
    // :----------+---+-----------------------------------+------+--------:
    // | Load/Store Instructions                                          |
    // :----------+---+-----------------------------------+------+--------:
    // | LB       | I | 100000aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | LBU      | I | 100100aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | LH       | I | 100001aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | LHU      | I | 100101aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | LL       | I | 110000aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | LUI      | I | 00111100000bbbbbiiiiiiiiiiiiiiii   |  0   |   0    |
    // | LW       | I | 100011aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | LWL      | I | 100010aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | LWR      | I | 100110aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | SB       | I | 101000aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | SC       | I | 111000aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | SH       | I | 101001aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | SW       | I | 101011aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | SWL      | I | 101010aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // | SWR      | I | 101110aaaaabbbbboooooooooooooooo   |  0   |   0    |
    // :----------+---+-----------------------------------+------+--------:
    // | Logical Instructions                                             |
    // :----------+---+-----------------------------------+------+--------:
    // | AND      | R | 000000aaaaabbbbbccccc00000100100  |  0   |   0    |
    // | ANDI     | I | 001100aaaaabbbbbiiiiiiiiiiiiiiii   |  0   |   0    |
    // | NOR      | R | 000000aaaaabbbbbccccc00000100111  |  0   |   0    |
    // | OR       | R | 000000aaaaabbbbbccccc00000100101  |  0   |   0    |
    // | ORI      | I | 001101aaaaabbbbbiiiiiiiiiiiiiiii   |  0   |   0    |
    // | XOR      | R | 000000aaaaabbbbbccccc00000100110  |  0   |   0    |
    // | XORI     | I | 001110aaaaabbbbbiiiiiiiiiiiiiiii   |  0   |   0    |
    // :----------+---+-----------------------------------+------+--------:
    // | Shift Instructions                                               |
    // :----------+---+-----------------------------------+------+--------:
    // | SLL      | R | 00000000000bbbbbccccchhhhh000000  |  0   |   0    |
    // | SLLV     | R | 000000aaaaabbbbbccccc00000000100  |  0   |   0    |
    // | SRA      | R | 00000000000bbbbbccccchhhhh000011  |  0   |   0    |
    // | SRAV     | R | 000000aaaaabbbbbccccc00000000111  |  0   |   0    |
    // | SRL      | R | 00000000000bbbbbccccchhhhh000010  |  0   |   0    |
    // | SRLV     | R | 000000aaaaabbbbbccccc00000000110  |  0   |   0    |
    // :----------+---+-----------------------------------+------+--------:
    // | Move Instructions                                                |
    // :----------+---+-----------------------------------+------+--------:
    // | MFHI     | R | 0000000000000000ccccc00000010000  |  0   |   0    |
    // | MFLO     | R | 0000000000000000ccccc00000010010  |  0   |   0    |
    // | MOVF     | R | 000000aaaaabbb00ccccc00000000001  |  0   |   0    |
    // | MOVN     | R | 000000aaaaabbbbbccccc00000001011  |  0   |   0    |
    // | MOVT     | R | 000000aaaaabbb01ccccc00000000001  |  0   |   0    |
    // | MOVZ     | R | 000000aaaaabbbbbccccc00000001010  |  0   |   0    |
    // | MTHI     | R | 000000aaaaa000000000000000010001  |  0   |   0    |
    // | MTLO     | R | 000000aaaaa000000000000000010011  |  0   |   0    |
    // :----------+---+-----------------------------------+------+--------:
    // | Sign-Extend Instructions                                         |
    // :----------+---+-----------------------------------+------+--------:
    // | SEB      | R | 01111100000bbbbbccccc10000100000  |  0   |   0    |
    // | SEH      | R | 01111100000bbbbbccccc11000100000  |  0   |   0    |
    // :----------+---+-----------------------------------+------+--------:
    // | Trap/Special Instructions                                        |
    // :----------+---+-----------------------------------+------+--------:
    // | BREAK    | R | 000000xxxxxxxxxxxxxxxxxxxx001101  |  0   |   0    |
    // | NOP      | R | 00000000000000000000000000000000  |  0   |   0    |
    // | SYSCALL  | R | 000000xxxxxxxxxxxxxxxxxxxx001100  |  0   |   0    |
    // '----------'---'-----------------------------------'------'--------'
    //---------------------------------------------------------------------------------------------
    // Seqeuntial Logic
    //---------------------------------------------------------------------------------------------
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            // Reset state
            id_Instruction <= {D{1'b0}};
            id_InstructionValid <= 1'b0;
            id_Immediate <= {I{1'b0}};
            id_a_adr <= {O{1'b0}};
            id_b_adr <= {O{1'b0}};
            id_c_adr <= {O{1'b0}};            
            id_ProgramCounter <= '0;
            id_Zero <= 1'b1;
            id_Jump <= 1'b0;
            id_Target <= {T{1'b0}};
            id_Branch <= 1'b0;
        end else begin
            if (rd_Flush) begin
                // Flush the pipeline register.
                id_Instruction      <= {D{1'b0}};
                id_InstructionValid <= 1'b0;
                id_Immediate        <= {I{1'b0}};
                id_a_adr            <= {O{1'b0}};
                id_b_adr            <= {O{1'b0}};
                id_c_adr            <= {O{1'b0}};
                id_ProgramCounter   <= {A{1'b0}};
                id_Zero             <= 1'b1;
                id_Jump             <= 1'b0;
                id_Target           <= {T{1'b0}};
                id_Branch           <= 1'b0;
            end else if (!rd_Stall) begin
                // Normal operation, transfer inputs to outputs.
                id_Instruction <= if_Instruction;
                id_InstructionValid <= if_InstructionValid;
                id_Immediate <= if_Instruction[`IMMEDIATE_LOC];
                id_a_adr <= if_Instruction[`A_LOC];
                id_b_adr <= if_Instruction[`B_LOC];
                // RegDst mux: R-type writes to rd [15:11]; I-type writes to rt [20:16]; JAL writes to $ra
                case (if_Op)
                    SPECIAL, SPECIAL2: id_c_adr <= if_Instruction[`C_LOC];  // rd field
                    JAL:               id_c_adr <= 5'd31;                   // $ra
                    default:           id_c_adr <= if_Instruction[`B_LOC];  // rt field (I-type)
                endcase
                id_ProgramCounter   <= if_ProgramCounter;
                id_Zero <= if_Instruction == 32'b0 ? 1'b1 : 1'b0;
                id_Jump <= (if_Op == J) ||
                           (if_Op == JAL) ||
                           ((if_Op == SPECIAL) && (if_Func == JR)) ||
                           ((if_Op == SPECIAL) && (if_Func == JALR)) ? 1'b1 : 1'b0;
                id_Target <= if_Instruction[`TARGET_LOC];
                id_Branch <= (if_Op == BEQ)   ||
                             (if_Op == BNE)   ||
                             (if_Op == BLEZ)  ||
                             (if_Op == BGTZ)  ||
                             (if_Op == REGIMM)||  // BGEZ, BLTZ, BGEZAL, BLTZAL
                             (if_Op == BEQL)  ||
                             (if_Op == BNEL)  ||
                             (if_Op == BLEZL) ||
                             (if_Op == BGTZL) ? 1'b1 : 1'b0;
            end
        end
    end



endmodule : InstructionDecoder
`default_nettype wire
