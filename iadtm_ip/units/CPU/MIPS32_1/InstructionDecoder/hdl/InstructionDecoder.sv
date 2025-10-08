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

    import MIPS32_1_hdl_pkg::*;

    //---------------------------------------------------------------------------------------------
    // Local Signals
    //---------------------------------------------------------------------------------------------
    Op_t if_Op;
    Func_t if_Func;


    //---------------------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //---------------------------------------------------------------------------------------------
    // assign if_Op   = Op_t'(if_Instruction[`OP_LOC]);
    // assign if_Func = Func_t'(if_Instruction[`FUNC_LOC]);
    assign if_Flush = rd_Flush;
    assign if_Stall = rd_Stall;

    // .--------.----------------------------------.------.--------.-----------.----------.----------.---------.----------.------.---------.---------.-------------.-------.-------.
    // | Inst.  | Structure                        | Jump | Branch | Immediate | Unsigned | RegWrite | MemRead | MemWrite | IorD | IRWrite | PCWrite | PCWriteCond | Op    | Funct |
    // :--------+----------------------------------+------+--------+-----------+----------+----------+---------+----------+------+---------+---------+-------------+-------+-------:
    // | ADD    | 000000aaaaabbbbbccccc00000100000 |  0   |   0    |     0     |    0     |    1     |   0     |    0     |      | None    | PC_Write |             | Add   | Add   |
    // | ADDI   | 001000aaaaabbbbbiiiiiiiiiiiiiiii |  0   |   0    |     1     |    0     |          |         |          |      | None    | PC_Write |             | Add   | N/A   |
    // | ADDIU  | 001001aaaaabbbbbiiiiiiiiiiiiiiii |  0   |   0    |     1     |    1     |          |         |          |      | None    |    0     |             | Add   | N/A   |    
    // | ADDU   | 000000aaaaabbbbbccccc00000100001 |  0   |   0    |     0     |    1     |          |         |          |      |    0    |    0     |             | Add   | Add   |
    // | AND    | 000000aaaaabbbbbccccc00000100100 |  0   |   0    |     0     |    0     |          |    0    |    0     |      |
    // | ANDI   | 001100aaaaabbbbbIIIIIIIIIIIIIIII |  0   |   0    |     1     |    0     |    0     |         |          |      |
    // | BEQ    | 000100aaaaabbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | BGEZ   | 000001aaaaa00001OOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | BGEZAL |                                  |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | BGTZ   | 000111aaaaa00000OOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | BLEZ   | 000110aaaaa00000OOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | BLTZ   | 000001aaaaa00000OOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | BLTZAL |                                  |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | BNE    | 000101aaaaabbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | BREAK  | 000000cccccccccccccccccccc001101 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | CLZ    | 011100aaaaabbbbbccccc00000100000 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | CLO    | 011100aaaaabbbbbccccc00000100001 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | DIV    | 000000aaaaabbbbb0000000000011010 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | DIVU   | 000000aaaaabbbbb0000000000011011 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |        
    // | LB     | 100000bbbbbbbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | LBU    | 100100bbbbbbbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | LH     | 100001bbbbbbbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | LHU    | 100101bbbbbbbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | LL     | 110000          IIIIIIIIIIIIIIII |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | LUI    | 00111100000bbbbbIIIIIIIIIIIIIIII |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | LW     | 101000bbbbbbbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | LWR    | 100110aaaaabbbbboooooooooooooooo |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | LWL    | 100010aaaaabbbbboooooooooooooooo |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MADD   | 011100aaaaabbbbb0000000000000000 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MADDU  | 011100aaaaabbbbb0000000000000001 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MFHI   | 0000000000000000ccccc00000010000 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MTLO   | 000000aaaaa000000000000000010001 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |        
    // | MFLO   | 0000000000000000ccccc00000010010 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MOVF   |                                  |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MOVZ   | 000000aaaaabbbbbccccc00000001010 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MOVT   |                                  |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | MOVN   | 000000aaaaabbbbbccccc00000001011 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MSUB   | 011100aaaaabbbbb0000000000000100 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MSUBU  | 011100aaaaabbbbb0000000000000101 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MTHI   | 000000aaaaa000000000000000010011 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MUL    | 011100aaaaabbbbbccccc00000000010 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MULT   | 000000aaaaabbbbb0000000000011000 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | MULTU  | 000000aaaaabbbbb0000000000011001 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | NOP    | 00000000000000000000000000000000 |  0   |   0    |     0     |   0      |    0     |   0     |   0      |  0   |    0    |    0    |             |       |          |
    // | NOR    | 000000aaaaabbbbbccccc00000100111 |  0   |   0    |     0     |    0     |          |         |          |      |
    // | OR     | 000000aaaaabbbbbccccc00000100101 |  0   |   0    |     0     |    0     |          |         |          |      |
    // | ORI    | 001101aaaaabbbbbIIIIIIIIIIIIIIII |  0   |   0    |     1     |    0     |    0     |         |          |      |
    // | SB     | 101000bbbbbbbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SEB    | 01111100000bbbbbccccc10000100000 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SEH    | 01111100000bbbbbccccc11000100000 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | SH     | 101001bbbbbbbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SLL    | 00000000000bbbbbcccccaaaaa000000 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SLLV   | 000000aaaaabbbbbccccc00000000100 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SLT    | 000000aaaaabbbbbccccc00000101010 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SLTI   | 001010aaaaabbbbbIIIIIIIIIIIIIIII |  0   |   0    |     1     |    0     |    1     |    0    |    0     |   0  |    0    |    0    |             |       |          |
    // | SLTIU  | 001011aaaaabbbbbIIIIIIIIIIIIIIII |  0   |   0    |     1     |    0     |    1     |    0    |    0     |   0  |    0    |    0    |             |       |          |    
    // | SLTU   | 000000aaaaabbbbbccccc00000101011 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SRL    | 00000000000bbbbbcccccaaaaa000010 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SRA    | 00000000000bbbbbcccccaaaaa000011 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SRLV   | 000000aaaaabbbbbccccc00000000110 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | SRAV   | 000000aaaaabbbbbccccc00000000111 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | SW     | 101011bbbbbbbbbbOOOOOOOOOOOOOOOO |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SWL    | 101010          IIIIIIIIIIIIIIII |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SWR    | 101110          IIIIIIIIIIIIIIII |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          | 
    // | SUB    | 000000aaaaabbbbbccccc00000100010 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | SUBU   | 000000aaaaabbbbbccccc00000100011 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | J      | 000010AAAAAAAAAAAAAAAAAAAAAAAAAA |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | JAL    | 000011AAAAAAAAAAAAAAAAAAAAAAAAAA |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | JALR   | 000000aaaaa00000ccccchhhhh001001 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |
    // | JR     | 000000aaaaa0000000000hhhhh001000 |  0   |   0    |     0     |          |          |         |          |      |    0    |    0    |             |       |          |    
    // | XOR    | 000000aaaaabbbbbccccc00000100110 |  0   |   0    |     0     |    0     |          |         |          |      |        
    // | XORI   | 001110aaaaabbbbbIIIIIIIIIIIIIIII |  0   |   0    |     1     |    0     |    0     |         |          |      |    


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
            id_Target <= 26'b0;
            id_Branch <= 1'b0;            
            // id_Op   <= SPECIAL;
            // id_Func <= NONE;
        end else begin
            if (rd_Flush) begin
                // Flush the pipeline register.
                id_Instruction <= '0;
                id_InstructionValid <= 1'b0;
                id_Immediate <= {I{1'b0}};
                id_a_adr <= {O{1'b0}};
                id_b_adr <= {O{1'b0}};
                id_c_adr <= {O{1'b0}};                                
                id_ProgramCounter   <= '0;                
                id_Zero <= 1'b1;
                id_Jump <= 1'b0;
                id_Target <= 26'b0;
                id_Branch <= 1'b0;
                // id_Op   <= SPECIAL;
                // id_Func <= NONE;
            end else if (!rd_Stall) begin
                // Normal operation, transfer inputs to outputs.
                id_Instruction <= if_Instruction;
                id_InstructionValid <= if_InstructionValid;
                id_Immediate <= if_Instruction[`IMMEDIATE_LOC];
                id_a_adr <= if_Instruction[`A_LOC];
                id_b_adr <= if_Instruction[`B_LOC];
                id_c_adr <= if_Instruction[`C_LOC];
                id_ProgramCounter   <= if_ProgramCounter;
                id_Zero <= if_Instruction == 32'b0 ? 1'b1 : 1'b0;
                id_Jump <= (if_Op == J) ||
                           (if_Op == JAL) ||
                           ((if_Op == SPECIAL) && (if_Func == JR)) ||
                           ((if_Op == SPECIAL) && (if_Func == JALR)) ? 1'b1 : 1'b0;
                id_Target <= if_Instruction[`TARGET_LOC];
                id_Branch <= (if_Op == BEQ)  ||
                             (if_Op == BNE)  ||
                             (if_Op == BLEZ) ||
                             (if_Op == BGTZ) ? 1'b1 : 1'b0;
                // id_Op   <= if_Op;
                // id_Func <= if_Func;
            end
        end
    end



endmodule : InstructionDecoder
`default_nettype wire
