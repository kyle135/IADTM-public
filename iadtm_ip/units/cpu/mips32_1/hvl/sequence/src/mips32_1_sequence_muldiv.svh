//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_muldiv
// Description:  Tests all multiply and divide instructions along with the
//               Hi/Lo accumulator register move instructions.
//
//               Instructions exercised:
//                 MULT   — signed 32×32 → Hi:Lo
//                 MULTU  — unsigned 32×32 → Hi:Lo
//                 MUL    — signed 32×32 lower 32 bits → GPR (SPECIAL2)
//                 DIV    — signed divide: Lo=quotient, Hi=remainder
//                 DIVU   — unsigned divide
//                 MADD   — multiply-accumulate signed Hi:Lo
//                 MADDU  — multiply-accumulate unsigned Hi:Lo
//                 MSUB   — multiply-subtract signed Hi:Lo
//                 MSUBU  — multiply-subtract unsigned Hi:Lo
//                 MFHI   — Move From Hi register
//                 MFLO   — Move From Lo register
//                 MTHI   — Move To Hi register
//                 MTLO   — Move To Lo register
//
//               NOTE: MIPS32 requires at least two intervening instructions
//               between a MULT/DIV and the following MFHI/MFLO.  Two explicit
//               NOP words are inserted after each multiply/divide to satisfy
//               this hazard without relying on the interlocking stall logic.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_MULDIV__SVH
    `define __MIPS32_1_SEQUENCE_MULDIV__SVH
class mips32_1_sequence_muldiv extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_muldiv this_type_t;
    `uvm_object_utils(mips32_1_sequence_muldiv)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0000; // Reset / boot vector

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_muldiv");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin
        //---------------------------------------------------------------------
        // Seed GPRs with operands
        //   $1 = 10   $2 = 3   (10 × 3 = 30, 10 ÷ 3 = 3 rem 1)
        //---------------------------------------------------------------------
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1, 16'd10});  // $1 = 10
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'd3});   // $2 = 3

        //---------------------------------------------------------------------
        // MULT  $1, $2  →  Hi:Lo = 10 × 3 = 30  (signed)
        // Two NOPs guarantee MFHI/MFLO see the committed result.
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd0, 5'd0, MULT_FUNC});
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd3, 5'd0, MFLO_FUNC}); // $3 = Lo = 30
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd4, 5'd0, MFHI_FUNC}); // $4 = Hi =  0

        //---------------------------------------------------------------------
        // MULTU  $1, $2  →  Hi:Lo = 10 × 3 = 30  (unsigned)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd0, 5'd0, MULTU_FUNC});
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd5, 5'd0, MFLO_FUNC}); // $5 = 30
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd6, 5'd0, MFHI_FUNC}); // $6 =  0

        //---------------------------------------------------------------------
        // MUL  $7, $1, $2  →  $7 = (10 × 3)[31:0] = 30  (SPECIAL2, to GPR)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd7, 5'd0, MUL_FUNC}); // $7 = 30

        //---------------------------------------------------------------------
        // DIV  $1, $2  →  Lo = 3 (quotient),  Hi = 1 (remainder)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd0, 5'd0, DIV_FUNC});
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd8, 5'd0, MFLO_FUNC});  // $8 = 3
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd9, 5'd0, MFHI_FUNC});  // $9 = 1

        //---------------------------------------------------------------------
        // DIVU  $1, $2  →  Lo = 3,  Hi = 1  (unsigned)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd0, 5'd0, DIVU_FUNC});
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd10, 5'd0, MFLO_FUNC}); // $10 = 3
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd11, 5'd0, MFHI_FUNC}); // $11 = 1

        //---------------------------------------------------------------------
        // MTHI / MTLO  — write known values, then read back
        //   $12 = 0x1234_0000,  $13 = 0x0000_5678
        //---------------------------------------------------------------------
        program_mem.push_back({LUI_OP, 5'd0, 5'd12, 16'h1234});  // $12 = 0x12340000
        program_mem.push_back({LUI_OP, 5'd0, 5'd13, 16'h5678});  // $13 = 0x56780000
        program_mem.push_back({SPECIAL_OP, 5'd12, 5'd0, 5'd0, 5'd0, MTHI_FUNC}); // Hi = $12
        program_mem.push_back({SPECIAL_OP, 5'd13, 5'd0, 5'd0, 5'd0, MTLO_FUNC}); // Lo = $13
        program_mem.push_back(32'h0000_0000);                    // NOP (hazard after MTHI/MTLO)
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd14, 5'd0, MFHI_FUNC}); // $14 = 0x12340000
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd15, 5'd0, MFLO_FUNC}); // $15 = 0x56780000

        //---------------------------------------------------------------------
        // MADD  $1, $2  →  Hi:Lo += 10 × 3 = 30
        //   Before: Hi = 0x12340000, Lo = 0x56780000
        //   After:  Hi:Lo = 0x12340000_56780000 + 30
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd0, 5'd0, MADD_FUNC});
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd16, 5'd0, MFLO_FUNC}); // $16 = Lo
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd17, 5'd0, MFHI_FUNC}); // $17 = Hi

        //---------------------------------------------------------------------
        // MADDU  $1, $2  →  Hi:Lo += 10 × 3  (unsigned)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd0, 5'd0, MADDU_FUNC});
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd18, 5'd0, MFLO_FUNC}); // $18 = Lo
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd19, 5'd0, MFHI_FUNC}); // $19 = Hi

        //---------------------------------------------------------------------
        // MSUB — restore Hi:Lo to a known value first, then subtract
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd12, 5'd0, 5'd0, 5'd0, MTHI_FUNC}); // Hi = 0x12340000
        program_mem.push_back({SPECIAL_OP, 5'd13, 5'd0, 5'd0, 5'd0, MTLO_FUNC}); // Lo = 0x56780000
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd0, 5'd0, MSUB_FUNC}); // Hi:Lo -= 30
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd20, 5'd0, MFLO_FUNC}); // $20 = Lo
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd21, 5'd0, MFHI_FUNC}); // $21 = Hi

        //---------------------------------------------------------------------
        // MSUBU — unsigned
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd12, 5'd0, 5'd0, 5'd0, MTHI_FUNC}); // Hi = 0x12340000
        program_mem.push_back({SPECIAL_OP, 5'd13, 5'd0, 5'd0, 5'd0, MTLO_FUNC}); // Lo = 0x56780000
        program_mem.push_back({SPECIAL2_OP, 5'd1, 5'd2, 5'd0, 5'd0, MSUBU_FUNC});// Hi:Lo -= 30 (u)
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back(32'h0000_0000);                    // NOP
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd22, 5'd0, MFLO_FUNC}); // $22 = Lo
        program_mem.push_back({SPECIAL_OP, 5'd0, 5'd0, 5'd23, 5'd0, MFHI_FUNC}); // $23 = Hi

        // Trailing NOP to flush pipeline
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
        item.run_cycles = program_mem.size() * 4 + 30;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_muldiv
`endif // __MIPS32_1_SEQUENCE_MULDIV__SVH
