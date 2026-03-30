        //-------------------------------------------------------------------------
        // branch Taken Tests (branch=1, zero=1)
        // PC = PC + 4 + sign_extend(instruction[15:0]) << 2
        //-------------------------------------------------------------------------
        // Forward branch: positive offset (instruction[15]=0)
        `uvm_do_with(item, {branch == 1'b1; zero == 1'b1; jump == 1'b0; instruction[31:16] == 16'h0000; instruction[15:0] == 16'h0004;})
        // Forward branch: larger offset
        `uvm_do_with(item, {branch == 1'b1; zero == 1'b1; jump == 1'b0; instruction[31:16] == 16'h0000; instruction[15:0] == 16'h0100;})
        // Backward branch: negative offset (instruction[15]=1, sign extension)
        `uvm_do_with(item, {branch == 1'b1; zero == 1'b1; jump == 1'b0; instruction[31:16] == 16'h0000; instruction[15:0] == 16'hFFFC;})
        // Backward branch: small negative offset (-1)
        `uvm_do_with(item, {branch == 1'b1; zero == 1'b1; jump == 1'b0; instruction[31:16] == 16'h0000; instruction[15:0] == 16'hFFFF;})
        // branch with zero offset (PC = PC + 4 + 0 = PC + 4)
        `uvm_do_with(item, {branch == 1'b1; zero == 1'b1; jump == 1'b0; instruction[31:16] == 16'h0000; instruction[15:0] == 16'h0000;})
        // branch with maximum positive offset
        `uvm_do_with(item, {branch == 1'b1; zero == 1'b1; jump == 1'b0; instruction[31:16] == 16'h0000; instruction[15:0] == 16'h7FFF;})
        // branch with maximum negative offset
        `uvm_do_with(item, {branch == 1'b1; zero == 1'b1; jump == 1'b0; instruction[31:16] == 16'h0000; instruction[15:0] == 16'h8000;})
        // Random branch taken tests
        repeat(T) `uvm_do_with(item, {branch == 1'b1; zero == 1'b1; jump == 1'b0;})
