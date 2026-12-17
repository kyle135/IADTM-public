// Author: Kyle D. Gilsdorf

//-----------------------------------------------------------------------------
//    31         26 25       21 20       16 15       11 10       6  5           0
//   .-------------.-----------.-----------.-----------.-----------.-------------.
// R | 0 0 0 0 0 0 | a a a a a | b b b b b | c c c c c | 0 0 0 0 0 | 1 0 0 0 0 1 |
//   '-------------'-----------'-----------'-----------'-----------'-------------'
//         |6|          |5|         |5|         |5|         |5|          |6|
//    31 26 25 21 20 16 15 11 10  6 5    0
//   .-----.-----.-----.-----.-----.------.
// R | x00 |  a  |  b  |  c  | 0x0 | 0x22 | CLO (Count Leading Ones)
//   '-----'-----'-----'-----'-----'------'
//     |6|   |5|   |5|   |5|   |5|    |6|
// [Assembly]    CLO  c, a
// [Operation]   GPR[c] = count_leading_ones(GPR[a])
// [Description] Bits 31..0 of GPR[a] are scanned from most significant
// to least significant bit. The number of leading ones is counted and
// the result is written to GPR[c]. If all of bits 31..0 were set in
// GPR[a], the result written to GPR[b] is 32.
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLO_OP; instruction.r_instruction.instruction_fields.FuncCode == CLO_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLO_OP; instruction.r_instruction.instruction_fields.FuncCode == CLO_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLO_OP; instruction.r_instruction.instruction_fields.FuncCode == CLO_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLO_OP; instruction.r_instruction.instruction_fields.FuncCode == CLO_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLO_OP; instruction.r_instruction.instruction_fields.FuncCode == CLO_FUNC;})
//-----------------------------------------------------------------------
//    31 26 25 21 20 16 15 11 10  6 5    0
//   .-----.-----.-----.-----.-----.------.
// R | x00 |  a  |  b  |  c  | 0x0 | 0x22 | CLZ (Count Leading zeros)
//   '-----'-----'-----'-----'-----'------'
//     |6|   |5|   |5|   |5|   |5|   |6|
// [Assembly]    CLZ  c, a
// [Operation]   GPR[c] = count_leading_zeros(GPR[a])
// [Description] Bits 31..0 of GPR[a] are scanned from most significant
// to least significant bit. The number of leading zeros is counted and
// the result is written to GPR[c]. If no bits were set in GPR[a], the
// result written to GPR[b] is 32.
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLZ_OP; instruction.r_instruction.instruction_fields.FuncCode == CLZ_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLZ_OP; instruction.r_instruction.instruction_fields.FuncCode == CLZ_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLZ_OP; instruction.r_instruction.instruction_fields.FuncCode == CLZ_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
`uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLZ_OP; instruction.r_instruction.instruction_fields.FuncCode == CLZ_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == CLZ_OP; instruction.r_instruction.instruction_fields.FuncCode == CLZ_FUNC;})