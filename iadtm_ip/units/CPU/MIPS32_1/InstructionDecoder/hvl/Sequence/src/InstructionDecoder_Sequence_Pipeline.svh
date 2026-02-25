        //-------------------------------------------------------------------------
        // Pipeline Control Tests (Stall / Flush)
        //-------------------------------------------------------------------------
        // Test Flush: drive a valid instruction, then flush
        // First drive a normal instruction
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h20; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd1; Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd2; Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd3; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // Now flush — all outputs should go to reset state
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h22; rd_Stall == 1'b0; rd_Flush == 1'b1;})
        // Drive another normal instruction to verify recovery from flush
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h24; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd4; Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd5; Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd6; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // Test Stall: drive a normal instruction then stall — outputs should hold
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h25; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd7; Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd8; Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd9; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // Stall — drive a different instruction but outputs should stay the same
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h20; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd20; Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd21; Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd22; rd_Stall == 1'b1; rd_Flush == 1'b0;})
        // Release stall
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h20; Instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd20; Instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd21; Instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd22; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // Test Flush priority over Stall: both asserted, flush should win
        `uvm_do_with(item, {Instruction.r_instruction.instruction_fields.OpCode == 6'b000000; Instruction.r_instruction.instruction_fields.FuncCode == 6'h20; rd_Stall == 1'b1; rd_Flush == 1'b1;})
