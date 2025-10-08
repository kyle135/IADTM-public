



        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x1A | DIV (Divide with overflow)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    DIV  a, b
        // [Operation]   Lo = GPR[a] / GPR[b]; Hi = GPR[a] % GPR[b]
        // [Description] The 32-bit word value in GPR[a] is divided by the 32-bit
        // value in GPR[b], treating both operands as signed values.
        // The 32-bit quotient is placed into special ALULoOut and the 32-bit
        // remainder is placed into special ALU Hi Out.
        // No arithmetic exception occurs under any circumstances.
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIV_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIV_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIV_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIV_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIV_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIV_FUNC;})
        // Divide (with overflow)
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  | R2  | 0x0 | 0x0 | 0x1B | DIVU (Divide Unsigned)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    DIVU    a, b
        // [Operation]   Lo = GPR[a] / GPR[b]; Hi = GPR[a] % GPR[b]
        // [Description] Divide register GPR[a] by register GPR[b]. Leave the
        // quotient in register lo and the remainder in register hi. Note that
        // if an operand is negative, the remainder is unspecified by the MIPS
        // architecture.
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == DIVU_OP; Instruction.r_instruction.instruction_fields.FuncCode == DIVU_FUNC;})
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x18 | MADD (Multiply and Add)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    MADD a, b
        // [Operation]   (Hi,Lo) += GPR[a] * GPR[b]
        // [Description]
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADD_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADD_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADD_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADD_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADD_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADD_FUNC;})
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x18 | MADDU (Multiply and Add Unsgined)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    MADDU	a, b
        // [Operation]   (SPR[h],SPR[l]) += GPR[a] * GPR[b]
        // [Description]
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MADDU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MADDU_FUNC;})
        //---------------------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x1C |  a  |  b  |  c  | 0x0 | 0x04 | MSUB (Multiply and Subtract Word to Hi,Lo)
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
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; Instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; Instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; Instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; Instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MSUB_OP; Instruction.r_instruction.instruction_fields.FuncCode == MSUB_FUNC;})
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  |  c  | 0x0 | 0x18 | MUL (Multiply)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    MUL		c, a, b
        // [Operation]   GPR[c] = GPR[a] * GPR[b]
        // [Description]
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MUL_OP; Instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MUL_OP; Instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MUL_OP; Instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MUL_OP; Instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MUL_OP; Instruction.r_instruction.instruction_fields.FuncCode == MUL_FUNC;})
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | x00 |  a  |  b  | 0x0 | 0x0 | 0x18 | MULT (Multiply)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]   MULT a, b
        // [Operation]  (Hi,Lo) = GPR[a] * GPR[b]
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULT_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULT_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULT_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULT_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULT_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULT_FUNC;})
        // MULTU    Multiply Unsigned Word
        //-----------------------------------------------------------------------
        //    31 26 25 21 20 16 15 11 10  6 5    0
        //   .-----.-----.-----.-----.-----.------.
        // R | 0x0 |  a |   b  | 0x0 | 0x0 | 0x19 |  MULTU (Multiply Unsigned)
        //   '-----'-----'-----'-----'-----'------'
        //     |6|   |5|   |5|   |5|   |5|   |6|
        // [Assembly]    MULTU	a, b
        // [Operation]   (Hi,Lo) = GPR[a] * GPR[b]
        // [Description] Multiply registers GRP[a] and GPR[b]. Leave the low-
        // order word of the product in register lo and the high-order word in
        // register hi.        
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'h0000_0000};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC; GPR_a == {32'h0000_0000}; GPR_b == {32'hFFFF_FFFF};})
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC; GPR_a == {32'hFFFF_FFFF}; GPR_b == {32'hFFFF_FFFF};})
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == MULTU_OP; Instruction.r_instruction.instruction_fields.FuncCode == MULTU_FUNC;})
