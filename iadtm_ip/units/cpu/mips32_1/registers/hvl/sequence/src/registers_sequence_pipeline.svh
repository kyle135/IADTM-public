// Author: Kyle D. Gilsdorf
        //-------------------------------------------------------------------------
        // Pipeline Register Passthrough Tests
        // Verifies that decoded instruction fields from the ID stage
        // are correctly latched into the RD pipeline registers.
        //-------------------------------------------------------------------------
        // Send a complete decoded instruction through
        `uvm_do_with(item, {
            id_instruction      == 32'h2129_0001;
            id_instruction_valid == 1'b1;
            id_a_adr            == 5'd9;
            id_b_adr            == 5'd9;
            id_c_adr            == 5'd9;
            id_immediate        == 16'h0001;
            id_program_counter   == 32'h0040_0000;
            id_zero             == 1'b0;
            id_jump             == 1'b0;
            id_target           == 26'h0;
            id_branch           == 1'b0;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })

        // Send a branch instruction
        `uvm_do_with(item, {
            id_instruction      == 32'h1120_0004;
            id_instruction_valid == 1'b1;
            id_a_adr            == 5'd9;
            id_b_adr            == 5'd0;
            id_c_adr            == 5'd0;
            id_immediate        == 16'h0004;
            id_program_counter   == 32'h0040_0004;
            id_zero             == 1'b1;
            id_jump             == 1'b0;
            id_target           == 26'h0;
            id_branch           == 1'b1;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })

        // Send a jump instruction
        `uvm_do_with(item, {
            id_instruction      == 32'h0800_0100;
            id_instruction_valid == 1'b1;
            id_a_adr            == 5'd0;
            id_b_adr            == 5'd0;
            id_c_adr            == 5'd0;
            id_immediate        == 16'h0100;
            id_program_counter   == 32'h0040_0008;
            id_zero             == 1'b0;
            id_jump             == 1'b1;
            id_target           == 26'h000_0100;
            id_branch           == 1'b0;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })

        // Send a NOP instruction (invalid)
        `uvm_do_with(item, {
            id_instruction      == 32'h0000_0000;
            id_instruction_valid == 1'b0;
            id_a_adr            == 5'd0;
            id_b_adr            == 5'd0;
            id_c_adr            == 5'd0;
            id_immediate        == 16'h0000;
            id_program_counter   == 32'h0040_000C;
            id_zero             == 1'b0;
            id_jump             == 1'b0;
            id_target           == 26'h0;
            id_branch           == 1'b0;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })

        // Send maximum-width values to verify bit widths
        `uvm_do_with(item, {
            id_instruction      == 32'hFFFF_FFFF;
            id_instruction_valid == 1'b1;
            id_a_adr            == 5'd31;
            id_b_adr            == 5'd31;
            id_c_adr            == 5'd31;
            id_immediate        == 16'hFFFF;
            id_program_counter   == 32'hFFFF_FFFF;
            id_zero             == 1'b1;
            id_jump             == 1'b1;
            id_target           == 26'h3FF_FFFF;
            id_branch           == 1'b1;
            wb_c_val            == 1'b0;
            rd_stall            == 1'b0;
            rd_flush            == 1'b0;
        })

        // Idle cycle to observe final pipeline output
        `uvm_do_with(item, {wb_c_val == 0; rd_stall == 0; rd_flush == 0;})
