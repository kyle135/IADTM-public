        //-------------------------------------------------------------------------
        // Branch Instruction Decode Tests
        // Verify: id_Branch=1 for all branch instructions
        //-------------------------------------------------------------------------
        // BEQ: OpCode=000100
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h04; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd1; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd2; Instruction.i_instruction.instruction_fields.Immediate == 16'h0010; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // BNE: OpCode=000101
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h05; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd3; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd4; Instruction.i_instruction.instruction_fields.Immediate == 16'hFFF0; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // BLEZ: OpCode=000110
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h06; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd5; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd0; Instruction.i_instruction.instruction_fields.Immediate == 16'h0020; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // BGTZ: OpCode=000111
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h07; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd6; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd0; Instruction.i_instruction.instruction_fields.Immediate == 16'h0030; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // REGIMM/BGEZ: OpCode=000001, rt=00001
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h01; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd7; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd1; Instruction.i_instruction.instruction_fields.Immediate == 16'h0040; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // REGIMM/BLTZ: OpCode=000001, rt=00000
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h01; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd8; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd0; Instruction.i_instruction.instruction_fields.Immediate == 16'h0050; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // BEQL: OpCode=010100
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h14; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd9; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd10; Instruction.i_instruction.instruction_fields.Immediate == 16'h0060; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // BNEL: OpCode=010101
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h15; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd11; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd12; Instruction.i_instruction.instruction_fields.Immediate == 16'h0070; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // Non-branch instruction: verify id_Branch=0
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h20; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // Random branch instructions
        repeat(T) `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode inside {6'h04, 6'h05, 6'h06, 6'h07, 6'h01, 6'h14, 6'h15, 6'h16, 6'h17}; rd_Stall == 1'b0; rd_Flush == 1'b0;})
