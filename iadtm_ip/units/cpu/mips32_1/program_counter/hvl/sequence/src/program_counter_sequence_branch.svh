// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // Branch target: branch_pc + (sign_extend(offset) << 2)
        //-------------------------------------------------------------------------
        `uvm_do_with(item, {jump == 1'b0; branch_pc == 32'hBFC0_0004; instruction[15:0] == 16'h0000;})   // zero offset
        `uvm_do_with(item, {jump == 1'b0; branch_pc == 32'hBFC0_0004; instruction[15:0] == 16'h0001;})   // +4
        `uvm_do_with(item, {jump == 1'b0; branch_pc == 32'hBFC0_0004; instruction[15:0] == 16'h7FFF;})   // largest forward
        `uvm_do_with(item, {jump == 1'b0; branch_pc == 32'hBFC0_0004; instruction[15:0] == 16'h8000;})   // largest backward
        `uvm_do_with(item, {jump == 1'b0; branch_pc == 32'hBFC0_0004; instruction[15:0] == 16'hFFFF;})   // -4
        `uvm_do_with(item, {jump == 1'b0; branch_pc == 32'hFFFF_FFFC; instruction[15:0] == 16'h0001;})   // wraps to 0
        `uvm_do_with(item, {jump == 1'b0; branch_pc == 32'h0000_0000; instruction[15:0] == 16'hFFFF;})   // wraps to 0xFFFFFFFC
        repeat(T) `uvm_do_with(item, {jump == 1'b0;})
