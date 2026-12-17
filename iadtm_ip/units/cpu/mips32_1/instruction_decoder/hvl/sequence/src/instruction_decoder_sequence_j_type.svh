// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // J-Type instruction Decode Tests
        // Format: {OpCode[31:26], Target[25:0]}
        // Verify: id_jump=1 for J/JAL, id_target=instruction[25:0]
        //-------------------------------------------------------------------------
        // J: OpCode=000010
        `uvm_do_with(item, {instruction.j_instruction.instruction_fields.opcode == 6'h02; instruction.j_instruction.instruction_fields.target_address == 26'h0000100; rd_stall == 1'b0; rd_flush == 1'b0;})
        `uvm_do_with(item, {instruction.j_instruction.instruction_fields.opcode == 6'h02; instruction.j_instruction.instruction_fields.target_address == 26'h3FFFFFF; rd_stall == 1'b0; rd_flush == 1'b0;})
        `uvm_do_with(item, {instruction.j_instruction.instruction_fields.opcode == 6'h02; instruction.j_instruction.instruction_fields.target_address == 26'h0000000; rd_stall == 1'b0; rd_flush == 1'b0;})
        // JAL: OpCode=000011
        `uvm_do_with(item, {instruction.j_instruction.instruction_fields.opcode == 6'h03; instruction.j_instruction.instruction_fields.target_address == 26'h0001000; rd_stall == 1'b0; rd_flush == 1'b0;})
        `uvm_do_with(item, {instruction.j_instruction.instruction_fields.opcode == 6'h03; instruction.j_instruction.instruction_fields.target_address == 26'h2AAAAAA; rd_stall == 1'b0; rd_flush == 1'b0;})
        // JR: OpCode=SPECIAL(000000), FuncCode=001000
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h08; instruction.r_instruction.instruction_fields.register_address_a == 5'd31; rd_stall == 1'b0; rd_flush == 1'b0;})
        // JALR: OpCode=SPECIAL(000000), FuncCode=001001
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h09; instruction.r_instruction.instruction_fields.register_address_a == 5'd31; instruction.r_instruction.instruction_fields.register_address_c == 5'd31; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Random J-Type
        repeat(T) `uvm_do_with(item, {instruction.j_instruction.instruction_fields.opcode inside {6'h02, 6'h03}; rd_stall == 1'b0; rd_flush == 1'b0;})
