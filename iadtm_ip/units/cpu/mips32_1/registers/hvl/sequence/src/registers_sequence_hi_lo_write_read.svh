// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // Hi/Lo Register Write/Read Tests
        // Write to Hi register via wb_h_dat/wb_h_val, read via rd_h_dat.
        // Write to Lo register via wb_l_dat/wb_l_val, read via rd_l_dat.
        //-------------------------------------------------------------------------
        // Write Hi = 0x1111_1111
        `uvm_do_with(item, {wb_h_val == 1'b1; wb_h_dat == 32'h1111_1111; wb_l_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        // Idle cycle — read back Hi (should be 0x1111_1111)
        `uvm_do_with(item, {wb_h_val == 0; wb_l_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write Lo = 0x2222_2222
        `uvm_do_with(item, {wb_l_val == 1'b1; wb_l_dat == 32'h2222_2222; wb_h_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        // Idle — read back Lo
        `uvm_do_with(item, {wb_h_val == 0; wb_l_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write both Hi and Lo simultaneously
        `uvm_do_with(item, {wb_h_val == 1'b1; wb_h_dat == 32'hAAAA_BBBB; wb_l_val == 1'b1; wb_l_dat == 32'hCCCC_DDDD; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        // Read back both
        `uvm_do_with(item, {wb_h_val == 0; wb_l_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Overwrite Hi with max value
        `uvm_do_with(item, {wb_h_val == 1'b1; wb_h_dat == 32'hFFFF_FFFF; wb_l_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {wb_h_val == 0; wb_l_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Overwrite Lo with zero
        `uvm_do_with(item, {wb_l_val == 1'b1; wb_l_dat == 32'h0000_0000; wb_h_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {wb_h_val == 0; wb_l_val == 0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write Hi/Lo with GPR write simultaneously
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd15; wb_c_dat == 32'hFACE_CAFE; wb_c_sel == 4'hF; wb_h_val == 1'b1; wb_h_dat == 32'h5555_5555; wb_l_val == 1'b1; wb_l_dat == 32'h6666_6666; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {id_a_adr == 5'd15; wb_c_val == 0; wb_h_val == 0; wb_l_val == 0; rd_stall == 0; rd_flush == 0;})
