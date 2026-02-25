        //-------------------------------------------------------------------------
        // Pipeline Register Passthrough Tests
        // Verifies that decoded instruction fields from the ID stage
        // are correctly latched into the RD pipeline registers.
        //-------------------------------------------------------------------------
        // Send a complete decoded instruction through
        `uvm_do_with(item, {
            id_Instruction      == 32'h2129_0001;
            id_InstructionValid == 1'b1;
            id_a_adr            == 5'd9;
            id_b_adr            == 5'd9;
            id_c_adr            == 5'd9;
            id_Immediate        == 16'h0001;
            id_ProgramCounter   == 32'h0040_0000;
            id_Zero             == 1'b0;
            id_Jump             == 1'b0;
            id_Target           == 26'h0;
            id_Branch           == 1'b0;
            wb_c_val            == 1'b0;
            rd_Stall            == 1'b0;
            rd_Flush            == 1'b0;
        })

        // Send a branch instruction
        `uvm_do_with(item, {
            id_Instruction      == 32'h1120_0004;
            id_InstructionValid == 1'b1;
            id_a_adr            == 5'd9;
            id_b_adr            == 5'd0;
            id_c_adr            == 5'd0;
            id_Immediate        == 16'h0004;
            id_ProgramCounter   == 32'h0040_0004;
            id_Zero             == 1'b1;
            id_Jump             == 1'b0;
            id_Target           == 26'h0;
            id_Branch           == 1'b1;
            wb_c_val            == 1'b0;
            rd_Stall            == 1'b0;
            rd_Flush            == 1'b0;
        })

        // Send a jump instruction
        `uvm_do_with(item, {
            id_Instruction      == 32'h0800_0100;
            id_InstructionValid == 1'b1;
            id_a_adr            == 5'd0;
            id_b_adr            == 5'd0;
            id_c_adr            == 5'd0;
            id_Immediate        == 16'h0100;
            id_ProgramCounter   == 32'h0040_0008;
            id_Zero             == 1'b0;
            id_Jump             == 1'b1;
            id_Target           == 26'h000_0100;
            id_Branch           == 1'b0;
            wb_c_val            == 1'b0;
            rd_Stall            == 1'b0;
            rd_Flush            == 1'b0;
        })

        // Send a NOP instruction (invalid)
        `uvm_do_with(item, {
            id_Instruction      == 32'h0000_0000;
            id_InstructionValid == 1'b0;
            id_a_adr            == 5'd0;
            id_b_adr            == 5'd0;
            id_c_adr            == 5'd0;
            id_Immediate        == 16'h0000;
            id_ProgramCounter   == 32'h0040_000C;
            id_Zero             == 1'b0;
            id_Jump             == 1'b0;
            id_Target           == 26'h0;
            id_Branch           == 1'b0;
            wb_c_val            == 1'b0;
            rd_Stall            == 1'b0;
            rd_Flush            == 1'b0;
        })

        // Send maximum-width values to verify bit widths
        `uvm_do_with(item, {
            id_Instruction      == 32'hFFFF_FFFF;
            id_InstructionValid == 1'b1;
            id_a_adr            == 5'd31;
            id_b_adr            == 5'd31;
            id_c_adr            == 5'd31;
            id_Immediate        == 16'hFFFF;
            id_ProgramCounter   == 32'hFFFF_FFFF;
            id_Zero             == 1'b1;
            id_Jump             == 1'b1;
            id_Target           == 26'h3FF_FFFF;
            id_Branch           == 1'b1;
            wb_c_val            == 1'b0;
            rd_Stall            == 1'b0;
            rd_Flush            == 1'b0;
        })

        // Idle cycle to observe final pipeline output
        `uvm_do_with(item, {wb_c_val == 0; rd_Stall == 0; rd_Flush == 0;})
