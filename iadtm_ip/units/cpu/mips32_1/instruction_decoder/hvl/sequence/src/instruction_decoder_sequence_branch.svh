// Author: Kyle D. Gilsdorf
// Restored from e7a9a0092 (it held only a placeholder since), names as in the sequence item.
        //-------------------------------------------------------------------------
        // Branch Instruction Decode Tests
        // Verify: id_Branch=1 for all branch instructions
        //-------------------------------------------------------------------------
        // BEQ: OpCode=000100
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h04; instruction.i_instruction.instruction_fields.register_address_a == 5'd1; instruction.i_instruction.instruction_fields.register_address_b == 5'd2; instruction.i_instruction.instruction_fields.immediate == 16'h0010; rd_stall == 1'b0; rd_flush == 1'b0;})
        // BNE: OpCode=000101
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h05; instruction.i_instruction.instruction_fields.register_address_a == 5'd3; instruction.i_instruction.instruction_fields.register_address_b == 5'd4; instruction.i_instruction.instruction_fields.immediate == 16'hFFF0; rd_stall == 1'b0; rd_flush == 1'b0;})
        // BLEZ: OpCode=000110
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h06; instruction.i_instruction.instruction_fields.register_address_a == 5'd5; instruction.i_instruction.instruction_fields.register_address_b == 5'd0; instruction.i_instruction.instruction_fields.immediate == 16'h0020; rd_stall == 1'b0; rd_flush == 1'b0;})
        // BGTZ: OpCode=000111
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h07; instruction.i_instruction.instruction_fields.register_address_a == 5'd6; instruction.i_instruction.instruction_fields.register_address_b == 5'd0; instruction.i_instruction.instruction_fields.immediate == 16'h0030; rd_stall == 1'b0; rd_flush == 1'b0;})
        // REGIMM/BGEZ: OpCode=000001, rt=00001
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h01; instruction.i_instruction.instruction_fields.register_address_a == 5'd7; instruction.i_instruction.instruction_fields.register_address_b == 5'd1; instruction.i_instruction.instruction_fields.immediate == 16'h0040; rd_stall == 1'b0; rd_flush == 1'b0;})
        // REGIMM/BLTZ: OpCode=000001, rt=00000
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h01; instruction.i_instruction.instruction_fields.register_address_a == 5'd8; instruction.i_instruction.instruction_fields.register_address_b == 5'd0; instruction.i_instruction.instruction_fields.immediate == 16'h0050; rd_stall == 1'b0; rd_flush == 1'b0;})
        // BEQL: OpCode=010100
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h14; instruction.i_instruction.instruction_fields.register_address_a == 5'd9; instruction.i_instruction.instruction_fields.register_address_b == 5'd10; instruction.i_instruction.instruction_fields.immediate == 16'h0060; rd_stall == 1'b0; rd_flush == 1'b0;})
        // BNEL: OpCode=010101
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h15; instruction.i_instruction.instruction_fields.register_address_a == 5'd11; instruction.i_instruction.instruction_fields.register_address_b == 5'd12; instruction.i_instruction.instruction_fields.immediate == 16'h0070; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Non-branch instruction: verify id_Branch=0
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h20; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Random branch instructions
        repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode inside {6'h04, 6'h05, 6'h06, 6'h07, 6'h01, 6'h14, 6'h15, 6'h16, 6'h17}; rd_stall == 1'b0; rd_flush == 1'b0;})
