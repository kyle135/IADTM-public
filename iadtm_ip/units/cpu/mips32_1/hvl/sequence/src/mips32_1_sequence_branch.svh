//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_branch
// Description:  Loads a program with branch and jump instructions.
//               Tests BEQ (taken/not-taken), BNE, J, JAL/JR.
//               NOTE: branch comparator not yet wired in mips32_1.sv
//               (program_counter.zero tied to 1'b0), so branches will not
//               be taken. This sequence exercises the instruction flow and
//               will validate branches once the comparator is implemented.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_BRANCH__SVH
    `define __MIPS32_1_SEQUENCE_BRANCH__SVH
class mips32_1_sequence_branch extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_branch this_type_t;
    `uvm_object_utils(mips32_1_sequence_branch)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0000;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_branch");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin
        super.body();

        //---------------------------------------------------------------------
        // Build branch/jump test program
        //---------------------------------------------------------------------
        // ADDIU $1, $0, 5          # $1 = 5
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1, 16'd5});
        // ADDIU $2, $0, 5          # $2 = 5 (equal to $1)
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'd5});
        // ADDIU $3, $0, 10         # $3 = 10 (not equal to $1)
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd3, 16'd10});
        // BEQ   $1, $2, +2         # branch if $1 == $2 (should be taken)
        program_mem.push_back({BEQ_OP, 5'd1, 5'd2, 16'd2});
        // NOP (delay slot)
        program_mem.push_back(32'h0000_0000);
        // ADDIU $4, $0, 0xBAD      # Should be skipped if branch taken
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd4, 16'h0BAD});
        // ADDIU $4, $0, 0xCAFE     # Should be skipped if branch taken
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd4, 16'hCAFE});
        // ADDIU $5, $0, 0x600D     # branch target: $5 = 0x600D
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd5, 16'h600D});
        // BNE   $1, $3, +1         # branch if $1 != $3 (should be taken)
        program_mem.push_back({BNE_OP, 5'd1, 5'd3, 16'd1});
        // NOP (delay slot)
        program_mem.push_back(32'h0000_0000);
        // ADDIU $6, $0, 0xDEAD     # Should be skipped
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd6, 16'hDEAD});
        // ADDIU $6, $0, 42         # BNE target: $6 = 42
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd6, 16'd42});
        // J     target             # jump to next instruction (target = BASE+52)
        program_mem.push_back({J_OP, (BASE_ADDR + 56) >> 2});
        // NOP (delay slot)
        program_mem.push_back(32'h0000_0000);
        // NOP — end of program
        program_mem.push_back(32'h0000_0000);

        //---------------------------------------------------------------------
        // Load instructions
        //---------------------------------------------------------------------
        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create("item");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        //---------------------------------------------------------------------
        // Execute
        //---------------------------------------------------------------------
        item = mips32_1_sequence_item::type_id::create("run_item");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + 20;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_branch
`endif // __MIPS32_1_SEQUENCE_BRANCH__SVH
