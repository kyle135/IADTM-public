        //-------------------------------------------------------------------------
        // Branch Taken Tests (Branch=1, Zero=1)
        // PC = PC + 4 + sign_extend(Instruction[15:0]) << 2
        //-------------------------------------------------------------------------
        // Forward branch: positive offset (Instruction[15]=0)
        `uvm_do_with(item, {Branch == 1'b1; Zero == 1'b1; Jump == 1'b0; Instruction[31:16] == 16'h0000; Instruction[15:0] == 16'h0004;})
        // Forward branch: larger offset
        `uvm_do_with(item, {Branch == 1'b1; Zero == 1'b1; Jump == 1'b0; Instruction[31:16] == 16'h0000; Instruction[15:0] == 16'h0100;})
        // Backward branch: negative offset (Instruction[15]=1, sign extension)
        `uvm_do_with(item, {Branch == 1'b1; Zero == 1'b1; Jump == 1'b0; Instruction[31:16] == 16'h0000; Instruction[15:0] == 16'hFFFC;})
        // Backward branch: small negative offset (-1)
        `uvm_do_with(item, {Branch == 1'b1; Zero == 1'b1; Jump == 1'b0; Instruction[31:16] == 16'h0000; Instruction[15:0] == 16'hFFFF;})
        // Branch with zero offset (PC = PC + 4 + 0 = PC + 4)
        `uvm_do_with(item, {Branch == 1'b1; Zero == 1'b1; Jump == 1'b0; Instruction[31:16] == 16'h0000; Instruction[15:0] == 16'h0000;})
        // Branch with maximum positive offset
        `uvm_do_with(item, {Branch == 1'b1; Zero == 1'b1; Jump == 1'b0; Instruction[31:16] == 16'h0000; Instruction[15:0] == 16'h7FFF;})
        // Branch with maximum negative offset
        `uvm_do_with(item, {Branch == 1'b1; Zero == 1'b1; Jump == 1'b0; Instruction[31:16] == 16'h0000; Instruction[15:0] == 16'h8000;})
        // Random branch taken tests
        repeat(T) `uvm_do_with(item, {Branch == 1'b1; Zero == 1'b1; Jump == 1'b0;})
