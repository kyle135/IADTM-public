// Author: Kyle D. Gilsdorf
// Restored from e7a9a0092 (it held only a placeholder since), names as in the sequence item.
        //-------------------------------------------------------------------------
        // Pipeline Control Tests (Stall / Flush)
        //-------------------------------------------------------------------------
        // Test Flush: drive a valid instruction, then flush
        // First drive a normal instruction
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h20; instruction.r_instruction.instruction_fields.register_address_a == 5'd1; instruction.r_instruction.instruction_fields.register_address_b == 5'd2; instruction.r_instruction.instruction_fields.register_address_c == 5'd3; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Now flush — all outputs should go to reset state
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h22; rd_stall == 1'b0; rd_flush == 1'b1;})
        // Drive another normal instruction to verify recovery from flush
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h24; instruction.r_instruction.instruction_fields.register_address_a == 5'd4; instruction.r_instruction.instruction_fields.register_address_b == 5'd5; instruction.r_instruction.instruction_fields.register_address_c == 5'd6; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Test Stall: drive a normal instruction then stall — outputs should hold
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h25; instruction.r_instruction.instruction_fields.register_address_a == 5'd7; instruction.r_instruction.instruction_fields.register_address_b == 5'd8; instruction.r_instruction.instruction_fields.register_address_c == 5'd9; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Stall — drive a different instruction but outputs should stay the same
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h20; instruction.r_instruction.instruction_fields.register_address_a == 5'd20; instruction.r_instruction.instruction_fields.register_address_b == 5'd21; instruction.r_instruction.instruction_fields.register_address_c == 5'd22; rd_stall == 1'b1; rd_flush == 1'b0;})
        // Release stall
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h20; instruction.r_instruction.instruction_fields.register_address_a == 5'd20; instruction.r_instruction.instruction_fields.register_address_b == 5'd21; instruction.r_instruction.instruction_fields.register_address_c == 5'd22; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Test Flush priority over Stall: both asserted, flush should win
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h20; rd_stall == 1'b1; rd_flush == 1'b1;})
