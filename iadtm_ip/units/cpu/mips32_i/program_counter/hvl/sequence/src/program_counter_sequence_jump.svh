        //-------------------------------------------------------------------------
        // jump Tests (jump=1)
        // J:   PC = {PC[31:28], instruction[25:0], 2'b00}
        // JAL: PC = {PC[31:28], instruction[25:0], 2'b00} (same target calc)
        //-------------------------------------------------------------------------
        // J instruction: OpCode = J_OP (6'h02), target address
        `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] == 6'h02; instruction[25:0] == 26'h000_0100;})
        // J instruction: target = 0
        `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] == 6'h02; instruction[25:0] == 26'h000_0000;})
        // J instruction: max target
        `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] == 6'h02; instruction[25:0] == 26'h3FF_FFFF;})
        // JAL instruction: OpCode = JAL_OP (6'h03), target address
        `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] == 6'h03; instruction[25:0] == 26'h000_0200;})
        // JAL instruction: target = 0
        `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] == 6'h03; instruction[25:0] == 26'h000_0000;})
        // JAL instruction: max target
        `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] == 6'h03; instruction[25:0] == 26'h3FF_FFFF;})
        // jump with unrecognized opcode — should fall through to PC+4
        `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] != 6'h02; instruction[31:26] != 6'h03;})
        // Random J instructions
        repeat(T) `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] == 6'h02;})
        // Random JAL instructions
        repeat(T) `uvm_do_with(item, {jump == 1'b1; branch == 1'b0; instruction[31:26] == 6'h03;})
