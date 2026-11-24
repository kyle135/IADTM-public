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
    localparam logic [31:0] INT_VEC     = 32'h1FC0_0400; // BEV=1, Cause.IV=1 interrupts
    localparam int          EXC_NOPS    = 16; // stub NOPs at exception handler

    // Encodings for Programs F-H (VER-038)
    localparam logic [31:0] NOP       = 32'h0000_0000;
    localparam logic [31:0] ERET      = 32'h4200_0018;
    localparam logic [31:0] SELF_LOOP = {6'h04, 5'd0, 5'd0, 16'hFFFF}; // beq $0,$0,. (then its delay slot)
    localparam logic [4:0]  CP0_STATUS = 5'd12;
    localparam logic [4:0]  CP0_CAUSE  = 5'd13;
    localparam logic [4:0]  CP0_EPC    = 5'd14;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_exception");
        super.new(name);
    endfunction : new

    function logic [31:0] mtc0(input logic [4:0] rt, input logic [4:0] rd);
        return {6'h10, 5'd4, rt, rd, 11'd0};
    endfunction
    function logic [31:0] mfc0(input logic [4:0] rt, input logic [4:0] rd);
        return {6'h10, 5'd0, rt, rd, 11'd0};
    endfunction
    function logic [31:0] itype(input logic [5:0] op, input logic [4:0] rs,
                                input logic [4:0] rt, input logic [15:0] imm);
        return {op, rs, rt, imm};
    endfunction
    function logic [31:0] rtype(input logic [4:0] rs, input logic [4:0] rt,
                                input logic [4:0] rd, input logic [5:0] funct);
        return {6'h00, rs, rt, rd, 5'd0, funct};
    endfunction

    // Writes `words` into IMEM from physical address `base`.
    task load_words(input logic [31:0] base, input logic [31:0] words [$]);
        mips32_1_sequence_item item;
        foreach (words[i]) begin
            item = mips32_1_sequence_item::type_id::create("imem_word");
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = base + 32'(4 * i);
            item.data    = words[i];
            finish_item(item);
        end
    endtask : load_words

    task run(input int unsigned cycles);
        mips32_1_sequence_item item = mips32_1_sequence_item::type_id::create("run");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = cycles;
        finish_item(item);
    endtask : run

    task set_irq(input logic [5:0] lines);
        mips32_1_sequence_item item = mips32_1_sequence_item::type_id::create("set_irq");
        start_item(item);
        item.op     = MIPS_OP_SET_IRQ;
        item.hw_irq = lines;
        finish_item(item);
    endtask : set_irq

    // A handler that stays put: NOPs, then a branch to itself, so the core cannot run on
    // into whatever an earlier program left in IMEM.
    task load_stub_handler(input logic [31:0] base);
        logic [31:0] words [$];
        repeat (EXC_NOPS - 2) words.push_back(NOP);
        words.push_back(SELF_LOOP);
        words.push_back(NOP);
        load_words(base, words);
    endtask : load_stub_handler

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin

        //-----------------------------------------------------------------
        // The exception handler stub at 0x1FC0_0380: NOPs ending in a branch to
        // itself, so the core waits there after the PC redirects to the vector.
        //-----------------------------------------------------------------
        load_stub_handler(EXC_VEC);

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
        // HW0 (Cause.IP2) is held high. Out of reset Status.IE is 0 and ERL is 1, so
        // the interrupt waits until the program writes Status = BEV | IM2 | IE; it is
        // then taken in the loop that follows, through the general vector (Cause.IV=0).
        program_mem.delete();
        program_mem.push_back(itype(LUI_OP, 5'd0, 5'd8, 16'h0040));
        program_mem.push_back(itype(ORI_OP, 5'd8, 5'd8, 16'h0401));
        program_mem.push_back(mtc0(5'd8, CP0_STATUS));
        program_mem.push_back(NOP);
        program_mem.push_back(SELF_LOOP);
        program_mem.push_back(NOP);
        load_words(BASE_ADDR, program_mem);
        set_irq(6'b000001);
        run(120);
        set_irq(6'b000000);

        //=================================================================
        // Program F2 — Interrupt through the special vector (VER-038)
        //=================================================================
        // As F, with Cause.IV set first: the handler starts at 0xBFC0_0400.
        load_stub_handler(INT_VEC);
        program_mem.delete();
        program_mem.push_back(itype(LUI_OP, 5'd0, 5'd9, 16'h0080));   // Cause.IV
        program_mem.push_back(mtc0(5'd9, CP0_CAUSE));
        program_mem.push_back(itype(LUI_OP, 5'd0, 5'd8, 16'h0040));
        program_mem.push_back(itype(ORI_OP, 5'd8, 5'd8, 16'h0401));
        program_mem.push_back(mtc0(5'd8, CP0_STATUS));
        program_mem.push_back(NOP);
        program_mem.push_back(SELF_LOOP);
        program_mem.push_back(NOP);
        load_words(BASE_ADDR, program_mem);
        set_irq(6'b000001);
        run(120);
        set_irq(6'b000000);

        //=================================================================
        // Program G — One exception after another, with a returning handler (VER-038)
        //=================================================================
        // The handler adds 4 to EPC and returns with ERET, so each faulting
        // instruction is skipped and the next runs. The program first clears
        // Status.ERL (ERET would otherwise go to ErrorEPC). The predictor names the
        // exception each instruction should take, from MIPS32 Release 1 and its own
        // registers, and checks EPC, BadVAddr, the vector and the ERET target.
        program_mem.delete();
        program_mem.push_back(mfc0(5'd26, CP0_EPC));
        program_mem.push_back(itype(ADDIU_OP, 5'd26, 5'd26, 16'd4));
        program_mem.push_back(mtc0(5'd26, CP0_EPC));
        program_mem.push_back(NOP);
        program_mem.push_back(NOP);
        program_mem.push_back(ERET);
        program_mem.push_back(NOP);
        program_mem.push_back(NOP);
        load_words(EXC_VEC, program_mem);

        program_mem.delete();
        program_mem.push_back(itype(LUI_OP,   5'd0, 5'd8, 16'h0040));  // Status = BEV
        program_mem.push_back(mtc0(5'd8, CP0_STATUS));
        program_mem.push_back(itype(LUI_OP,   5'd0, 5'd4, 16'hA000));  // kseg1 alias of physical 0
        program_mem.push_back(itype(ADDIU_OP, 5'd0, 5'd2, 16'd1));     // $2 = 1
        program_mem.push_back(itype(LUI_OP,   5'd0, 5'd5, 16'h7FFF));
        program_mem.push_back(itype(ORI_OP,   5'd5, 5'd5, 16'hFFFF));  // $5 = 0x7FFF_FFFF
        program_mem.push_back(itype(LUI_OP,   5'd0, 5'd7, 16'h8000));  // $7 = 0x8000_0000
        // Address errors
        program_mem.push_back(itype(LW_OP, 5'd4, 5'd1, 16'd1));        // AdEL
        program_mem.push_back(itype(LH_OP, 5'd4, 5'd1, 16'd3));        // AdEL
        program_mem.push_back(itype(LL_OP, 5'd4, 5'd1, 16'd2));        // AdEL
        program_mem.push_back(itype(SW_OP, 5'd4, 5'd2, 16'd2));        // AdES
        program_mem.push_back(itype(SH_OP, 5'd4, 5'd2, 16'd1));        // AdES
        program_mem.push_back(itype(SC_OP, 5'd4, 5'd2, 16'd3));        // AdES
        program_mem.push_back(itype(LH_OP, 5'd4, 5'd1, 16'd2));        // aligned: no exception
        // Overflow
        program_mem.push_back(itype(ADDI_OP, 5'd5, 5'd6, 16'd1));      // 0x7FFF_FFFF + 1: Ov
        program_mem.push_back(rtype(5'd7, 5'd2, 5'd6, SUB_FUNC));      // 0x8000_0000 - 1: Ov
        program_mem.push_back(itype(ADDI_OP, 5'd7, 5'd6, 16'hFFFF));   // 0x8000_0000 - 1: Ov
        program_mem.push_back(rtype(5'd5, 5'd7, 5'd6, ADD_FUNC));      // -1: no exception
        // Traps
        program_mem.push_back(rtype(5'd2, 5'd2, 5'd0, 6'h36));         // TNE $2,$2: not taken
        program_mem.push_back(rtype(5'd2, 5'd0, 5'd0, 6'h36));         // TNE $2,$0: Tr
        program_mem.push_back(rtype(5'd7, 5'd2, 5'd0, 6'h32));         // TLT: Tr
        program_mem.push_back(rtype(5'd7, 5'd2, 5'd0, 6'h33));         // TLTU: not taken
        program_mem.push_back(itype(6'h01, 5'd2, 5'h08, 16'd1));       // TGEI $2,1: Tr
        program_mem.push_back(itype(6'h01, 5'd0, 5'h0C, 16'd0));       // TEQI $0,0: Tr
        program_mem.push_back(itype(6'h01, 5'd2, 5'h0E, 16'd1));       // TNEI $2,1: not taken
        program_mem.push_back(itype(6'h01, 5'd7, 5'h0B, 16'd1));       // TLTIU: not taken
        // Reserved instructions
        program_mem.push_back(itype(6'h01, 5'd0, 5'h05, 16'd0));       // REGIMM rt=5: RI
        program_mem.push_back({6'h1C, 20'd0, 6'h10});                  // SPECIAL2 funct 0x10: RI
        program_mem.push_back(rtype(5'd0, 5'd0, 5'd0, 6'h05));         // SPECIAL funct 0x05: RI
        program_mem.push_back(32'hFC00_0000);                          // opcode 0x3F: RI
        // Coprocessor Unusable: Status.CU1 is clear here (BUG-055)
        program_mem.push_back(itype(6'h31, 5'd4, 5'd1, 16'd0));        // LWC1 $f1,0($4): CpU, CE 1
        program_mem.push_back({6'h11, 5'd4, 5'd2, 5'd1, 11'd0});       // MTC1 $2,$f1: CpU, CE 1
        program_mem.push_back(32'h4800_0000);                          // COP2 (MFC2): CpU, CE 2
        // Branch-likely not taken: the delay slot is annulled (BUG-055)
        program_mem.push_back(itype(6'h14, 5'd0, 5'd2, 16'd1));        // BEQL $0,$2: not taken
        program_mem.push_back(itype(ADDIU_OP, 5'd0, 5'd9, 16'h0099));  //  annulled
        program_mem.push_back(itype(6'h01, 5'd2, 5'h12, 16'd1));       // BLTZALL $2: not taken, links
        program_mem.push_back(itype(ADDIU_OP, 5'd0, 5'd10, 16'h00AA)); //  annulled
        // System calls
        program_mem.push_back({SPECIAL_OP, 20'd7, BREAK_FUNC});        // Bp
        program_mem.push_back({SPECIAL_OP, 20'd9, SYSCALL_FUNC});      // Sys
        program_mem.push_back(itype(ADDIU_OP, 5'd0, 5'd3, 16'h0D0E));  // ran to the end
        program_mem.push_back(SELF_LOOP);
        program_mem.push_back(NOP);
        load_words(BASE_ADDR, program_mem);
        run(program_mem.size() * 24 + 200);  // about 30 cycles per exception and return

        //=================================================================
        // Program H — An exception in a branch delay slot (VER-038)
        //=================================================================
        // SYSCALL in the delay slot of a taken branch: Cause.BD = 1 and EPC is the
        // branch. The handler stays put.
        load_stub_handler(EXC_VEC);
        program_mem.delete();
        program_mem.push_back(itype(ADDIU_OP, 5'd0, 5'd1, 16'd1));
        program_mem.push_back(itype(BEQ_OP, 5'd0, 5'd0, 16'd3));       // taken, to the loop
        program_mem.push_back({SPECIAL_OP, 20'd0, SYSCALL_FUNC});      // delay slot: Sys, BD
        program_mem.push_back(NOP);
        program_mem.push_back(NOP);
        program_mem.push_back(SELF_LOOP);
        program_mem.push_back(NOP);
        load_words(BASE_ADDR, program_mem);
        run(120);
    end
    endtask : body

endclass : mips32_1_sequence_exception
`endif // __MIPS32_1_SEQUENCE_EXCEPTION__SVH
