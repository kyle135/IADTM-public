// Author: Kyle D. Gilsdorf
        //--------------------------------------------------------------------------------
        //    31    26 25   21 20   16 15   11 10    6 5      0
        //   .--------.-------.-------.-------.-------.--------.
        // R | 000000 | 00000 | bbbbb | ccccc | sssss | 000000 | SLL
        //   '--------'-------'-------'-------'-------'--------'
        //      |6|      |5|     |5|     |5|     |5|      |6|
        // [Name]        Shift Word Left Logical
        // [Assembly]    SLL c, b, s
        // [Operation]   GPR[c] = GPR[b] << s
        // [Description] The contents of GPR[b] are shifted left by s bits,
        // inserting zeros into the emptied bits. The result is placed in GPR[c].
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLL_OP; instruction.r_instruction.instruction_fields.FuncCode == SLL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd0;  gpr_b == 32'h0000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLL_OP; instruction.r_instruction.instruction_fields.FuncCode == SLL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1;  gpr_b == 32'h0000_0001;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLL_OP; instruction.r_instruction.instruction_fields.FuncCode == SLL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd16; gpr_b == 32'h0000_FFFF;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLL_OP; instruction.r_instruction.instruction_fields.FuncCode == SLL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd31; gpr_b == 32'h0000_0001;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLL_OP; instruction.r_instruction.instruction_fields.FuncCode == SLL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd31; gpr_b == 32'hFFFF_FFFF;})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLL_OP; instruction.r_instruction.instruction_fields.FuncCode == SLL_FUNC;})
        //--------------------------------------------------------------------------------
        //    31    26 25   21 20   16 15   11 10    6 5      0
        //   .--------.-------.-------.-------.-------.--------.
        // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 000100 | SLLV
        //   '--------'-------'-------'-------'-------'--------'
        //      |6|      |5|     |5|     |5|     |5|      |6|
        // [Name]        Shift Word Left Logical Variable
        // [Assembly]    SLLV c, b, a
        // [Operation]   GPR[c] = GPR[b] << GPR[a][4:0]
        // [Description] The contents of GPR[b] are shifted left by the number
        // specified in the low-order 5 bits of GPR[a]. The result is placed in GPR[c].
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SLLV_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'hFFFF_FFFF;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SLLV_FUNC; gpr_a == 32'h0000_0001; gpr_b == 32'h0000_0001;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SLLV_FUNC; gpr_a == 32'h0000_0010; gpr_b == 32'h0000_FFFF;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SLLV_FUNC; gpr_a == 32'h0000_001F; gpr_b == 32'h0000_0001;})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SLLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SLLV_FUNC;})
        //--------------------------------------------------------------------------------
        //    31    26 25   21 20   16 15   11 10    6 5      0
        //   .--------.-------.-------.-------.-------.--------.
        // R | 000000 | 00000 | bbbbb | ccccc | sssss | 000011 | SRA
        //   '--------'-------'-------'-------'-------'--------'
        //      |6|      |5|     |5|     |5|     |5|      |6|
        // [Name]        Shift Word Right Arithmetic
        // [Assembly]    SRA c, b, s
        // [Operation]   GPR[c] = GPR[b] >>> s (sign-extending)
        // [Description] The contents of GPR[b] are shifted right by s bits,
        // sign-extending the high-order bit. The result is placed in GPR[c].
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRA_OP; instruction.r_instruction.instruction_fields.FuncCode == SRA_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd0;  gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRA_OP; instruction.r_instruction.instruction_fields.FuncCode == SRA_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1;  gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRA_OP; instruction.r_instruction.instruction_fields.FuncCode == SRA_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd16; gpr_b == 32'hFFFF_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRA_OP; instruction.r_instruction.instruction_fields.FuncCode == SRA_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd31; gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRA_OP; instruction.r_instruction.instruction_fields.FuncCode == SRA_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd4;  gpr_b == 32'h7FFF_FFFF;})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRA_OP; instruction.r_instruction.instruction_fields.FuncCode == SRA_FUNC;})
        //--------------------------------------------------------------------------------
        //    31    26 25   21 20   16 15   11 10    6 5      0
        //   .--------.-------.-------.-------.-------.--------.
        // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 000111 | SRAV
        //   '--------'-------'-------'-------'-------'--------'
        //      |6|      |5|     |5|     |5|     |5|      |6|
        // [Name]        Shift Word Right Arithmetic Variable
        // [Assembly]    SRAV c, b, a
        // [Operation]   GPR[c] = GPR[b] >>> GPR[a][4:0] (sign-extending)
        // [Description] The contents of GPR[b] are shifted right by the number
        // specified in the low-order 5 bits of GPR[a], sign-extending the high-
        // order bit. The result is placed in GPR[c].
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRAV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRAV_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRAV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRAV_FUNC; gpr_a == 32'h0000_0001; gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRAV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRAV_FUNC; gpr_a == 32'h0000_001F; gpr_b == 32'hFFFF_FFFF;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRAV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRAV_FUNC; gpr_a == 32'h0000_0010; gpr_b == 32'h7FFF_FFFF;})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRAV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRAV_FUNC;})
        //--------------------------------------------------------------------------------
        //    31    26 25   21 20   16 15   11 10    6 5      0
        //   .--------.-------.-------.-------.-------.--------.
        // R | 000000 | 00000 | bbbbb | ccccc | sssss | 000010 | SRL
        //   '--------'-------'-------'-------'-------'--------'
        //      |6|      |5|     |5|     |5|     |5|      |6|
        // [Name]        Shift Word Right Logical
        // [Assembly]    SRL c, b, s
        // [Operation]   GPR[c] = GPR[b] >> s (zero-extending)
        // [Description] The contents of GPR[b] are shifted right by s bits,
        // inserting zeros into the emptied bits. The result is placed in GPR[c].
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd0;  gpr_b == 32'hFFFF_FFFF;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1;  gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd16; gpr_b == 32'hFFFF_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd31; gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd4;  gpr_b == 32'h0000_00FF;})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC;})
        //--------------------------------------------------------------------------------
        //    31    26 25   21 20   16 15   11 10    6 5      0
        //   .--------.-------.-------.-------.-------.--------.
        // R | 000000 | aaaaa | bbbbb | ccccc | 00000 | 000110 | SRLV
        //   '--------'-------'-------'-------'-------'--------'
        //      |6|      |5|     |5|     |5|     |5|      |6|
        // [Name]        Shift Word Right Logical Variable
        // [Assembly]    SRLV c, b, a
        // [Operation]   GPR[c] = GPR[b] >> GPR[a][4:0] (zero-extending)
        // [Description] The contents of GPR[b] are shifted right by the number
        // specified in the low-order 5 bits of GPR[a], inserting zeros. The
        // result is placed in GPR[c].
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; gpr_a == 32'h0000_0000; gpr_b == 32'hFFFF_FFFF;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; gpr_a == 32'h0000_0001; gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; gpr_a == 32'h0000_001F; gpr_b == 32'hFFFF_FFFF;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; gpr_a == 32'h0000_0010; gpr_b == 32'h0000_FFFF;})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC;})
        //--------------------------------------------------------------------------------
        //    31    26 25   21 20   16 15   11 10    6 5      0
        //   .--------.-------.-------.-------.-------.--------.
        // R | 000000 | 00001 | bbbbb | ccccc | sssss | 000010 | ROTR
        // R | 000000 | aaaaa | bbbbb | ccccc | 00001 | 000110 | ROTRV
        //   '--------'-------'-------'-------'-------'--------'
        // [Name]        Rotate Word Right (Variable), MIPS32 Release 2
        // [Operation]   GPR[c] = GPR[b] rotated right by s, or by GPR[a][4:0]
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd1; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd0; gpr_b == 32'h8000_0001;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd1; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1; gpr_b == 32'h0000_0001;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd1; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd4; gpr_b == 32'h1234_5678;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd1; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd16; gpr_b == 32'hFFFF_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd1; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd31; gpr_b == 32'h8000_0000;})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRL_OP; instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC; instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd1;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1; gpr_a == 32'h0000_0000; gpr_b == 32'hDEAD_BEEF;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1; gpr_a == 32'h0000_0001; gpr_b == 32'h0000_0001;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1; gpr_a == 32'h0000_0008; gpr_b == 32'h1234_5678;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1; gpr_a == 32'hFFFF_FFFF; gpr_b == 32'h8000_0000;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1; gpr_a == 32'h0000_0020; gpr_b == 32'hCAFE_F00D;})
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.OpCode == SRLV_OP; instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC; instruction.r_instruction.instruction_fields.ShiftAmount == 5'd1;})
