// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // Jump target: J and JAL take {branch_pc[31:28], instr_index, 2'b00}; any
        // other jump (JR, JALR) takes jump_target
        //-------------------------------------------------------------------------
        `uvm_do_with(item, {jump == 1'b1; instruction[31:26] == J_OP;   branch_pc == 32'hBFC0_0010; instruction[25:0] == 26'h000_0000;})
        `uvm_do_with(item, {jump == 1'b1; instruction[31:26] == J_OP;   branch_pc == 32'hBFC0_0010; instruction[25:0] == 26'h3FF_FFFF;})
        `uvm_do_with(item, {jump == 1'b1; instruction[31:26] == JAL_OP; branch_pc == 32'h0000_0010; instruction[25:0] == 26'h010_0000;})
        `uvm_do_with(item, {jump == 1'b1; instruction[31:26] == JAL_OP; branch_pc == 32'hF000_0000; instruction[25:0] == 26'h3FF_FFFF;})
        repeat(T) `uvm_do_with(item, {jump == 1'b1; instruction[31:26] == J_OP;})
        repeat(T) `uvm_do_with(item, {jump == 1'b1; instruction[31:26] == JAL_OP;})
        `uvm_do_with(item, {jump == 1'b1; instruction[31:26] == SPECIAL_OP; jump_target == 32'h8000_0000;})
        `uvm_do_with(item, {jump == 1'b1; instruction[31:26] == SPECIAL_OP; jump_target == 32'hFFFF_FFFC;})
        repeat(T) `uvm_do_with(item, {jump == 1'b1; !(instruction[31:26] inside {J_OP, JAL_OP});})
