// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // Register zero ($zero / R0) Protection Tests
        // MIPS architectural rule: R0 must always read as zero.
        // The write-back comparator blocks writes where wb_c_adr == 0.
        //-------------------------------------------------------------------------
        // Attempt to write R0 with non-zero data — should be ignored
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd0; wb_c_dat == 32'hFFFF_FFFF; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Read R0 — should still be 0
        `uvm_do_with(item, {id_a_adr == 5'd0; id_b_adr == 5'd0; id_c_adr == 5'd0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Attempt to write R0 with various data patterns
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd0; wb_c_dat == 32'hDEAD_BEEF; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {id_a_adr == 5'd0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd0; wb_c_dat == 32'h8000_0000; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {id_a_adr == 5'd0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Attempt partial byte writes to R0 — all should be ignored
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd0; wb_c_dat == 32'hFF00_FF00; wb_c_sel == 4'h5; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {id_a_adr == 5'd0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write R0 while simultaneously writing R1 — R1 should succeed, R0 should not
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd0; wb_c_dat == 32'hBAAD_F00D; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd1; wb_c_dat == 32'hCAFE_BABE; wb_c_sel == 4'hF; id_a_adr == 5'd0; id_b_adr == 5'd1; rd_stall == 0; rd_flush == 0;})
        // Read both: R0 should be 0, R1 should have updated value
        `uvm_do_with(item, {id_a_adr == 5'd0; id_b_adr == 5'd1; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
