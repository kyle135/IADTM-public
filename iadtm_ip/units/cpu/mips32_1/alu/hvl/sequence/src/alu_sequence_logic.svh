// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100100 | AND
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|      |6|
// [Name]         AND
// [Assembly]     AND c, a, b
// [Operation]    GPR[c] ← GPR[a] AND GPR[b]
// [Description]  The contents of GPR[a] are combined with the contents of GPR[b]
// in a bitwise logical AND operation. The result is placed into GPR[c]
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == AND_OP; instruction.r_instruction.instruction_fields.FuncCode == AND_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == AND_OP; instruction.r_instruction.instruction_fields.FuncCode == AND_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == AND_OP; instruction.r_instruction.instruction_fields.FuncCode == AND_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == AND_OP; instruction.r_instruction.instruction_fields.FuncCode == AND_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == AND_OP; instruction.r_instruction.instruction_fields.FuncCode == AND_FUNC;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15               0
//   .--------.-------.-------.------------------.
// I | 001100 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ANDI
//   '--------'-------'-------'------------------'
//      |6|      |5|     |5|         |16|
// [Name]         ANDI
// [Assembly]     ANDI b, a, immediate
// [Operation]    GPR[c] ← GPR[a] AND zero_extend(immediate)
// [Description]  The 16-bit immediate is zero-extended to the left and
// combined with the contents of GPR rs in a bitwise logical AND operation. The
// result is placed into GPR[b]
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ANDI_OP; gpr_a == {32'h0000_0000}; instruction.i_instruction.instruction_fields.Immediate == {16'h0000};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ANDI_OP; gpr_a == {32'hFFFF_FFFF}; instruction.i_instruction.instruction_fields.Immediate == {16'h0000};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ANDI_OP; gpr_a == {32'h0000_0000}; instruction.i_instruction.instruction_fields.Immediate == {16'hFFFF};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ANDI_OP; gpr_a == {32'hFFFF_FFFF}; instruction.i_instruction.instruction_fields.Immediate == {16'hFFFF};})
repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ANDI_OP;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100111 | NOR
//   '--------'-------'-------'-------'-------'--------'
//       |6|     |5|     |5|     |5|     |5|     |6|
// [Name]         NOR
// [Assembly]     NOR c, a, b
// [Operation]    GPR[c] ← GPR[a] AND GPR[b]
// [Description]  The contents of GPR[a] are combined with the contents of GPR[b]
// in a bitwise logical AND operation. The result is placed into GPR[c]
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == NOR_OP; instruction.r_instruction.instruction_fields.FuncCode == NOR_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == NOR_OP; instruction.r_instruction.instruction_fields.FuncCode == NOR_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == NOR_OP; instruction.r_instruction.instruction_fields.FuncCode == NOR_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == NOR_OP; instruction.r_instruction.instruction_fields.FuncCode == NOR_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == NOR_OP; instruction.r_instruction.instruction_fields.FuncCode == NOR_FUNC;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100101 | OR
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|     |6|
// [Name]         OR
// [Assembly]     OR c, a, b
// [Operation]    GPR[c] ← GPR[a] OR GPR[b]
// [Description]  The contents of GPR[a] are combined with the contents of GPR[b]
// in a bitwise logical OR operation. The result is placed into GPR[c].
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == OR_OP; instruction.r_instruction.instruction_fields.FuncCode == OR_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == OR_OP; instruction.r_instruction.instruction_fields.FuncCode == OR_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == OR_OP; instruction.r_instruction.instruction_fields.FuncCode == OR_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == OR_OP; instruction.r_instruction.instruction_fields.FuncCode == OR_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == OR_OP; instruction.r_instruction.instruction_fields.FuncCode == OR_FUNC;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15               0
//   .--------.-------.-------.------------------.
// I | 001101 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | ORI
//   '--------'-------'-------'------------------'
//      |6|      |5|     |5|         |16|
// [Name]         ORI
// [Assembly]     ORI b, a, immediate
// [Operation]    GPR[c] ← GPR[a] OR zero_extend(immediate)
// [Description]  The 16-bit immediate is zero-extended to the left and combined
// with the contents of GPR[a] in a bitwise logical OR operation. The result is
// placed into GPR[b]
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ORI_OP; gpr_a == {32'h0000_0000}; instruction.i_instruction.instruction_fields.Immediate == {16'h0000};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ORI_OP; gpr_a == {32'hFFFF_FFFF}; instruction.i_instruction.instruction_fields.Immediate == {16'h0000};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ORI_OP; gpr_a == {32'h0000_0000}; instruction.i_instruction.instruction_fields.Immediate == {16'hFFFF};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ORI_OP; gpr_a == {32'hFFFF_FFFF}; instruction.i_instruction.instruction_fields.Immediate == {16'hFFFF};})
repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == ORI_OP;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 100110 | XOR
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|     |6|
// [Name]         XOR
// [Assembly]     XOR c, a, b
// [Operation]    GPR[c] ← GPR[a] XOR GPR[b]
// [Description]  Combine the contents of GPR[a] and GPR[b] in a bitwise logical
// Exclusive OR operation and place the result into GPR[c].
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == XOR_OP;  instruction.r_instruction.instruction_fields.FuncCode == XOR_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == XOR_OP;  instruction.r_instruction.instruction_fields.FuncCode == XOR_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'hFFFF_FFFF;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == XOR_OP;  instruction.r_instruction.instruction_fields.FuncCode == XOR_FUNC; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'hFFFF_FFFF;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == XOR_OP;  instruction.r_instruction.instruction_fields.FuncCode == XOR_FUNC; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'h0000_0000;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == XOR_OP; instruction.r_instruction.instruction_fields.FuncCode == XOR_FUNC;})
//-----------------------------------------------------------------------------
//    31    26 25   21 20   16 15               0
//   .--------.-------.-------.------------------.
// I | 001110 | aaaaa | bbbbb | iiiiiiiiiiiiiiii | XORI
//   '--------'-------'-------'------------------'
//      |6|      |5|     |5|         |16|
// [Name]         XORI
// [Assembly]     XORI b, a, immediate
// [Operation]    GPR[c] ← GPR[a] XOR zero_extend(immediate)
// [Description]  The 16-bit immediate is zero-extended to the left and combined
// with the contents of GPR[a] in a bitwise logical XOR operation. The result is
// placed into GPR[b]
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == XORI_OP; gpr_a == {32'h0000_0000}; instruction.i_instruction.instruction_fields.Immediate == {16'h0000};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == XORI_OP; gpr_a == {32'hFFFF_FFFF}; instruction.i_instruction.instruction_fields.Immediate == {16'h0000};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == XORI_OP; gpr_a == {32'h0000_0000}; instruction.i_instruction.instruction_fields.Immediate == {16'hFFFF};})
`uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == XORI_OP; gpr_a == {32'hFFFF_FFFF}; instruction.i_instruction.instruction_fields.Immediate == {16'hFFFF};})
repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.OpCode == XORI_OP;})
