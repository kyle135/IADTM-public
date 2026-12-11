//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_opcode_sweep
// Description:  Directed opcode sweep sequence.
//               Builds one compact program that touches a broad set of
//               implemented opcodes (integer ALU, branch/jump, load/store,
//               mul/div, and coprocessor transfer instructions).
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_OPCODE_SWEEP__SVH
    `define __MIPS32_1_SEQUENCE_OPCODE_SWEEP__SVH
class mips32_1_sequence_opcode_sweep extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_opcode_sweep this_type_t;
    `uvm_object_utils(mips32_1_sequence_opcode_sweep)

    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0200;
    localparam logic [31:0] DATA_ADDR = 32'h0040_0000;

    function new(string name = "mips32_1_sequence_opcode_sweep");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem[$];
    logic [31:0] addr;
    begin
        //---------------------------------------------------------------------
        // Warm-up NOPs
        // Some runs can miss the very first observed fetch at reset release;
        // keep early instructions side-effect free so WB alignment converges.
        //---------------------------------------------------------------------
        repeat (4) program_mem.push_back(32'h0000_0000);

        // Status.CU1, with BEV and ERL kept: the CP1 instructions below need it, or they take
        // Coprocessor Unusable (BUG-055). The NOP covers the MTC0-to-Status hazard.
        program_mem.push_back({LUI_OP,   5'd0, 5'd1, 16'h2040});    // $1 = 0x20400000
        program_mem.push_back({ORI_OP,   5'd1, 5'd1, 16'h0004});    // $1 = 0x20400004
        program_mem.push_back({6'h10, 5'd4, 5'd1, 5'd12, 11'd0});   // MTC0 $1, Status
        program_mem.push_back(32'h0000_0000);

        //---------------------------------------------------------------------
        // Seed operands
        //---------------------------------------------------------------------
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1, 16'd10});      // $1 = 10
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'd3});       // $2 = 3
        program_mem.push_back({LUI_OP,   5'd0, 5'd20, 16'hA040});   // $20 = DATA_ADDR's kseg1 alias (kuseg is TLB-mapped from reset)

        //---------------------------------------------------------------------
        // Integer ALU sweep
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd3,  5'd0, ADD_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd4,  5'd0, ADDU_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd5,  5'd0, SUB_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd6,  5'd0, SUBU_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd7,  5'd0, AND_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd8,  5'd0, OR_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd9,  5'd0, XOR_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd10, 5'd0, NOR_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd2, 5'd1, 5'd11, 5'd0, SLT_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd2, 5'd1, 5'd12, 5'd0, SLTU_FUNC});

        //---------------------------------------------------------------------
        // Shift sweep
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd1, 5'd13, 5'd2, SLL_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd13, 5'd14, 5'd1, SRL_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd13, 5'd15, 5'd1, SRA_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd2, 5'd1, 5'd16, 5'd0, SLLV_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd2, 5'd13, 5'd17, 5'd0, SRLV_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd2, 5'd13, 5'd18, 5'd0, SRAV_FUNC});

        //---------------------------------------------------------------------
        // Immediate sweep
        //---------------------------------------------------------------------
        program_mem.push_back({ADDI_OP,  5'd1, 5'd19, 16'd7});
        program_mem.push_back({ANDI_OP,  5'd19, 5'd21, 16'h000F});
        program_mem.push_back({ORI_OP,   5'd21, 5'd22, 16'h00F0});
        program_mem.push_back({XORI_OP,  5'd22, 5'd23, 16'h0F0F});
        program_mem.push_back({SLTI_OP,  5'd2, 5'd24, 16'd8});
        program_mem.push_back({SLTIU_OP, 5'd2, 5'd25, 16'd8});
        program_mem.push_back({LUI_OP,   5'd0, 5'd26, 16'h1234});

        //---------------------------------------------------------------------
        // Count-leading and conditional move encodings
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL2_OP, 5'd26, 5'd26, 5'd27, 5'd0, CLZ_FUNC});
        program_mem.push_back({SPECIAL2_OP, 5'd26, 5'd26, 5'd28, 5'd0, CLO_FUNC});
        program_mem.push_back({SPECIAL_OP,  5'd1,  5'd0,  5'd29, 5'd0, MOVZ_FUNC});
        program_mem.push_back({SPECIAL_OP,  5'd1,  5'd2,  5'd30, 5'd0, MOVN_FUNC});

        //---------------------------------------------------------------------
        // Branch / jump sweep
        //---------------------------------------------------------------------
        program_mem.push_back({BEQ_OP, 5'd1, 5'd1, 16'd1});         // taken
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({BNE_OP, 5'd1, 5'd2, 16'd1});         // taken
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h06, 5'd2, 5'd0, 16'd1});          // BLEZ taken (rt=0)
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h07, 5'd1, 5'd0, 16'd1});          // BGTZ taken (rt=0)
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h01, 5'd2, 5'd0, 16'd1});          // BLTZ taken
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h01, 5'd1, 5'd1, 16'd1});          // BGEZ taken
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h01, 5'd1, 5'h11, 16'd1});         // BGEZAL taken
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h01, 5'd2, 5'h10, 16'd1});         // BLTZAL taken
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h14, 5'd1, 5'd1, 16'd1});          // BEQL taken (likely)
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h15, 5'd1, 5'd2, 16'd1});          // BNEL taken (likely)
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h16, 5'd2, 5'd0, 16'd1});          // BLEZL not-taken (likely)
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({6'h17, 5'd1, 5'd0, 16'd1});          // BGTZL taken (likely)
        program_mem.push_back(32'h0000_0000);                        // delay slot

        // Each jump goes to the instruction after its delay slot, worked out from where it
        // sits (program_mem.size() is the index of the word being pushed). Fixed offsets went
        // stale as the program grew, and the J and JAL index was unsized, so the opcode was
        // lost and the word decoded as BLTZAL $31 (VER-036).
        program_mem.push_back({J_OP,   26'((BASE_ADDR + 4 * (program_mem.size() + 2)) >> 2)});
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({JAL_OP, 26'((BASE_ADDR + 4 * (program_mem.size() + 2)) >> 2)});
        program_mem.push_back(32'h0000_0000);                        // delay slot

        // JR and JALR via $31 (a kseg1 address, as the PC is), each loaded just before it.
        program_mem.push_back({LUI_OP, 5'd0, 5'd31, 16'hBFC0});
        program_mem.push_back({ORI_OP, 5'd31, 5'd31, 16'(BASE_ADDR + 4 * (program_mem.size() + 3))});
        program_mem.push_back({SPECIAL_OP, 5'd31, 5'd0, 5'd0, 5'd0, JR_FUNC});
        program_mem.push_back(32'h0000_0000);                        // delay slot
        program_mem.push_back({LUI_OP, 5'd0, 5'd31, 16'hBFC0});
        program_mem.push_back({ORI_OP, 5'd31, 5'd31, 16'(BASE_ADDR + 4 * (program_mem.size() + 3))});
        program_mem.push_back({SPECIAL_OP, 5'd31, 5'd0, 5'd14, 5'd0, JALR_FUNC});
        program_mem.push_back(32'h0000_0000);                        // delay slot

        //---------------------------------------------------------------------
        // Load/store sweep
        //---------------------------------------------------------------------
        program_mem.push_back({SW_OP,  5'd20, 5'd1, 16'd0});
        program_mem.push_back({LW_OP,  5'd20, 5'd2, 16'd0});
        program_mem.push_back({SB_OP,  5'd20, 5'd1, 16'd4});
        program_mem.push_back({LBU_OP, 5'd20, 5'd3, 16'd4});
        program_mem.push_back({SH_OP,  5'd20, 5'd1, 16'd8});
        program_mem.push_back({LHU_OP, 5'd20, 5'd4, 16'd8});
        program_mem.push_back({LB_OP,  5'd20, 5'd5, 16'd4});
        program_mem.push_back({LH_OP,  5'd20, 5'd6, 16'd8});
        // Sign extension of a negative byte and halfword (word-aligned: the driver keys its
        // data memory by exact byte address)
        program_mem.push_back({LUI_OP, 5'd0,  5'd17, 16'h8F8E});
        program_mem.push_back({ORI_OP, 5'd17, 5'd17, 16'hF0F1});    // $17 = 0x8F8EF0F1
        program_mem.push_back({SW_OP,  5'd20, 5'd17, 16'd16});
        program_mem.push_back({LB_OP,  5'd20, 5'd18, 16'd16});      // $18 = 0xFFFFFFF1
        program_mem.push_back({LH_OP,  5'd20, 5'd19, 16'd16});      // $19 = 0xFFFFF0F1
        program_mem.push_back({LUI_OP,   5'd0, 5'd16, 16'hA1B2});
        program_mem.push_back({ORI_OP,   5'd16, 5'd16, 16'hC3D4});
        program_mem.push_back({6'h2A,    5'd20, 5'd16, 16'd13});    // SWL
        program_mem.push_back({6'h2E,    5'd20, 5'd16, 16'd14});    // SWR
        program_mem.push_back({6'h22,    5'd20, 5'd17, 16'd13});    // LWL
        program_mem.push_back({6'h26,    5'd20, 5'd18, 16'd14});    // LWR
        program_mem.push_back({6'h30,    5'd20, 5'd19, 16'd0});     // LL
        program_mem.push_back({6'h38,    5'd20, 5'd19, 16'd4});     // SC

        //---------------------------------------------------------------------
        // Mul/div and Hi/Lo sweep
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd0, 5'd0, MULT_FUNC});
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd7, 5'd0, MFLO_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd8, 5'd0, MFHI_FUNC});

        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd0, 5'd0, DIV_FUNC});
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd9, 5'd0, MFLO_FUNC});
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd10, 5'd0, MFHI_FUNC});

        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd11, 5'd0, MUL_FUNC});
        program_mem.push_back({SPECIAL_OP,  5'd1, 5'd0, 5'd0,  5'd0, MTHI_FUNC});
        program_mem.push_back({SPECIAL_OP,  5'd2, 5'd0, 5'd0,  5'd0, MTLO_FUNC});
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd0,  5'd0, MADD_FUNC});
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd0,  5'd0, MADDU_FUNC});
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd0,  5'd0, MSUB_FUNC});
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd0,  5'd0, MSUBU_FUNC});

        //---------------------------------------------------------------------
        // Coprocessor transfer sweep
        //---------------------------------------------------------------------
        program_mem.push_back({LUI_OP, 5'd0, 5'd12, 16'hDEAD});
        program_mem.push_back({ORI_OP, 5'd12, 5'd12, 16'hBEEF});
        program_mem.push_back({6'h10, 5'd4, 5'd12, 5'd9,  11'd0}); // MTC0 $12, Count
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back(32'h0000_0000);
        program_mem.push_back({6'h10, 5'd0, 5'd13, 5'd9,  11'd0}); // MFC0 $13, Count
        program_mem.push_back({6'h11, 5'd4, 5'd12, 5'd0,  11'd0}); // MTC1 $12, F0
        program_mem.push_back({6'h11, 5'd0, 5'd14, 5'd0,  11'd0}); // MFC1 $14, F0
        program_mem.push_back({6'h11, 5'd2, 5'd15, 5'd0,  11'd0}); // CFC1 $15, FIR
        program_mem.push_back({6'h11, 5'd6, 5'd12, 5'd31, 11'd0}); // CTC1 $12, FCSR
        // TLBWI writes EntryHi 0 at Index 0. Two entries that match the same address make a
        // 4KEc TLBWI/TLBWR take a Machine Check (FEAT-051 step 3), so TLBWR gets its own
        // VPN2, and Wired = 15 pins Random to 15 so a rerun rewrites the same entry.
        program_mem.push_back({6'h10, 5'b10000, 5'd0, 5'd0, 5'd0, 6'b000010}); // TLBWI
        program_mem.push_back({LUI_OP, 5'd0, 5'd12, 16'h0040});                // $12 = 0x0040_0000
        program_mem.push_back({6'h10, 5'd4, 5'd12, 5'd10, 11'd0});             // MTC0 $12, EntryHi
        program_mem.push_back({ORI_OP, 5'd0, 5'd13, 16'd15});
        program_mem.push_back({6'h10, 5'd4, 5'd13, 5'd6,  11'd0});             // MTC0 $13, Wired (Random = 15)
        program_mem.push_back(32'h0000_00C0);                                  // EHB
        program_mem.push_back({6'h10, 5'b10000, 5'd0, 5'd0, 5'd0, 6'b000110}); // TLBWR
        program_mem.push_back(32'h0000_00C0);                                  // EHB
        program_mem.push_back({6'h10, 5'd4, 5'd0, 5'd6,  11'd0});              // MTC0 $0, Wired
        program_mem.push_back({6'h10, 5'd4, 5'd0, 5'd10, 11'd0});              // MTC0 $0, EntryHi

        // SYSCALL, BREAK and the traps are in mips32_1_sequence_exception (VER-038).
        // Here the first of them vectored to 0x1FC0_0380, which is inside this program,
        // so the sweep ran on from there into the same SYSCALL until the run ended, and
        // BREAK and TEQ never executed.

        // Padding for jump targets and drain
        repeat (20) program_mem.push_back(32'h0000_0000);

        //---------------------------------------------------------------------
        // Pre-load a few DMEM words for load opcodes
        //---------------------------------------------------------------------
        item = mips32_1_sequence_item::type_id::create("dmem_seed0");
        start_item(item);
        item.op      = MIPS_OP_LOAD_DMEM;
        item.address = DATA_ADDR;
        item.data    = 32'hA5A5_5A5A;
        finish_item(item);

        item = mips32_1_sequence_item::type_id::create("dmem_seed1");
        start_item(item);
        item.op      = MIPS_OP_LOAD_DMEM;
        item.address = DATA_ADDR + 4;
        item.data    = 32'h1234_5678;
        finish_item(item);

        //---------------------------------------------------------------------
        // Load sweep program to IMEM
        //---------------------------------------------------------------------
        addr = BASE_ADDR;
        foreach (program_mem[i]) begin
            item = mips32_1_sequence_item::type_id::create($sformatf("opcode_sweep_item_%0d", i));
            start_item(item);
            item.op      = MIPS_OP_LOAD_IMEM;
            item.address = addr;
            item.data    = program_mem[i];
            finish_item(item);
            addr = addr + 4;
        end

        //---------------------------------------------------------------------
        // Run
        //---------------------------------------------------------------------
        item = mips32_1_sequence_item::type_id::create("opcode_sweep_run");
        start_item(item);
        item.op         = MIPS_OP_RUN;
        item.run_cycles = program_mem.size() * 5 + 100;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_opcode_sweep
`endif // __MIPS32_1_SEQUENCE_OPCODE_SWEEP__SVH
