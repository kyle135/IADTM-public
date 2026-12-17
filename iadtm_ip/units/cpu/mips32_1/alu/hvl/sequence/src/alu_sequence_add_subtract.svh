// Author: Kyle D. Gilsdorf

//--------------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100000 | ADD
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|      |6|
// [Name]         add Word (overflow)
// [Assembly]     ADD c, a, b
// [Operation]    {OF, GPR[c]} <- GPR[a] + GPR[b]
// [Description]  The 32-bit word value in GPR[a] is added to the 32-bit
// value in GPR[b] to produce a 32-bit result.
// • If the addition results in 32-bit 2’s complement arithmetic
//   overflow, the destination register is not modified and an Integer
//   Overflow exception occurs.
// • If the addition does not overflow, the 32-bit result is placed into
//   GPR[c].
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADD_OP; instruction.r_instruction.instruction_fields.FuncCode == ADD_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADD_OP; instruction.r_instruction.instruction_fields.FuncCode == ADD_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'hFFFF_FFFF;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADD_OP; instruction.r_instruction.instruction_fields.FuncCode == ADD_FUNC; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADD_OP; instruction.r_instruction.instruction_fields.FuncCode == ADD_FUNC; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'hFFFF_FFFF;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADD_OP; instruction.r_instruction.instruction_fields.FuncCode == ADD_FUNC;})
//---------------------------------------------------------------------
//    31    26 25   21 20   16 15               0
//   .--------.-------.-------.------------------.
// I | 001000 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ADDI
//   '--------'-------'-------'------------------'
//      |6|      |5|     |5|         |16|
// [Name]        add Immediate Signed Word
// [Assembly]    ADDI b, a, Imm16
// [Operation]   GPR[b] <- GPR[a] + {16{Imm16[15]}, Imm16[15:0]}
// [Description] The 16-bit immediate is sign-extended and added to the
// contents of general register GPR[a] to form a 32-bit result. The
// result is placed in general register GPR[b]. An overflow exception
// occurs if the two highest order carry-out bits differ
// (2’s-complement overflow). The destination register GPR[b] is not
// modified when an integer overflow exception occurs.
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDI_OP;  gpr_a == 32'h0000_0000; instruction.i_instruction.instruction_fields.Immediate == 16'h0000;})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDI_OP;  gpr_a == 32'h0000_0000; instruction.i_instruction.instruction_fields.Immediate == 16'hFFFF;})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDI_OP;  gpr_a == 32'hFFFF_FFFF; instruction.i_instruction.instruction_fields.Immediate == 16'h0000;})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDI_OP;  gpr_a == 32'hFFFF_FFFF; instruction.i_instruction.instruction_fields.Immediate == 16'hFFFF;})
repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDI_OP;})
//---------------------------------------------------------------------
//    31    26 25   21 20   16 15               0
//   .--------.-------.-------.------------------.
// I | 001001 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ADDIU
//   '--------'-------'-------'------------------'
//      |6|      |5|     |5|         |16|
// [Name]        add Immediate Unsigned Word
// [Assembly]    ADDIU
// [Operation]   GPR[b] <- GPR[a] + {16{Imm16[15]}, Imm16[15:0]}
// [Description] The 16-bit signed immediate is added to the 32-bit
// value in GPR[a] and the 32-bit arithmetic result is placed into GPR[b].
// No Integer Overflow exception occurs under any circumstances.
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDIU_OP;  gpr_a == 32'h0000_0000; instruction.i_instruction.instruction_fields.Immediate == 16'h0000;})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDIU_OP;  gpr_a == 32'h0000_0000; instruction.i_instruction.instruction_fields.Immediate == 16'hFFFF;})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDIU_OP;  gpr_a == 32'hFFFF_FFFF; instruction.i_instruction.instruction_fields.Immediate == 16'h0000;})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDIU_OP;  gpr_a == 32'hFFFF_FFFF; instruction.i_instruction.instruction_fields.Immediate == 16'hFFFF;})
repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ADDIU_OP;})
//---------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100001 | ADDU
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|     |6|
// [Name]        add Unsigned Word
// [Assembly]    ADDU   c, a, b
// [Operation]   GPR[c] = GPR[a] + GPR[b]
// [Description] The 32-bit word value in GPR[b] is added to the 32-bit
// value in GPR[a] and the 32-bit arithmetic result is placed into GPR[c].
// No Integer Overflow exception occurs under any circumstances.
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADDU_OP;  instruction.r_instruction.instruction_fields.FuncCode == ADDU_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADDU_OP;  instruction.r_instruction.instruction_fields.FuncCode == ADDU_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'hFFFF_FFFF;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADDU_OP;  instruction.r_instruction.instruction_fields.FuncCode == ADDU_FUNC; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADDU_OP;  instruction.r_instruction.instruction_fields.FuncCode == ADDU_FUNC; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'hFFFF_FFFF;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == ADDU_OP; instruction.r_instruction.instruction_fields.FuncCode == ADDU_FUNC;})
//--------------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100010 | SUB
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|      |5|    |5|    |5|       |6|
// [Name]        Subtraction with overflow
// [Assembly]    SUB  c, a, b
// [Operation]   GPR[c] = GPR[a] - GPR[b]
// [Description] The 32-bit word value in GPR[b] is subtracted from the
// 32-bit in GPR[a] to produce a 32-bit reuslt. If the subtraction
// results in 32-bit 2's complement arithmetic overflow, then the
// destination register is not modified and an Integer Overflow exception
// occurs. If it does not overflow, the 32-bit result is placed into
// GPR[c]
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUB_OP;   instruction.r_instruction.instruction_fields.FuncCode == SUB_FUNC;  gpr_a == 32'h0000_0000; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUB_OP;   instruction.r_instruction.instruction_fields.FuncCode == SUB_FUNC;  gpr_a == 32'h0000_0000; gpr_b == 32'hFFFF_FFFF;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUB_OP;   instruction.r_instruction.instruction_fields.FuncCode == SUB_FUNC;  gpr_a == 32'hFFFF_FFFF; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUB_OP;   instruction.r_instruction.instruction_fields.FuncCode == SUB_FUNC;  gpr_a == 32'hFFFF_FFFF; gpr_b == 32'hFFFF_FFFF;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUB_OP; instruction.r_instruction.instruction_fields.FuncCode == SUB_FUNC;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100011 | SUBU
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|      |6|
// [Name]//Subtraction Unsigned Word
// [Assembly]    SUBU c, a, b
// [Operation]   GPR[c] = GPR[a] - GPR[b]
// [Description] The 32-bit word value in GPR[b] is subtracted from the 32-bit
// value in GPR[a] and the 32-bit arithmetic result and placed into GPR[c].
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUBU_OP;  instruction.r_instruction.instruction_fields.FuncCode == SUBU_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUBU_OP;  instruction.r_instruction.instruction_fields.FuncCode == SUBU_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'hFFFF_FFFF;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUBU_OP;  instruction.r_instruction.instruction_fields.FuncCode == SUBU_FUNC; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUBU_OP;  instruction.r_instruction.instruction_fields.FuncCode == SUBU_FUNC; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'hFFFF_FFFF;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SUBU_OP; instruction.r_instruction.instruction_fields.FuncCode == SUBU_FUNC;})
