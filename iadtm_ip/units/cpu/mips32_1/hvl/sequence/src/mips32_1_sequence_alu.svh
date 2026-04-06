//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_alu
// Description:  Loads a short program of R-type and I-type alu instructions
//               into the driver's instruction memory, then executes them.
//               Tests ADD, ADDU, SUB, AND, OR, XOR, NOR, SLT, SLL, SRL,
//               ADDI, ORI, ANDI, LUI.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_ALU__SVH
    `define __MIPS32_1_SEQUENCE_ALU__SVH
class mips32_1_sequence_alu extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_alu this_type_t;
    `uvm_object_utils(mips32_1_sequence_alu)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0000; // Reset vector

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_alu");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin
        super.body();

        //---------------------------------------------------------------------
        // Build alu test program
        //---------------------------------------------------------------------
        // ADDIU $1, $0, 10         # $1 = 10
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1, 16'd10});
        // ADDIU $2, $0, 20         # $2 = 20
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'd20});
        // ADD   $3, $1, $2         # $3 = $1 + $2 = 30
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd3, 5'd0, ADD_FUNC});
        // SUB   $4, $2, $1         # $4 = $2 - $1 = 10
        program_mem.push_back({SPECIAL_OP, 5'd2, 5'd1, 5'd4, 5'd0, SUB_FUNC});
        // AND   $5, $1, $2         # $5 = $1 & $2
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd5, 5'd0, AND_FUNC});
        // OR    $6, $1, $2         # $6 = $1 | $2
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd6, 5'd0, OR_FUNC});
        // XOR   $7, $1, $2         # $7 = $1 ^ $2
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd7, 5'd0, XOR_FUNC});
        // NOR   $8, $1, $2         # $8 = ~($1 | $2)
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd8, 5'd0, NOR_FUNC});
        // SLT   $9, $1, $2         # $9 = ($1 < $2) ? 1 : 0 = 1
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd9, 5'd0, SLT_FUNC});
        // SLL   $10, $1, 2         # $10 = $1 << 2 = 40
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd1, 5'd10, 5'd2, SLL_FUNC});
        // SRL   $11, $10, 1        # $11 = $10 >> 1 = 20
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd10, 5'd11, 5'd1, SRL_FUNC});
        // ORI   $12, $0, 0xFF      # $12 = 0x000000FF
        program_mem.push_back({ORI_OP, 5'd0, 5'd12, 16'h00FF});
        // ANDI  $13, $12, 0x0F     # $13 = 0x0000000F
        program_mem.push_back({ANDI_OP, 5'd12, 5'd13, 16'h000F});
        // LUI   $14, 0xDEAD       # $14 = 0xDEAD0000
        program_mem.push_back({LUI_OP, 5'd0, 5'd14, 16'hDEAD});
        // ORI   $14, $14, 0xBEEF  # $14 = 0xDEADBEEF
        program_mem.push_back({ORI_OP, 5'd14, 5'd14, 16'hBEEF});
        // NOP (SLL $0, $0, 0)
        program_mem.push_back(32'h0000_0000);

        //---------------------------------------------------------------------
        // Load instructions into driver's IMEM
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
        // Execute program
        //---------------------------------------------------------------------
        item = mips32_1_sequence_item::type_id::create("run_item");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + 20; // Extra cycles for pipeline
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_alu
`endif // __MIPS32_1_SEQUENCE_ALU__SVH
