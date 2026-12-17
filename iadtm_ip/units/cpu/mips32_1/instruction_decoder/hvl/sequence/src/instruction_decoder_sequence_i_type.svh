// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // I-Type instruction Decode Tests
        // Format: {OpCode[31:26], rs[25:21], rt[20:16], Immediate[15:0]}
        //-------------------------------------------------------------------------
        // ADDI: OpCode=001000
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h08; instruction.i_instruction.instruction_fields.register_address_a == 5'd1; instruction.i_instruction.instruction_fields.register_address_b == 5'd2; instruction.i_instruction.instruction_fields.immediate == 16'h00FF; rd_stall == 1'b0; rd_flush == 1'b0;})
        // ADDIU: OpCode=001001
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h09; instruction.i_instruction.instruction_fields.register_address_a == 5'd3; instruction.i_instruction.instruction_fields.register_address_b == 5'd4; instruction.i_instruction.instruction_fields.immediate == 16'hFFFF; rd_stall == 1'b0; rd_flush == 1'b0;})
        // ANDI: OpCode=001100
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h0C; instruction.i_instruction.instruction_fields.register_address_a == 5'd5; instruction.i_instruction.instruction_fields.register_address_b == 5'd6; instruction.i_instruction.instruction_fields.immediate == 16'hABCD; rd_stall == 1'b0; rd_flush == 1'b0;})
        // ORI: OpCode=001101
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h0D; instruction.i_instruction.instruction_fields.register_address_a == 5'd7; instruction.i_instruction.instruction_fields.register_address_b == 5'd8; instruction.i_instruction.instruction_fields.immediate == 16'h1234; rd_stall == 1'b0; rd_flush == 1'b0;})
        // XORI: OpCode=001110
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h0E; instruction.i_instruction.instruction_fields.register_address_a == 5'd9; instruction.i_instruction.instruction_fields.register_address_b == 5'd10; instruction.i_instruction.instruction_fields.immediate == 16'h5678; rd_stall == 1'b0; rd_flush == 1'b0;})
        // SLTI: OpCode=001010
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h0A; instruction.i_instruction.instruction_fields.register_address_a == 5'd11; instruction.i_instruction.instruction_fields.register_address_b == 5'd12; instruction.i_instruction.instruction_fields.immediate == 16'h8000; rd_stall == 1'b0; rd_flush == 1'b0;})
        // SLTIU: OpCode=001011
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h0B; instruction.i_instruction.instruction_fields.register_address_a == 5'd13; instruction.i_instruction.instruction_fields.register_address_b == 5'd14; instruction.i_instruction.instruction_fields.immediate == 16'h0001; rd_stall == 1'b0; rd_flush == 1'b0;})
        // LUI: OpCode=001111 (rs=00000)
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h0F; instruction.i_instruction.instruction_fields.register_address_a == 5'd0;  instruction.i_instruction.instruction_fields.register_address_b == 5'd15; instruction.i_instruction.instruction_fields.immediate == 16'hDEAD; rd_stall == 1'b0; rd_flush == 1'b0;})
        // LW: OpCode=100011
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h23; instruction.i_instruction.instruction_fields.register_address_a == 5'd29; instruction.i_instruction.instruction_fields.register_address_b == 5'd16; instruction.i_instruction.instruction_fields.immediate == 16'h0010; rd_stall == 1'b0; rd_flush == 1'b0;})
        // SW: OpCode=101011
        `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode == 6'h2B; instruction.i_instruction.instruction_fields.register_address_a == 5'd29; instruction.i_instruction.instruction_fields.register_address_b == 5'd17; instruction.i_instruction.instruction_fields.immediate == 16'h0020; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Random I-Type instructions (various opcodes)
        repeat(T) `uvm_do_with(item, {instruction.i_instruction.instruction_fields.opcode inside {6'h08, 6'h09, 6'h0A, 6'h0B, 6'h0C, 6'h0D, 6'h0E, 6'h0F, 6'h23, 6'h2B}; rd_stall == 1'b0; rd_flush == 1'b0;})
