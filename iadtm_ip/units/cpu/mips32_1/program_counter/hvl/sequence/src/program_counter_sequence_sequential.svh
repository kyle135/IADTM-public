        //-------------------------------------------------------------------------
        // Sequential PC Increment Tests (PC = PC + 4)
        // No branch, no jump — PC should increment by 4 each cycle
        //-------------------------------------------------------------------------
        // Multiple sequential increments from reset vector
        repeat(T) `uvm_do_with(item, {jump == 1'b0; branch == 1'b0;})

        // Sequential with various instruction patterns (should still just +4)
        `uvm_do_with(item, {instruction == 32'hDEAD_BEEF; jump == 1'b0; branch == 1'b0;})
        `uvm_do_with(item, {instruction == 32'h0000_0000; jump == 1'b0; branch == 1'b0;})
        `uvm_do_with(item, {instruction == 32'hFFFF_FFFF; jump == 1'b0; branch == 1'b0;})
        `uvm_do_with(item, {instruction == 32'h8000_0000; jump == 1'b0; branch == 1'b0;})

        // branch=0, zero=1: should NOT branch (branch flag is 0)
        repeat(T) `uvm_do_with(item, {jump == 1'b0; branch == 1'b0; zero == 1'b1;})

        // branch=1, zero=0: should NOT branch (condition not met)
        repeat(T) `uvm_do_with(item, {jump == 1'b0; branch == 1'b1; zero == 1'b0;})
