// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // R-Type instruction Decode Tests
        // Format: {OpCode[31:26], rs[25:21], rt[20:16], rd[15:11], shamt[10:6], FuncCode[5:0]}
        //-------------------------------------------------------------------------
        // ADD: OpCode=SPECIAL(000000), FuncCode=100000
        // Verify: a_adr=rs, b_adr=rt, c_adr=rd, Immediate=rd|shamt|func, jump=0, branch=0
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h20; instruction.r_instruction.instruction_fields.register_address_a == 5'd8;  instruction.r_instruction.instruction_fields.register_address_b == 5'd9;  instruction.r_instruction.instruction_fields.register_address_c == 5'd10; rd_stall == 1'b0; rd_flush == 1'b0;})
        // SUB: OpCode=SPECIAL(000000), FuncCode=100010
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h22; instruction.r_instruction.instruction_fields.register_address_a == 5'd1;  instruction.r_instruction.instruction_fields.register_address_b == 5'd2;  instruction.r_instruction.instruction_fields.register_address_c == 5'd3;  rd_stall == 1'b0; rd_flush == 1'b0;})
        // AND: OpCode=SPECIAL(000000), FuncCode=100100
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h24; instruction.r_instruction.instruction_fields.register_address_a == 5'd4;  instruction.r_instruction.instruction_fields.register_address_b == 5'd5;  instruction.r_instruction.instruction_fields.register_address_c == 5'd6;  rd_stall == 1'b0; rd_flush == 1'b0;})
        // OR: OpCode=SPECIAL(000000), FuncCode=100101
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h25; instruction.r_instruction.instruction_fields.register_address_a == 5'd7;  instruction.r_instruction.instruction_fields.register_address_b == 5'd8;  instruction.r_instruction.instruction_fields.register_address_c == 5'd9;  rd_stall == 1'b0; rd_flush == 1'b0;})
        // SLT: OpCode=SPECIAL(000000), FuncCode=101010
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h2A; instruction.r_instruction.instruction_fields.register_address_a == 5'd10; instruction.r_instruction.instruction_fields.register_address_b == 5'd11; instruction.r_instruction.instruction_fields.register_address_c == 5'd12; rd_stall == 1'b0; rd_flush == 1'b0;})
        // SLL: OpCode=SPECIAL(000000), FuncCode=000000, ShiftAmount=5
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; instruction.r_instruction.instruction_fields.func_code == 6'h00; instruction.r_instruction.instruction_fields.register_address_b == 5'd13; instruction.r_instruction.instruction_fields.register_address_c == 5'd14; instruction.r_instruction.instruction_fields.shift_amount == 5'd5; rd_stall == 1'b0; rd_flush == 1'b0;})
        // SPECIAL3 (Release 2, FEAT-051): EXT and INS write rt; BSHFL (SEB here) writes rd
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'h1F; instruction.r_instruction.instruction_fields.func_code == 6'h00; instruction.r_instruction.instruction_fields.register_address_a == 5'd3;  instruction.r_instruction.instruction_fields.register_address_b == 5'd4;  instruction.r_instruction.instruction_fields.register_address_c == 5'd7;  rd_stall == 1'b0; rd_flush == 1'b0;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'h1F; instruction.r_instruction.instruction_fields.func_code == 6'h04; instruction.r_instruction.instruction_fields.register_address_a == 5'd5;  instruction.r_instruction.instruction_fields.register_address_b == 5'd6;  instruction.r_instruction.instruction_fields.register_address_c == 5'd9;  rd_stall == 1'b0; rd_flush == 1'b0;})
        `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'h1F; instruction.r_instruction.instruction_fields.func_code == 6'h20; instruction.r_instruction.instruction_fields.register_address_a == 5'd0;  instruction.r_instruction.instruction_fields.register_address_b == 5'd11; instruction.r_instruction.instruction_fields.register_address_c == 5'd12; instruction.r_instruction.instruction_fields.shift_amount == 5'h10; rd_stall == 1'b0; rd_flush == 1'b0;})
        // NOP: All zeros
        `uvm_do_with(item, {instruction == 32'h0000_0000; rd_stall == 1'b0; rd_flush == 1'b0;})
        // Random R-Type instructions
        repeat(T) `uvm_do_with(item, {instruction.r_instruction.instruction_fields.opcode == 6'b000000; rd_stall == 1'b0; rd_flush == 1'b0;})
