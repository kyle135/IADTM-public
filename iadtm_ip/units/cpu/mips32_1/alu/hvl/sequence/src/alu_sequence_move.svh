// Author: Kyle D. Gilsdorf
//--------------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 001010 | MOVZ
// R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 001011 | MOVN
//   '--------'-------'-------'-------'-------'--------'
//      |6|      |5|     |5|     |5|     |5|      |6|
// [Assembly]     MOVZ c, a, b        MOVN c, a, b
// [Operation]    if GPR[b] = 0 (MOVZ), or GPR[b] != 0 (MOVN), then GPR[c] <- GPR[a]
// Each condition both holding and failing, then random values (GPR[b] is rarely zero).
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MOVZ_OP; instruction.r_instruction.instruction_fields.FuncCode == MOVZ_FUNC; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MOVZ_OP; instruction.r_instruction.instruction_fields.FuncCode == MOVZ_FUNC; gpr_b == 32'h0000_0001;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MOVZ_OP; instruction.r_instruction.instruction_fields.FuncCode == MOVZ_FUNC; gpr_b == 32'h8000_0000;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MOVZ_OP; instruction.r_instruction.instruction_fields.FuncCode == MOVZ_FUNC;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MOVN_OP; instruction.r_instruction.instruction_fields.FuncCode == MOVN_FUNC; gpr_b == 32'h0000_0000;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MOVN_OP; instruction.r_instruction.instruction_fields.FuncCode == MOVN_FUNC; gpr_b == 32'h0000_0001;})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MOVN_OP; instruction.r_instruction.instruction_fields.FuncCode == MOVN_FUNC; gpr_b == 32'h8000_0000;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MOVN_OP; instruction.r_instruction.instruction_fields.FuncCode == MOVN_FUNC;})
//--------------------------------------------------------------------------------
//    31    26 25   21 20   16 15   11 10    6 5      0
//   .--------.-------.-------.-------.-------.--------.
// R | 000000 | 00000 | 00000 | ccccc | 00000 | 010000 | MFHI    GPR[c] <- Hi
// R | 000000 | aaaaa | 00000 | 00000 | 00000 | 010001 | MTHI    Hi <- GPR[a]
// R | 000000 | 00000 | 00000 | ccccc | 00000 | 010010 | MFLO    GPR[c] <- Lo
// R | 000000 | aaaaa | 00000 | 00000 | 00000 | 010011 | MTLO    Lo <- GPR[a]
//   '--------'-------'-------'-------'-------'--------'
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MFHI_OP; instruction.r_instruction.instruction_fields.FuncCode == MFHI_FUNC;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MTHI_OP; instruction.r_instruction.instruction_fields.FuncCode == MTHI_FUNC;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MFLO_OP; instruction.r_instruction.instruction_fields.FuncCode == MFLO_FUNC;})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MTLO_OP; instruction.r_instruction.instruction_fields.FuncCode == MTLO_FUNC;})
