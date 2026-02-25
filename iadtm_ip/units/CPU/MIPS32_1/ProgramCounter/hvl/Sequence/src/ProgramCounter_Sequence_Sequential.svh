        //-------------------------------------------------------------------------
        // Sequential PC Increment Tests (PC = PC + 4)
        // No branch, no jump — PC should increment by 4 each cycle
        //-------------------------------------------------------------------------
        // Multiple sequential increments from reset vector
        repeat(T) `uvm_do_with(item, {Jump == 1'b0; Branch == 1'b0;})

        // Sequential with various instruction patterns (should still just +4)
        `uvm_do_with(item, {Instruction == 32'hDEAD_BEEF; Jump == 1'b0; Branch == 1'b0;})
        `uvm_do_with(item, {Instruction == 32'h0000_0000; Jump == 1'b0; Branch == 1'b0;})
        `uvm_do_with(item, {Instruction == 32'hFFFF_FFFF; Jump == 1'b0; Branch == 1'b0;})
        `uvm_do_with(item, {Instruction == 32'h8000_0000; Jump == 1'b0; Branch == 1'b0;})

        // Branch=0, Zero=1: should NOT branch (Branch flag is 0)
        repeat(T) `uvm_do_with(item, {Jump == 1'b0; Branch == 1'b0; Zero == 1'b1;})

        // Branch=1, Zero=0: should NOT branch (condition not met)
        repeat(T) `uvm_do_with(item, {Jump == 1'b0; Branch == 1'b1; Zero == 1'b0;})
