// Author: Kyle D. Gilsdorf
//--------------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 101010 | SLT
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|      |6|         
// [Name]         Set Less Than
// [Assembly]     SLT c, a, b
// [Operation]    {GPR[c]} <- ($a < $b) ? 1 : 0
// [Description]  If $a is less than $b, $c is set to one. It gets zero otherwise.
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLT_OP; instruction.r_instruction.instruction_fields.FuncCode == SLT_FUNC;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15               0
//   .--------.-------.-------.------------------.
// I | 010010 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | SLTI
//   '--------'-------'-------'------------------'
//      |6|      |5|     |5|          |16|
// [Name]        Set on less than immediate (signed)
// [Assembly]    slti $t, $s, imm
// [Description] If GPR[a] is less than the sign extended immediate, GPR[b] is
// set to one. It gets zero otherwise.
// Operation:    If GPR[a] < imm GPR[b] = 1 else GPR[b] = 0;
repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == SLTI_OP;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15               0
//   .--------.-------.-------.------------------.
// I | 010011 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | SLTIU
//   '--------'-------'-------'------------------'
//      |6|      |5|     |5|          |16|
// [Name]        Set on less than immediate unsigned
// [Assembly]    sltiu $b, $a, imm
// [Description] If $a is less than the non-sign extended immediate, $b is set to
//               one. It gets zero otherwise.
// [Operation]   If $a < imm $b = 1 else $b = 0; (No Sign Extension)
repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == SLTIU_OP;})
//-----------------------------------------------------------------------------
// 
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00010 | 101011 | SLTU
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|      |6|      
// [Name]        Set on less than unsigned
// [Assembly]    sltiu $b, $a, imm
// [Description] If $a is less than $b, $c is set to one. It gets zero otherwise.
// [Assembly]    sltu $c, $a, $b
// [Operation]   If $a < $b $c = 1 else $c = 0;
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLTU_OP; instruction.r_instruction.instruction_fields.FuncCode == SLTU_FUNC;})

