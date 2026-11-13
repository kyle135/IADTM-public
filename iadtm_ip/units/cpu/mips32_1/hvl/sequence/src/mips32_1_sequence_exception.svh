//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_exception
// Description:  Tests exception-triggering behaviors used in Milestone 1.
//
//               Instructions / events exercised:
//                 SYSCALL (ExcCode=8 / Sys)
//                 BREAK   (ExcCode=9 / Bp)
//                 ADD overflow (ExcCode=12 / Ov)
//                 TEQ trap (ExcCode=13 / Trap)
//                 Reserved opcode (ExcCode=10 / RI)
//                 External interrupt line assertion (ExcCode=0 / Int)
//
//               Instruction encodings (SPECIAL opcode, 32-bit):
//                 SYSCALL: {SPECIAL_OP(6), code[19:0]=20'd0, SYSCALL_FUNC(6)}
//                 BREAK:   {SPECIAL_OP(6), code[19:0]=20'd0, BREAK_FUNC(6)}
//               The 20-bit code field is arbitrary; zero is used here.
//
//               Exception Handling Notes:
//               ─────────────────────────
//               When either instruction executes the CPU redirects the PC to
//               the exception handler vector.  For MIPS32 with BEV=1 (the
//               power-on default) the general exception vector is:
//                 virtual  0xBFC0_0380  →  physical  0x1FC0_0380
//
//               This sequence pre-populates the driver's IMEM with NOPs at
//               the exception vector so that the CPU continues to fetch valid
//               instructions after the exception redirect rather than
//               encountering an unmapped address.
//
//               Two independent mini-programs are run back-to-back:
//                 Program A — SYSCALL at the end of a short sequence
//                 Program B — BREAK   at the end of a short sequence
//
//               The programs are loaded at the reset vector (0x1FC0_0000).
//               The exception handler stub (NOPs) is loaded at 0x1FC0_0380.
//               A sufficient run_cycles count is used to allow the pipeline
//               to fetch through both the trigger instruction and the handler.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_EXCEPTION__SVH
    `define __MIPS32_1_SEQUENCE_EXCEPTION__SVH
class mips32_1_sequence_exception extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_exception this_type_t;
    `uvm_object_utils(mips32_1_sequence_exception)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR    = 32'h1FC0_0200; // Reset / boot vector
    // Physical address of the general exception vector (BEV=1):
    //   virtual 0xBFC0_0380 → kseg1 direct map → physical 0x1FC0_0380
    localparam logic [31:0] EXC_VEC     = 32'h1FC0_0380;
    localparam int          EXC_NOPS    = 16; // stub NOPs at exception handler

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_exception");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin

        //-----------------------------------------------------------------
        // Pre-populate the exception handler stub at 0x1FC0_0380 with NOPs.
        // This prevents the CPU from fetching unknown data after the PC
        // redirects to the exception vector.
        //-----------------------------------------------------------------
        for (int i = 0; i < EXC_NOPS; i++) begin
            item = mips32_1_sequence_item::type_id::create("exc_nop");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = EXC_VEC + logic'(i * 4);
            item.data    = 32'h0000_0000; // NOP
            finish_item(item);
        end

        //=================================================================
        // Program A — SYSCALL test
        //=================================================================
        program_mem.delete();

        // Seed registers to verify pre-exception execution
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1, 16'd42}); // $1 = 42
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'd99}); // $2 = 99
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd3, 16'd7});  // $3 = 7

        // SYSCALL — triggers Sys exception; CP0 captures EPC=this_PC, Status.EXL=1
        // {SPECIAL_OP, 20'b0, SYSCALL_FUNC}  = {6'h00, 20'd0, 6'h0C}
        program_mem.push_back({SPECIAL_OP, 20'd0, SYSCALL_FUNC}); // SYSCALL code=0

        // These instructions are unreachable (PC redirected to exception vector)
        program_mem.push_back(32'h0000_0000); // NOP (unreachable after SYSCALL)
        program_mem.push_back(32'h0000_0000); // NOP

        // Load Program A into IMEM at BASE_ADDR
        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create("item_a");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        // Execute Program A — include extra cycles to drain the exception path
        item = mips32_1_sequence_item::type_id::create("run_a");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + EXC_NOPS * 4 + 40;
        finish_item(item);

        //=================================================================
        // Program B — BREAK test
        //=================================================================
        program_mem.delete();

        // Seed registers
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd4, 16'd100}); // $4 = 100
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd5, 16'd200}); // $5 = 200

        // BREAK — triggers Bp exception; CP0 captures EPC=this_PC, Status.EXL=1
        // {SPECIAL_OP, 20'b0, BREAK_FUNC}  = {6'h00, 20'd0, 6'h0D}
        program_mem.push_back({SPECIAL_OP, 20'd0, BREAK_FUNC}); // BREAK code=0

        // Unreachable after BREAK
        program_mem.push_back(32'h0000_0000); // NOP (unreachable)
        program_mem.push_back(32'h0000_0000); // NOP

        // Load Program B into IMEM at BASE_ADDR (overwrites Program A)
        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create("item_b");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        // Execute Program B
        item = mips32_1_sequence_item::type_id::create("run_b");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + EXC_NOPS * 4 + 40;
        finish_item(item);

        //=================================================================
        // Program C — Arithmetic overflow (ADD) test
        //=================================================================
        // Seed DMEM with 0x7FFF_FFFF and execute:
        //   lui   $4,0xA000     // kseg1 alias of physical 0 (kuseg is TLB-mapped)
        //   lw    $1,0($4)
        //   addiu $2,$0,1
        //   add   $3,$1,$2      // signed overflow => OV exception
        item = mips32_1_sequence_item::type_id::create("dmem_ov_seed");
        start_item(item);
        item.op      = MIPS_OP_LOAD_DMEM;
        item.address = 32'h0000_0000;
        item.data    = 32'h7FFF_FFFF;
        finish_item(item);

        program_mem.delete();
        program_mem.push_back({LUI_OP,   5'd0, 5'd4, 16'hA000});
        program_mem.push_back({LW_OP,    5'd4, 5'd1, 16'd0});
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'd1});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd3, 5'd0, ADD_FUNC});
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);

        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create("item_c");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        item = mips32_1_sequence_item::type_id::create("run_c");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + EXC_NOPS * 4 + 40;
        finish_item(item);

        //=================================================================
        // Program D — Trap-class (TEQ) test
        //=================================================================
        program_mem.delete();
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1, 16'd5});
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'd5});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd0, 5'd0, TEQ});
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);

        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create("item_d");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        item = mips32_1_sequence_item::type_id::create("run_d");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + EXC_NOPS * 4 + 40;
        finish_item(item);

        //=================================================================
        // Program E — Reserved instruction test
        //=================================================================
        program_mem.delete();
        program_mem.push_back(32'hFC00_0000); // opcode 6'b111111 => RI
        program_mem.push_back(32'h0000_0000);

        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create("item_e");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        item = mips32_1_sequence_item::type_id::create("run_e");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + EXC_NOPS * 4 + 40;
        finish_item(item);

        //=================================================================
        // Program F — External interrupt dispatch test
        //=================================================================
        // Assert HW0, run enough cycles for EX-stage exception arbitration,
        // then deassert interrupts.
        program_mem.delete();
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);

        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create("item_f");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        item = mips32_1_sequence_item::type_id::create("set_irq_hi");
        start_item(item);
        item.op     = MIPS_OP_SET_IRQ;
        item.hw_irq = 6'b000001;
        finish_item(item);

        item = mips32_1_sequence_item::type_id::create("run_f");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 4 + EXC_NOPS * 4 + 40;
        finish_item(item);

        item = mips32_1_sequence_item::type_id::create("set_irq_lo");
        start_item(item);
        item.op     = MIPS_OP_SET_IRQ;
        item.hw_irq = 6'b000000;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_exception
`endif // __MIPS32_1_SEQUENCE_EXCEPTION__SVH
