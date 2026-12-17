// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // Byte-Select Write Tests
        // Tests partial register writes using wb_c_sel byte enables.
        // sel[0] = byte 0 [7:0], sel[1] = byte 1 [15:8],
        // sel[2] = byte 2 [23:16], sel[3] = byte 3 [31:24]
        //-------------------------------------------------------------------------
        // First, clear R20 by writing all zeros
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd20; wb_c_dat == 32'h0000_0000; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})

        // Write only byte 0: R20[7:0] = 0xAA
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd20; wb_c_dat == 32'h0000_00AA; wb_c_sel == 4'h1; rd_stall == 0; rd_flush == 0;})
        // Read R20: expect 0x0000_00AA
        `uvm_do_with(item, {id_a_adr == 5'd20; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write only byte 1: R20[15:8] = 0xBB
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd20; wb_c_dat == 32'h0000_BB00; wb_c_sel == 4'h2; rd_stall == 0; rd_flush == 0;})
        // Read R20: expect 0x0000_BBAA
        `uvm_do_with(item, {id_a_adr == 5'd20; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write only byte 2: R20[23:16] = 0xCC
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd20; wb_c_dat == 32'h00CC_0000; wb_c_sel == 4'h4; rd_stall == 0; rd_flush == 0;})
        // Read R20: expect 0x00CC_BBAA
        `uvm_do_with(item, {id_a_adr == 5'd20; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write only byte 3: R20[31:24] = 0xDD
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd20; wb_c_dat == 32'hDD00_0000; wb_c_sel == 4'h8; rd_stall == 0; rd_flush == 0;})
        // Read R20: expect 0xDDCC_BBAA
        `uvm_do_with(item, {id_a_adr == 5'd20; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write bytes 0 and 2 simultaneously: R21
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd21; wb_c_dat == 32'h0000_0000; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd21; wb_c_dat == 32'h00EE_00FF; wb_c_sel == 4'h5; rd_stall == 0; rd_flush == 0;})
        // Read R21: expect 0x00EE_00FF
        `uvm_do_with(item, {id_a_adr == 5'd21; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write bytes 1 and 3 simultaneously: R21[15:8]=0x11, R21[31:24]=0x33
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd21; wb_c_dat == 32'h3300_1100; wb_c_sel == 4'hA; rd_stall == 0; rd_flush == 0;})
        // Read R21: expect 0x33EE_11FF
        `uvm_do_with(item, {id_a_adr == 5'd21; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write with sel=0 (no bytes enabled) — should NOT write
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd21; wb_c_dat == 32'hFFFF_FFFF; wb_c_sel == 4'h0; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {id_a_adr == 5'd21; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
