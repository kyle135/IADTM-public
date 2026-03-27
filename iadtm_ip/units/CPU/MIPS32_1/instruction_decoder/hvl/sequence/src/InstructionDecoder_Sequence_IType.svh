        //-------------------------------------------------------------------------
        // I-Type Instruction Decode Tests
        // Format: {OpCode[31:26], rs[25:21], rt[20:16], Immediate[15:0]}
        //-------------------------------------------------------------------------
        // ADDI: OpCode=001000
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h08; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd1; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd2; Instruction.i_instruction.instruction_fields.Immediate == 16'h00FF; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // ADDIU: OpCode=001001
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h09; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd3; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd4; Instruction.i_instruction.instruction_fields.Immediate == 16'hFFFF; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // ANDI: OpCode=001100
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h0C; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd5; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd6; Instruction.i_instruction.instruction_fields.Immediate == 16'hABCD; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // ORI: OpCode=001101
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h0D; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd7; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd8; Instruction.i_instruction.instruction_fields.Immediate == 16'h1234; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // XORI: OpCode=001110
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h0E; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd9; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd10; Instruction.i_instruction.instruction_fields.Immediate == 16'h5678; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // SLTI: OpCode=001010
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h0A; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd11; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd12; Instruction.i_instruction.instruction_fields.Immediate == 16'h8000; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // SLTIU: OpCode=001011
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h0B; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd13; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd14; Instruction.i_instruction.instruction_fields.Immediate == 16'h0001; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // LUI: OpCode=001111 (rs=00000)
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h0F; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd0;  Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd15; Instruction.i_instruction.instruction_fields.Immediate == 16'hDEAD; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // LW: OpCode=100011
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h23; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd29; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd16; Instruction.i_instruction.instruction_fields.Immediate == 16'h0010; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // SW: OpCode=101011
        `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode == 6'h2B; Instruction.i_instruction.instruction_fields.RegisterAddress_A == 5'd29; Instruction.i_instruction.instruction_fields.RegisterAddress_B == 5'd17; Instruction.i_instruction.instruction_fields.Immediate == 16'h0020; rd_Stall == 1'b0; rd_Flush == 1'b0;})
        // Random I-Type instructions (various opcodes)
        repeat(T) `uvm_do_with(item, {Instruction.i_instruction.instruction_fields.OpCode inside {6'h08, 6'h09, 6'h0A, 6'h0B, 6'h0C, 6'h0D, 6'h0E, 6'h0F, 6'h23, 6'h2B}; rd_Stall == 1'b0; rd_Flush == 1'b0;})
