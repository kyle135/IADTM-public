// Author: Kyle D. Gilsdorf




        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x1A | DIV (divide with overflow)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    DIV  a, b
        // [Operation]   Lo = GPR[a] / GPR[b]; Hi = GPR[a] % GPR[b]
        // [Description] The 32-bit word value in GPR[a] is divided by the 32-bit
        // value in GPR[b], treating both operands as signed values.
        // The 32-bit quotient is placed into special ALULoOut and the 32-bit
        // remainder is placed into special alu Hi Out.
        // No arithmetic exception occurs under any circumstances.
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIV_OP; instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIV_OP; instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIV_OP; instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIV_OP; instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIV_OP; instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC;})
        // divide (with overflow)
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  | R2  | 0x0 | 0x0 | 0x1B | DIVU (divide Unsigned)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    DIVU    a, b
        // [Operation]   Lo = GPR[a] / GPR[b]; Hi = GPR[a] % GPR[b]
        // [Description] divide register GPR[a] by register GPR[b]. Leave the
        // quotient in register lo and the remainder in register hi. Note that
        // if an operand is negative, the remainder is unspecified by the MIPS
        // architecture.
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC;})
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x18 | MADD (multiply and add)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    MADD a, b
        // [Operation]   (Hi,Lo) += GPR[a] * GPR[b]
        // [Description]
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADD_OP; instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADD_OP; instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADD_OP; instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADD_OP; instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADD_OP; instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC;})
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x18 | MADDU (multiply and add Unsgined)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    MADDU	a, b
        // [Operation]   (SPR[h],SPR[l]) += GPR[a] * GPR[b]
        // [Description]
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC;})
        //---------------------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x1C |  a  |  b  |  c  | 0x0 | 0x04 | MSUB (multiply and Subtract Word to Hi,Lo)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]     MSUB  a, rb
        // [Operation]    (HI || LO) - (GPR[a] * GPR[b]
        // [Description] The 32-bit word value in GPR[a] is multiplied by the 32-
        // bit value in GPR[b], treating both operands as signed values, to
        // produce a 64-bit result. The product is subtracted from the 64-bit
        // concatenated values of HI and LO.. The most significant 32 bits of the
        // result are written into HI and the least signficant 32 bits are
        // written into LO. No arithmetic exception occurs under any circumstance.
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC;})
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  |  c  | 0x0 | 0x18 | MUL (multiply)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    MUL		c, a, b
        // [Operation]   GPR[c] = GPR[a] * GPR[b]
        // [Description]
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MUL_OP; instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MUL_OP; instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MUL_OP; instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MUL_OP; instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MUL_OP; instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC;})
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x18 | MULT (multiply)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]   MULT a, b
        // [Operation]  (Hi,Lo) = GPR[a] * GPR[b]
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULT_OP; instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULT_OP; instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULT_OP; instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULT_OP; instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULT_OP; instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC;})
        // MULTU    multiply Unsigned Word
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | 0x0 |  a |   b  | 0x0 | 0x0 | 0x19 |  MULTU (multiply Unsigned)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    MULTU	a, b
        // [Operation]   (Hi,Lo) = GPR[a] * GPR[b]
        // [Description] multiply registers GRP[a] and GPR[b]. Leave the low-
        // order word of the product in register lo and the high-order word in
        // register hi.        
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'h0000_0000};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC; gpr_a == {32'h0000_0000}; gpr_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC; gpr_a == {32'hFFFF_FFFF}; gpr_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC;})
