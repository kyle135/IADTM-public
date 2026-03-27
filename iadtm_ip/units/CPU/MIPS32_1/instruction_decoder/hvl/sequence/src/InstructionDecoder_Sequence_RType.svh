        //-------------------------------------------------------------------------
        // R-Type Instruction Decode Tests
        // Format: {OpCode[31:26], rs[25:21], rt[20:16], rd[15:11], shamt[10:6], FuncCode[5:0]}
        //-------------------------------------------------------------------------
        // ADD: OpCode=SPECIAL(000000), FuncCode=100000
        // Verify: a_adr=rs, b_adr=rt, c_adr=rd, Immediate=rd|shamt|func, Jump=0, Branch=0
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h20; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd8;  Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd9;  Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd10; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // SUB: OpCode=SPECIAL(000000), FuncCode=100010
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h22; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd1;  Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd2;  Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd3;  rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // AND: OpCode=SPECIAL(000000), FuncCode=100100
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h24; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd4;  Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd5;  Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd6;  rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // OR: OpCode=SPECIAL(000000), FuncCode=100101
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h25; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd7;  Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd8;  Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd9;  rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // SLT: OpCode=SPECIAL(000000), FuncCode=101010
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h2A; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd10; Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd11; Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd12; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // SLL: OpCode=SPECIAL(000000), FuncCode=000000, ShiftAmount=5
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h00; Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd13; Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd14; Instruction.r_instruction.instruction_fields.ShiftAmount == 5'd5; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // NOP: All zeros
        `uvm_do_with(item, {Instruction == 32'h0000_0000; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // Random R-Type instructions
        repeat(T) `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; rd_Stall == 1'b0; rd_Flush == 1'b0;})
