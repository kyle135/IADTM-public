//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_load_store
// Description:  Loads a program with Load Word (LW) and Store Word (SW)
//               instructions into the driver's instruction memory, then
//               executes them.
//               NOTE: Memory interface is currently stubbed in mips32_1.sv
//               (memory_read/Write = 0). This sequence will exercise the
//               instruction fetch and decode paths. It will fully validate
//               load/store behavior once the data_memory path is connected.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_LOADSTORE__SVH
    `define __MIPS32_1_SEQUENCE_LOADSTORE__SVH
class mips32_1_sequence_load_store extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_load_store this_type_t;
    `uvm_object_utils(mips32_1_sequence_load_store)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0200; // Reset vector
    localparam logic [31:0] DATA_ADDR = 32'h0040_0000; // Data memory base

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_load_store");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin
        //---------------------------------------------------------------------
        // Build Load/Store test program
        //---------------------------------------------------------------------
        // LUI   $1, 0x0040            # $1 = 0x00400000 (data memory base)
        program_mem.push_back({LUI_OP, 5'd0, 5'd1, 16'hA040});   // kseg1 alias of DATA_ADDR: kuseg is TLB-mapped from reset in this core
        // ADDIU $2, $0, 0xABCD        # $2 = 0x0000ABCD (test data)
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'hABCD});
        // SW    $2, 0($1)             # MEM[$1+0] = $2
        program_mem.push_back({SW_OP, 5'd1, 5'd2, 16'd0});
        // SW    $2, 4($1)             # MEM[$1+4] = $2
        program_mem.push_back({SW_OP, 5'd1, 5'd2, 16'd4});
        // LW    $3, 0($1)             # $3 = MEM[$1+0] (should be 0x0000ABCD)
        program_mem.push_back({LW_OP, 5'd1, 5'd3, 16'd0});
        // LW    $4, 4($1)             # $4 = MEM[$1+4]
        program_mem.push_back({LW_OP, 5'd1, 5'd4, 16'd4});
        // ADDIU $5, $0, 0x00FF        # $5 = 0x000000FF (byte test data)
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd5, 16'h00FF});
        // SB    $5, 8($1)             # MEM[$1+8] = 0xFF (byte store)
        program_mem.push_back({SB_OP, 5'd1, 5'd5, 16'd8});
        // LBU   $6, 8($1)             # $6 = MEM byte at $1+8 (should be 0xFF)
        program_mem.push_back({LBU_OP, 5'd1, 5'd6, 16'd8});
        // ADDIU $7, $0, 0x1234        # $7 = 0x00001234 (halfword test data)
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd7, 16'h1234});
        // SH    $7, 12($1)            # MEM[$1+12] = 0x1234 (halfword store)
        program_mem.push_back({SH_OP, 5'd1, 5'd7, 16'd12});
        // LHU   $8, 12($1)            # $8 = MEM halfword at $1+12 (should be 0x1234)
        program_mem.push_back({LHU_OP, 5'd1, 5'd8, 16'd12});
        // NOP
        program_mem.push_back(32'h0000_0000);

        //---------------------------------------------------------------------
        // Pre-load data memory with known values for load-before-store tests
        //---------------------------------------------------------------------
        item = mips32_1_sequence_item::type_id::create("dmem_item");
        start_item(item);
        item.op      = MIPS_OP_LOAD_DMEM;
        item.address = DATA_ADDR;
        item.data    = 32'hDEAD_BEEF;
        finish_item(item);

        item = mips32_1_sequence_item::type_id::create("dmem_item2");
        start_item(item);
        item.op      = MIPS_OP_LOAD_DMEM;
        item.address = DATA_ADDR + 4;
        item.data    = 32'hCAFE_BABE;
        finish_item(item);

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
        item.run_cycles = program_mem.size() * 4 + 40; // Extra cycles for memory latency
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_load_store
`endif // __MIPS32_1_SEQUENCE_LOADSTORE__SVH
