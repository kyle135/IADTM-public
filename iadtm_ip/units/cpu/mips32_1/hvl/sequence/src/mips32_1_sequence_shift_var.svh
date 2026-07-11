//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_shift_var
// Description:  Tests variable-shift instructions — SLLV, SRLV, SRAV.
//               Unlike SLL/SRL/SRA (which use a 5-bit shamt constant in the
//               instruction word), these instructions read the shift amount
//               from the low-order 5 bits of a GPR at runtime.
//
//               Instructions exercised:
//                 SLLV  $rd, $rt, $rs  — $rd = $rt << $rs[4:0]  (logical)
//                 SRLV  $rd, $rt, $rs  — $rd = $rt >> $rs[4:0]  (logical)
//                 SRAV  $rd, $rt, $rs  — $rd = $rt >>> $rs[4:0] (arithmetic)
//
//               Two values are tested for arithmetic-right-shift:
//                 positive (MSB=0):  SRAV behaves identically to SRLV
//                 negative (MSB=1):  SRAV sign-extends with 1s
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_SHIFT_VAR__SVH
    `define __MIPS32_1_SEQUENCE_SHIFT_VAR__SVH
class mips32_1_sequence_shift_var extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_shift_var this_type_t;
    `uvm_object_utils(mips32_1_sequence_shift_var)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR = 32'h1FC0_0200; // Reset / boot vector

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_shift_var");
        super.new(name);
    endfunction : new

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    begin
        //---------------------------------------------------------------------
        // Seed operands
        //   $1 = 8          (shift amount — only $1[4:0] = 8 is used)
        //   $2 = 0x12345678 (positive test value)
        //   $6 = 0x80000000 (negative test value — MSB set, useful for SRAV)
        //---------------------------------------------------------------------
        program_mem.push_back({ADDIU_OP, 5'd0, 5'd1, 16'd8});          // $1 = 8
        program_mem.push_back({LUI_OP,   5'd0, 5'd2, 16'h1234});       // $2 = 0x12340000
        program_mem.push_back({ORI_OP,   5'd2, 5'd2, 16'h5678});       // $2 = 0x12345678
        program_mem.push_back({LUI_OP,   5'd0, 5'd6, 16'h8000});       // $6 = 0x80000000

        //---------------------------------------------------------------------
        // SLLV  $3, $2, $1  →  $3 = 0x12345678 << 8 = 0x34567800
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd3, 5'd0, SLLV_FUNC}); // $3 = 0x34567800

        //---------------------------------------------------------------------
        // SRLV  $4, $2, $1  →  $4 = 0x12345678 >> 8 = 0x00123456  (logical, zeros in)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd4, 5'd0, SRLV_FUNC}); // $4 = 0x00123456

        //---------------------------------------------------------------------
        // SRAV  $5, $2, $1  →  $5 = 0x12345678 >>> 8 = 0x00123456  (arithmetic, MSB=0 → same as SRL)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd2, 5'd5, 5'd0, SRAV_FUNC}); // $5 = 0x00123456

        //---------------------------------------------------------------------
        // SRAV  $7, $6, $1  →  $7 = 0x80000000 >>> 8 = 0xFF800000  (sign-extended: MSB=1)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd1, 5'd6, 5'd7, 5'd0, SRAV_FUNC}); // $7 = 0xFF800000

        //---------------------------------------------------------------------
        // SLLV with shift amount = 0  →  result unchanged
        //   $8 = 0  (zero shift amount)
        //   $9 = $2 << 0 = 0x12345678
        //---------------------------------------------------------------------
        program_mem.push_back({ADDIU_OP,   5'd0, 5'd8, 16'd0});        // $8 = 0
        program_mem.push_back({SPECIAL_OP, 5'd8, 5'd2, 5'd9, 5'd0, SLLV_FUNC}); // $9 = 0x12345678

        //---------------------------------------------------------------------
        // SRLV with shift amount = 31  →  logical SR by 31 bits
        //   $10 = 31
        //   $11 = 0x12345678 >> 31 = 0x00000000 (MSB of $2 is 0)
        //---------------------------------------------------------------------
        program_mem.push_back({ADDIU_OP,   5'd0, 5'd10, 16'd31});      // $10 = 31
        program_mem.push_back({SPECIAL_OP, 5'd10, 5'd2, 5'd11, 5'd0, SRLV_FUNC}); // $11 = 0

        //---------------------------------------------------------------------
        // SRAV with shift amount = 31 on negative value
        //   $12 = 0x80000000 >>> 31 = 0xFFFFFFFF  (all bits = sign bit)
        //---------------------------------------------------------------------
        program_mem.push_back({SPECIAL_OP, 5'd10, 5'd6, 5'd12, 5'd0, SRAV_FUNC}); // $12 = 0xFFFFFFFF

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
        item.run_cycles = program_mem.size() * 4 + 20;
        finish_item(item);
    end
    endtask : body

endclass : mips32_1_sequence_shift_var
`endif // __MIPS32_1_SEQUENCE_SHIFT_VAR__SVH
