// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // GPR Write/Read Tests
        // Write unique data to GPR registers 1-8, then read each one back.
        // Write via wb_* interface; read via id_a_adr/id_b_adr/id_c_adr
        // The read output appears one cycle after the address is applied
        // (registered output), so write first, then read next cycle.
        //-------------------------------------------------------------------------
        // Write R1 = 0xAAAA_0001
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd1;  wb_c_dat == 32'hAAAA_0001; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Write R2 = 0xBBBB_0002
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd2;  wb_c_dat == 32'hBBBB_0002; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Write R3 = 0xCCCC_0003
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd3;  wb_c_dat == 32'hCCCC_0003; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Write R4 = 0xDDDD_0004
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd4;  wb_c_dat == 32'hDDDD_0004; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Write R5 = 0xEEEE_0005
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd5;  wb_c_dat == 32'hEEEE_0005; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Write R8 = 0x8888_0008 ($t0)
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd8;  wb_c_dat == 32'h8888_0008; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Write R31 = 0xFF00_001F ($ra)
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd31; wb_c_dat == 32'hFF00_001F; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Write R29 = 0x7FFF_FFFC ($sp)
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd29; wb_c_dat == 32'h7FFF_FFFC; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})

        // Read back R1, R2, R3 via port A, B, C
        `uvm_do_with(item, {id_a_adr == 5'd1; id_b_adr == 5'd2; id_c_adr == 5'd3; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        // Read back R4, R5, R8
        `uvm_do_with(item, {id_a_adr == 5'd4; id_b_adr == 5'd5; id_c_adr == 5'd8; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        // Read back R31, R29, R0 (R0 should always be 0)
        `uvm_do_with(item, {id_a_adr == 5'd31; id_b_adr == 5'd29; id_c_adr == 5'd0; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        // Read same register on all three ports
        `uvm_do_with(item, {id_a_adr == 5'd5; id_b_adr == 5'd5; id_c_adr == 5'd5; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Overwrite R1 with new data, then read back
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd1; wb_c_dat == 32'hDEAD_BEEF; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {id_a_adr == 5'd1; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Simultaneous write R10 + read R10 in same cycle: read should get OLD value (0)
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd10; wb_c_dat == 32'h1234_5678; wb_c_sel == 4'hF; id_a_adr == 5'd10; rd_stall == 0; rd_flush == 0;})
        // Next cycle: read R10 should now return the written value
        `uvm_do_with(item, {id_a_adr == 5'd10; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
