//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_move
// Description:  Tests conditional-move, count-leading-bits, and signed
//               immediate-add instructions not exercised by the ALU sequence.
//
//               Instructions exercised:
//                 MOVZ  $rd, $rs, $rt  — $rd ← $rs  if  $rt == 0
//                 MOVN  $rd, $rs, $rt  — $rd ← $rs  if  $rt != 0
//                 CLZ   $rd, $rs       — $rd = count of leading 0-bits in $rs
//                 CLO   $rd, $rs       — $rd = count of leading 1-bits in $rs
//                 ADDI  $rt, $rs, imm  — $rt = $rs + sign_extend(imm)
//                                        (signed, may trap on overflow; differs
//                                        from ADDIU which never traps)
//
//               Expected register results (annotated inline):
//                 $3 = 42  (source value for conditional moves)
//                 $4 = 42  (MOVZ taken:  $2 == 0)
//                 $5 = 0   (MOVZ not-taken: $1 != 0, $5 stays 0)
//                 $6 = 42  (MOVN taken:  $1 != 0)
//                 $7 = 0   (MOVN not-taken: $2 == 0, $7 stays 0)
//                 $8 = 26  (CLZ of 42 = 0x2A: 26 leading zeros)
//                 $10 = 4  (CLO of 0xF0000000: 4 leading ones)
//                 $12 = 150 (ADDI 100 + 50)
//                 $13 = 50  (ADDI 100 + (-50), sign-extended immediate)
//
//               CLO/CLZ SPECIAL2 instruction format:
//                 {SPECIAL2_OP(6), rs(5), rs(5), rd(5), 5'd0, func(6)}
//               The MIPS32 ABI requires rs == rt for CLO/CLZ.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_MOVE__SVH
    `define __MIPS32_1_SEQUENCE_MOVE__SVH
class mips32_1_sequence_move extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_move this_type_t;
    `uvm_object_utils(mips32_1_sequence_move)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0000; // Reset / boot vector

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_move");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin
        //---------------------------------------------------------------------
        // Seed registers
        //   $1 = 5    (nonzero — condition register for MOVN / negative-MOVZ)
        //   $2 = 0    (zero    — condition register for MOVZ / negative-MOVN)
        //   $3 = 42   (source value to move conditionally)
        //---------------------------------------------------------------------
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1, 16'd5});   // $1 = 5
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd2, 16'd0});   // $2 = 0
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd3, 16'd42});  // $3 = 42

        //---------------------------------------------------------------------
        // MOVZ  $4, $3, $2  →  $4 = $3 if $2==0  →  $4 = 42  (condition met)
        // {SPECIAL_OP, rs=$3, rt=$2, rd=$4, shamt=0, MOVZ_FUNC}
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd3, 5'd2, 5'd4, 5'd0, MOVZ_FUNC}); // $4 = 42

        //---------------------------------------------------------------------
        // MOVZ  $5, $3, $1  →  $5 unchanged ($1=5 != 0, condition not met)
        // $5 was never written, so its reset value (0) is preserved.
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd3, 5'd1, 5'd5, 5'd0, MOVZ_FUNC}); // $5 = 0

        //---------------------------------------------------------------------
        // MOVN  $6, $3, $1  →  $6 = $3 if $1!=0  →  $6 = 42  (condition met)
        // {SPECIAL_OP, rs=$3, rt=$1, rd=$6, shamt=0, MOVN_FUNC}
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd3, 5'd1, 5'd6, 5'd0, MOVN_FUNC}); // $6 = 42

        //---------------------------------------------------------------------
        // MOVN  $7, $3, $2  →  $7 unchanged ($2=0, condition not met)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd3, 5'd2, 5'd7, 5'd0, MOVN_FUNC}); // $7 = 0

        //---------------------------------------------------------------------
        // CLZ  $8, $3  →  count leading zeros of $3 = 42 = 0x0000_002A
        //   0x0000_002A = 0b0000_0000_0000_0000_0000_0000_0010_1010
        //   26 leading zeros (bit 31 downto bit 6 are 0, bit 5 is 1)
        //   Wait: 42 = 0b101010, so MSB at bit 5. Leading zeros = 32-6 = 26. ✓
        // SPECIAL2 format: {SPECIAL2_OP, rs, rs, rd, 5'd0, CLZ_FUNC}  (rt=rs)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL2_OP, 5'd3, 5'd3, 5'd8, 5'd0, CLZ_FUNC}); // $8 = 26

        //---------------------------------------------------------------------
        // CLO  $10, $9  →  count leading ones of $9 = 0xF000_0000
        //   0xF000_0000 = 0b1111_0000_...  →  4 leading ones
        // Load $9 = 0xF000_0000 first:
        //   LUI $9, 0xF000  →  $9 = 0xF0000000  (upper 16 bits set to 0xF000)
        //---------------------------------------------------------------------
        program_mem.push_back({LUI_OP,     5'd0, 5'd9,  16'hF000});              // $9 = 0xF0000000
        program_mem.push_back({SPECIAL2_OP, 5'd9, 5'd9, 5'd10, 5'd0, CLO_FUNC}); // $10 = 4

        //---------------------------------------------------------------------
        // CLZ edge case: CLZ of 0x0000_0000 = 32
        //   $11 = 0 (already 0 from reset; use ADDIU $0 to be explicit)
        //   $12 = CLZ($11) = 32  (all 32 bits are zero)
        //---------------------------------------------------------------------
        program_mem.push_back({ADDIU_OP,    5'd0, 5'd11, 16'd0});                // $11 = 0
        program_mem.push_back({SPECIAL2_OP, 5'd11, 5'd11, 5'd12, 5'd0, CLZ_FUNC}); // $12 = 32

        //---------------------------------------------------------------------
        // ADDI  $13, $11, 50  →  $13 = 0 + 50 = 50   (positive immediate)
        // ADDI opcode = 6'h08 = ADDI_OP
        //---------------------------------------------------------------------
        program_mem.push_back({ADDIU_OP, 5'd0,  5'd14, 16'd100}); // $14 = 100 (base value)
        program_mem.push_back({ADDI_OP,  5'd14, 5'd15, 16'd50});  // $15 = 100 + 50 = 150

        //---------------------------------------------------------------------
        // ADDI with negative immediate:  $16 = 100 + (-50) = 50
        //   -50 in 16-bit two's complement = 0xFFCE
        //---------------------------------------------------------------------
        program_mem.push_back({ADDI_OP, 5'd14, 5'd16, 16'hFFCE}); // $16 = 50

        //---------------------------------------------------------------------
        // ADDI with sign-extended small positive immediate: $17 = 100 + 7 = 107
        //---------------------------------------------------------------------
        program_mem.push_back({ADDI_OP, 5'd14, 5'd17, 16'd7}); // $17 = 107

        // Trailing NOP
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
        item.run_cycles = program_mem.size() * 4 + 20;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_move
`endif // __MIPS32_1_SEQUENCE_MOVE__SVH
