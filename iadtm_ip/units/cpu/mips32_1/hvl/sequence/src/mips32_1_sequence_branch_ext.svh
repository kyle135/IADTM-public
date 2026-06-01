//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_branch_ext
// Description:  Tests the extended set of branch and register-jump instructions
//               that are not covered by mips32_1_sequence_branch.
//
//               Instructions exercised:
//                 BGEZ   — Branch if $rs >= 0 (REGIMM, rt=5'd1)
//                 BGTZ   — Branch if $rs > 0
//                 BLEZ   — Branch if $rs <= 0
//                 BLTZ   — Branch if $rs < 0  (REGIMM, rt=5'd0)
//                 BGEZAL — Branch if $rs >= 0 and Link ($31 = PC+8)  (rt=5'd17)
//                 BLTZAL — Branch if $rs < 0  and Link ($31 = PC+8)  (rt=5'd16)
//                 JALR   — Jump And Link Register  (rd = link, rs = target GPR)
//                 JR     — Jump Register
//
//               Program layout (word offsets from BASE_ADDR):
//
//  [0]  ADDIU $1, $0, 5         // $1 = 5  (positive)
//  [1]  ADDIU $2, $0, 0xFFFD    // $2 = -3 (sign-extended: 0xFFFFFFFD)
//
//  BGEZ block — $1=5 >= 0, branch TAKEN, word 4 (poison) is skipped
//  [2]  BGEZ  $1, +2            // target = word [5]
//  [3]  NOP                     // delay slot
//  [4]  ADDIU $10, $0, 0xBAD    // POISON — skipped if branch taken
//  [5]  ADDIU $3,  $0, 1        // $3 = 1
//
//  BGTZ block — $1=5 > 0, branch TAKEN
//  [6]  BGTZ  $1, +2            // target = word [9]
//  [7]  NOP
//  [8]  ADDIU $10, $0, 0xBAD    // POISON
//  [9]  ADDIU $4,  $0, 2        // $4 = 2
//
//  BLEZ block — $2=-3 <= 0, branch TAKEN
//  [10] BLEZ  $2, +2            // target = word [13]
//  [11] NOP
//  [12] ADDIU $10, $0, 0xBAD    // POISON
//  [13] ADDIU $5,  $0, 3        // $5 = 3
//
//  BLTZ block — $2=-3 < 0, branch TAKEN
//  [14] BLTZ  $2, +2            // target = word [17]
//  [15] NOP
//  [16] ADDIU $10, $0, 0xBAD    // POISON
//  [17] ADDIU $6,  $0, 4        // $6 = 4
//
//  BGEZAL block — $1=5 >= 0, TAKEN; $31 = PC_of_BGEZAL + 8
//  [18] BGEZAL $1, +2           // target = word [21]; $31 = BASE+18*4+8
//  [19] NOP
//  [20] ADDIU $10, $0, 0xBAD    // POISON
//  [21] ADDIU $7,  $0, 5        // $7 = 5
//
//  BLTZAL block — $2=-3 < 0, TAKEN; $31 = PC_of_BLTZAL + 8
//  [22] BLTZAL $2, +2           // target = word [25]; $31 = BASE+22*4+8
//  [23] NOP
//  [24] ADDIU $10, $0, 0xBAD    // POISON
//  [25] ADDIU $8,  $0, 6        // $8 = 6
//
//  JALR block — load target address, then JALR
//  [26] LUI   $15, BASE[31:16]  // $15[31:16] = 0x1FC0
//  [27] ORI   $15, $15, 0x7C    // $15 = BASE + 31*4 = BASE + 0x7C  (target)
//  [28] JALR  $14, $15          // jump to word[31]; $14 = BASE+28*4+8
//  [29] NOP                     // delay slot
//  [30] ADDIU $10, $0, 0xBAD    // POISON
//  [31] ADDIU $9,  $0, 7        // $9 = 7
//
//  JR block — load target address, then JR
//  [32] LUI   $15, BASE[31:16]  // $15[31:16] = 0x1FC0
//  [33] ORI   $15, $15, 0x90    // $15 = BASE + 36*4 = BASE + 0x90  (target)
//  [34] JR    $15               // jump to word[36]
//  [35] NOP                     // delay slot
//  [36] NOP                     // JR landing pad
//  [37] NOP                     // end
//
//  NOTE: For BGEZ/BLTZ/BGEZAL/BLTZAL the opcode field is REGIMM (6'h01).
//  The 5-bit rt field selects which REGIMM instruction:
//    rt=5'd1  → BGEZ     rt=5'd17 → BGEZAL
//    rt=5'd0  → BLTZ     rt=5'd16 → BLTZAL
//
//  The branch offset encodes a word displacement from PC+4:
//    target = (PC + 4) + (sign_extend(offset) × 4)
//  offset=+2 → target = PC + 12 = word N+3  (skips words N+1 delay slot, N+2)
//  Wait: delay slot is at N+1, target = N+3, so only word N+2 is skipped.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_BRANCH_EXT__SVH
    `define __MIPS32_1_SEQUENCE_BRANCH_EXT__SVH
class mips32_1_sequence_branch_ext extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_branch_ext this_type_t;
    `uvm_object_utils(mips32_1_sequence_branch_ext)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0000; // Reset / boot vector

    // REGIMM rt-field encodings (5-bit sub-opcode within opcode 6'h01)
    localparam logic [4:0] REGIMM_BLTZ   = 5'd0;
    localparam logic [4:0] REGIMM_BGEZ   = 5'd1;
    localparam logic [4:0] REGIMM_BLTZAL = 5'd16;
    localparam logic [4:0] REGIMM_BGEZAL = 5'd17;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_branch_ext");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin
        // ----- [0,1] Seed registers -----------------------------------------
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1,  16'd5});      // $1 =  5 (positive)
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2,  16'hFFFD});   // $2 = -3 (negative)

        // ----- [2..5] BGEZ block ($1=5 >= 0, TAKEN) ------------------------
        // REGIMM opcode=6'h01, rt=REGIMM_BGEZ, offset=+2 → target=word[5]
        program_mem.push_back({6'h01, 5'd1, REGIMM_BGEZ,   16'd2}); // BGEZ  $1, +2
        program_mem.push_back(32'h0000_0000);                        // NOP (delay slot)
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});   // POISON [4]
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd3,  16'd1});      // $3 = 1 [5]

        // ----- [6..9] BGTZ block ($1=5 > 0, TAKEN) -------------------------
        // BGTZ: opcode=6'h07, rt=5'd0, offset=+2 → target=word[9]
        program_mem.push_back({6'h07, 5'd1, 5'd0,         16'd2}); // BGTZ  $1, +2
        program_mem.push_back(32'h0000_0000);                        // NOP
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});   // POISON [8]
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd4,  16'd2});      // $4 = 2 [9]

        // ----- [10..13] BLEZ block ($2=-3 <= 0, TAKEN) ---------------------
        // BLEZ: opcode=6'h06, rt=5'd0, offset=+2 → target=word[13]
        program_mem.push_back({6'h06, 5'd2, 5'd0,         16'd2}); // BLEZ  $2, +2
        program_mem.push_back(32'h0000_0000);                        // NOP
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});   // POISON [12]
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd5,  16'd3});      // $5 = 3 [13]

        // ----- [14..17] BLTZ block ($2=-3 < 0, TAKEN) ----------------------
        // REGIMM opcode=6'h01, rt=REGIMM_BLTZ, offset=+2 → target=word[17]
        program_mem.push_back({6'h01, 5'd2, REGIMM_BLTZ,  16'd2}); // BLTZ  $2, +2
        program_mem.push_back(32'h0000_0000);                        // NOP
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});   // POISON [16]
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd6,  16'd4});      // $6 = 4 [17]

        // ----- [18..21] BGEZAL block ($1=5 >= 0, TAKEN, $31=PC_brnch+8) ---
        // REGIMM opcode=6'h01, rt=REGIMM_BGEZAL, offset=+2 → target=word[21]
        program_mem.push_back({6'h01, 5'd1, REGIMM_BGEZAL, 16'd2}); // BGEZAL $1, +2
        program_mem.push_back(32'h0000_0000);                        // NOP
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});   // POISON [20]
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd7,  16'd5});      // $7 = 5 [21]

        // ----- [22..25] BLTZAL block ($2=-3 < 0, TAKEN, $31=PC_brnch+8) ---
        // REGIMM opcode=6'h01, rt=REGIMM_BLTZAL, offset=+2 → target=word[25]
        program_mem.push_back({6'h01, 5'd2, REGIMM_BLTZAL, 16'd2}); // BLTZAL $2, +2
        program_mem.push_back(32'h0000_0000);                        // NOP
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});   // POISON [24]
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd8,  16'd6});      // $8 = 6 [25]

        // ----- [26..31] JALR block ------------------------------------------
        // Load target = BASE + 31*4 = 0x1FC0_0000 + 0x7C = 0x1FC0_007C into $15
        // BASE lower 16 bits = 0x0000, so ORI just adds the offset.
        program_mem.push_back({LUI_OP,  5'd0,  5'd15, 16'h1FC0});   // $15 = 0x1FC00000
        program_mem.push_back({ORI_OP,  5'd15, 5'd15, 16'h007C});   // $15 = 0x1FC0007C
        // JALR $14, $15 → {SPECIAL_OP, rs=$15, rt=0, rd=$14, shamt=0, JALR_FUNC}
        // link $14 = PC_of_JALR + 8 = BASE+28*4+8 = 0x1FC00078
        program_mem.push_back({SPECIAL_OP, 5'd15, 5'd0, 5'd14, 5'd0, JALR_FUNC});
        program_mem.push_back(32'h0000_0000);                        // NOP (delay slot) [29]
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd10, 16'h0BAD});   // POISON [30]
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd9,  16'd7});      // $9 = 7 [31] ← JALR target

        // ----- [32..37] JR block --------------------------------------------
        // Load target = BASE + 36*4 = 0x1FC0_0000 + 0x90 = 0x1FC0_0090 into $15
        program_mem.push_back({LUI_OP,  5'd0,  5'd15, 16'h1FC0});   // $15 = 0x1FC00000
        program_mem.push_back({ORI_OP,  5'd15, 5'd15, 16'h0090});   // $15 = 0x1FC00090
        // JR $15 → {SPECIAL_OP, rs=$15, rt=0, rd=0, shamt=0, JR_FUNC}
        program_mem.push_back({SPECIAL_OP, 5'd15, 5'd0, 5'd0, 5'd0, JR_FUNC});
        program_mem.push_back(32'h0000_0000);                        // NOP (delay slot) [35]
        program_mem.push_back(32'h0000_0000);                        // NOP (JR target) [36]
        program_mem.push_back(32'h0000_0000);                        // NOP end [37]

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
        item.run_cycles = program_mem.size() * 4 + 30;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_branch_ext
`endif // __MIPS32_1_SEQUENCE_BRANCH_EXT__SVH
