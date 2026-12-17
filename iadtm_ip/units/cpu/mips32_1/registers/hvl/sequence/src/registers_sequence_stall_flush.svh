// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // Stall and Flush Behavior Tests
        // Stall: rd_stall=1 should freeze all pipeline register and
        //        read data outputs, and block write-back.
        // Flush: rd_flush=1 should clear pipeline register outputs
        //        (overrides stall), but reads/writes still proceed
        //        if not stalled.
        //-------------------------------------------------------------------------

        // ===== STALL TESTS =====
        // Write R12 with known data, then apply stall
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd12; wb_c_dat == 32'hAAAA_AAAA; wb_c_sel == 4'hF; rd_stall == 0; rd_flush == 0;})
        // Feed instruction + read R12, no stall
        `uvm_do_with(item, {
            id_instruction      == 32'h1234_5678;
            id_instruction_valid == 1'b1;
            id_a_adr            == 5'd12;
            id_program_counter   == 32'h0040_0000;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })
        // Apply stall — outputs must hold previous values
        `uvm_do_with(item, {
            id_instruction      == 32'hDEAD_DEAD;
            id_instruction_valid == 1'b0;
            id_a_adr            == 5'd0;
            id_program_counter   == 32'hFFFF_0000;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b1;
            rd_flush            == 1'b0;
        })
        // Continue stalling for a second cycle
        `uvm_do_with(item, {
            id_instruction      == 32'hBEEF_BEEF;
            id_program_counter   == 32'hFFFF_0004;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b1;
            rd_flush            == 1'b0;
        })
        // Release stall — new values should latch
        `uvm_do_with(item, {
            id_instruction      == 32'hCAFE_CAFE;
            id_instruction_valid == 1'b1;
            id_a_adr            == 5'd12;
            id_program_counter   == 32'h0040_0008;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })
        // Idle to capture released output
        `uvm_do_with(item, {wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Write during stall should be blocked
        `uvm_do_with(item, {wb_c_val == 1'b1; wb_c_adr == 5'd13; wb_c_dat == 32'hBAAD_F00D; wb_c_sel == 4'hF; rd_stall == 1'b1; rd_flush == 0;})
        // Read R13 after un-stalling — should be 0 (write was blocked)
        `uvm_do_with(item, {id_a_adr == 5'd13; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
        `uvm_do_with(item, {id_a_adr == 5'd13; wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // ===== FLUSH TESTS =====
        // Feed valid instruction, then flush — pipeline registers should clear
        `uvm_do_with(item, {
            id_instruction      == 32'hABCD_EF01;
            id_instruction_valid == 1'b1;
            id_a_adr            == 5'd12;
            id_program_counter   == 32'h0040_0010;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })
        // Apply flush — pipeline regs should zero
        `uvm_do_with(item, {
            id_instruction      == 32'h9999_9999;
            id_instruction_valid == 1'b1;
            id_a_adr            == 5'd12;
            id_program_counter   == 32'h0040_0014;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b1;
        })
        // Idle after flush — check that pipeline outputs recovered on next cycle
        `uvm_do_with(item, {
            id_instruction      == 32'h7777_7777;
            id_instruction_valid == 1'b1;
            id_program_counter   == 32'h0040_0018;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })
        `uvm_do_with(item, {wb_c_val == 0; rd_stall == 0; rd_flush == 0;})

        // Flush overrides stall for pipeline registers
        `uvm_do_with(item, {
            id_instruction      == 32'h1111_2222;
            id_instruction_valid == 1'b1;
            id_program_counter   == 32'h0040_0020;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })
        // Simultaneous stall + flush — flush should win (pipeline clears)
        `uvm_do_with(item, {
            id_instruction      == 32'h3333_4444;
            id_instruction_valid == 1'b1;
            id_program_counter   == 32'h0040_0024;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b1;
            rd_flush            == 1'b1;
        })
        // Release both — normal operation resumes
        `uvm_do_with(item, {
            id_instruction      == 32'h5555_6666;
            id_instruction_valid == 1'b1;
            id_program_counter   == 32'h0040_0028;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })
        `uvm_do_with(item, {wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
