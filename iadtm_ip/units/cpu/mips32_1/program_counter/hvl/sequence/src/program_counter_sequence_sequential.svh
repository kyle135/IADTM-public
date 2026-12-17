// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // Next-PC selection
        //-------------------------------------------------------------------------
        // Sequential: PC + 4
        repeat(T) `uvm_do_with(item, {stall == 1'b0; redirect_fire == 1'b0; exception_taken == 1'b0;})
        // Stall: the PC holds
        repeat(T) `uvm_do_with(item, {stall == 1'b1; redirect_fire == 1'b0; exception_taken == 1'b0;})
        // A redirect loads its target, with and without a stall
        repeat(T) `uvm_do_with(item, {stall == 1'b0; redirect_fire == 1'b1; exception_taken == 1'b0;})
        repeat(T) `uvm_do_with(item, {stall == 1'b1; redirect_fire == 1'b1; exception_taken == 1'b0;})
        // An exception loads its vector over a redirect and a stall
        `uvm_do_with(item, {stall == 1'b0; redirect_fire == 1'b0; exception_taken == 1'b1; exception_vector == 32'hBFC0_0380;})
        `uvm_do_with(item, {stall == 1'b1; redirect_fire == 1'b0; exception_taken == 1'b1; exception_vector == 32'h8000_0180;})
        `uvm_do_with(item, {stall == 1'b0; redirect_fire == 1'b1; exception_taken == 1'b1; exception_vector == 32'h8000_0000;})
        `uvm_do_with(item, {stall == 1'b1; redirect_fire == 1'b1; exception_taken == 1'b1; exception_vector == 32'hBFC0_0200;})
        repeat(T) `uvm_do_with(item, {exception_taken == 1'b1;})
        // The PC wraps from 0xFFFFFFFC to 0
        `uvm_do_with(item, {stall == 1'b0; redirect_fire == 1'b1; exception_taken == 1'b0; redirect_target == 32'hFFFF_FFFC;})
        `uvm_do_with(item, {stall == 1'b0; redirect_fire == 1'b0; exception_taken == 1'b0;})
        `uvm_do_with(item, {stall == 1'b0; redirect_fire == 1'b0; exception_taken == 1'b0;})
