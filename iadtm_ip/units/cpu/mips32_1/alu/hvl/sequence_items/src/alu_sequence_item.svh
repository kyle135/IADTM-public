//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:     alu_sequence_item
// Description:
// Dependencies:   
//----------------------------------------------------------------------------
`ifndef __ALU_SEQUENCEITEM__SVH
   `define __ALU_SEQUENCEITEM__SVH

class  alu_sequence_item extends uvm_sequence_item;
    typedef alu_sequence_item this_type_t;
    
    //---------------------------------------------------------------------------------------------
    // Class Parameters
    //---------------------------------------------------------------------------------------------
    parameter integer D = 32;

    //---------------------------------------------------------------------------------------------
    // Class Attributes
    //---------------------------------------------------------------------------------------------
    typedef union packed {                  // Register (R-Type) CPU instruction Format
        logic [D-1:0] instruction;          // 32-bit instruction word
        struct packed {                     //
            logic [5:0] OpCode;             // 6-bit primary operation code
            logic [4:0] RegisterAddress_A;  // 5-bit specifier for the source register
            logic [4:0] RegisterAddress_B;  // 5-bit specifier for the target (source/destination) 
            //                              // register or used to specify functions within the 
            //                              // primary opcode REGIMM
            logic [4:0] RegisterAddress_C;  // 5-bit specifier for the destination register
            logic [4:0] ShiftAmount;        // 5-bit shift amount
            logic [5:0] FuncCode;           // 6-bit function field used to specify functions 
            //                              // within the primary opcode SPECIAL
        } instruction_fields;               //
    } instruction_r_t;                      //

    typedef union packed {                  // Immediate (I-Type) CPU instruction Format
        logic [D-1:0] instruction;          // 32-bit instruction word
        struct packed {                     //
            logic [ 5:0] OpCode;            // 6-bit primary operation code
            logic [ 4:0] RegisterAddress_A; // 5-bit specifier for the source register
            logic [ 4:0] RegisterAddress_B; // 5-bit specifier for the target (source/destination)
            //                              // register or used to specify functions within the 
            //                              // primary opcode REGIMM
            logic [15:0] Immediate;         // 16-bit signed immediate used for logical operands, 
            //                              // arithmetic signed operands, load/store address byte
            //                              // offsets, and PC-relative branch signed instruction 
            //                              // displacement
        } instruction_fields;               //
    } instruction_i_t;                      //

    typedef union packed {                  // jump (J-Type) CPU instruction Format
        logic [D-1:0] instruction;          // 32-bit instruction word
        struct packed {                     //
            logic [ 5:0] OpCode;            // 6-bit primary operation code
            logic [25:0] TargetAddress;     // 26-bit index shifted left two bits to supply the low
            //                              // -order 28 bits of the jump target address
        } instruction_fields;               //
    } instruction_j_t;                      //

    typedef union packed {                  //
        instruction_r_t r_instruction;      // R-Type instruction
        instruction_i_t i_instruction;      // I-Type instruction
        instruction_j_t j_instruction;      // J-Type instruction
    } instruction_t;                        //

    rand instruction_t instruction;         // Encoded alu Operation Commands from alu Decoder
    rand logic [D-1:0] program_counter;      // Program counter
    rand logic [D-1:0] gpr_a;               // General Purpose Register A
    rand logic [D-1:0] gpr_b;               // General Purpose Register B
    rand logic [D-1:0] gpr_c;               // General Purpose Register C
    rand logic [D-1:0] SPR_h;               // Special Purpose Register High
    rand logic [D-1:0] SPR_l;               // Special Purpose Register Low

    // Fields the architecture requires to be zero are zero, so every word is a legal
    // encoding of the instruction it names; the alu does not decode some instructions
    // whose zero fields are set (DIV and DIVU with rd or sa set, SRA with rs set, the
    // SPECIAL2 multiplies with sa set). CLO and CLZ also need rt = rd.
    constraint c_zero_fields {
        if (instruction.r_instruction.instruction_fields.OpCode == SPECIAL_OP) {
            // rs: shifts by an immediate
            if (instruction.r_instruction.instruction_fields.FuncCode inside {SLL_FUNC, SRA_FUNC, MFHI_FUNC, MFLO_FUNC})
                instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd0;
            // SRL with rs = 1 is ROTR (Release 2)
            if (instruction.r_instruction.instruction_fields.FuncCode == SRL_FUNC)
                instruction.r_instruction.instruction_fields.RegisterAddress_A inside {5'd0, 5'd1};
            // SRLV with sa = 1 is ROTRV (Release 2)
            if (instruction.r_instruction.instruction_fields.FuncCode == SRLV_FUNC)
                instruction.r_instruction.instruction_fields.ShiftAmount inside {5'd0, 5'd1};
            // rt: moves from or to Hi and Lo
            if (instruction.r_instruction.instruction_fields.FuncCode inside {MFHI_FUNC, MFLO_FUNC, MTHI_FUNC, MTLO_FUNC})
                instruction.r_instruction.instruction_fields.RegisterAddress_B == 5'd0;
            // rd: moves to Hi and Lo, multiply and divide into Hi and Lo
            if (instruction.r_instruction.instruction_fields.FuncCode inside {MTHI_FUNC, MTLO_FUNC, MULT_FUNC, MULTU_FUNC, DIV_FUNC, DIVU_FUNC})
                instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd0;
            // sa: everything but the shifts by an immediate
            if (!(instruction.r_instruction.instruction_fields.FuncCode inside {SLL_FUNC, SRL_FUNC, SRA_FUNC, SRLV_FUNC}))
                instruction.r_instruction.instruction_fields.ShiftAmount == 5'd0;
        }
        // SPECIAL3 (Release 2): EXT, INS, and BSHFL with rs = 0 and sa selecting WSBH, SEB or SEH
        if (instruction.r_instruction.instruction_fields.OpCode == SPECIAL3_OP) {
            instruction.r_instruction.instruction_fields.FuncCode inside {6'h00, 6'h04, BSHFL_FUNC};
            if (instruction.r_instruction.instruction_fields.FuncCode == BSHFL_FUNC) {
                instruction.r_instruction.instruction_fields.RegisterAddress_A == 5'd0;
                instruction.r_instruction.instruction_fields.ShiftAmount inside {5'h02, 5'h10, 5'h18};
            }
        }
        if (instruction.r_instruction.instruction_fields.OpCode == SPECIAL2_OP) {
            instruction.r_instruction.instruction_fields.ShiftAmount == 5'd0;
            if (instruction.r_instruction.instruction_fields.FuncCode inside {MADD_FUNC, MADDU_FUNC, MSUB_FUNC, MSUBU_FUNC})
                instruction.r_instruction.instruction_fields.RegisterAddress_C == 5'd0;
            if (instruction.r_instruction.instruction_fields.FuncCode inside {CLO_FUNC, CLZ_FUNC})
                instruction.r_instruction.instruction_fields.RegisterAddress_B ==
                instruction.r_instruction.instruction_fields.RegisterAddress_C;
        }
    }
    //---------------------------------------------------------------------------------------------
    // Output Fields (captured from DUT)
    //---------------------------------------------------------------------------------------------
    logic [$clog2(32)-1:0] ex_c_adr;        // GPR c write back address
    logic [D-1:0]          ex_c_dat;        // GPR c write back data
    logic                  ex_c_val;        // GPR c write back enable
    logic [D-1:0]          ex_h_dat;        // SPR h write back data
    logic                  ex_h_val;        // SPR h write back enable
    logic [D-1:0]          ex_l_dat;        // SPR l write back data
    logic                  ex_l_val;        // SPR l write back enable
    logic                  ex_o_val;        // Overflow flag
    logic                  ex_z_val;        // zero flag

    `uvm_object_utils_begin(alu_sequence_item)
        `uvm_field_int(instruction,     UVM_ALL_ON)
        `uvm_field_int(program_counter,  UVM_ALL_ON)
        // The operands are stimulus, which the output monitor does not sample: not compared.
        `uvm_field_int(gpr_a,           UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(gpr_b,           UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(gpr_c,           UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(SPR_h,           UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(SPR_l,           UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(ex_c_adr,        UVM_ALL_ON)
        `uvm_field_int(ex_c_dat,        UVM_ALL_ON)
        `uvm_field_int(ex_c_val,        UVM_ALL_ON)
        `uvm_field_int(ex_h_dat,        UVM_ALL_ON)
        `uvm_field_int(ex_h_val,        UVM_ALL_ON)
        `uvm_field_int(ex_l_dat,        UVM_ALL_ON)
        `uvm_field_int(ex_l_val,        UVM_ALL_ON)
        `uvm_field_int(ex_o_val,        UVM_ALL_ON)
        `uvm_field_int(ex_z_val,        UVM_ALL_ON)
    `uvm_object_utils_end

    //---------------------------------------------------------------------------------------------
    // Constraints
    //---------------------------------------------------------------------------------------------
    
    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    // Constructor
    function new(string name = "alu_sequence_item");
        super.new(name);
    endfunction: new

    //---------------------------------------------------------------------------------------------
    // UVM Utility Functions                                            
    //---------------------------------------------------------------------------------------------
    // Always implement do_compare(), do_copy(), do_print(), do_pack(), do_unpack(), do_record() 
    // and convert2string()

    // Description: The do_copy() method is used to copy all the properties of a alu_sequence_item object.
    virtual function void do_copy(uvm_object rhs);
    //---------------------------------------------------------------------------------------------
    // Local Function Variables
    alu_sequence_item item;
    begin
        if(!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        this.instruction    = item.instruction;
        this.program_counter = item.program_counter;
        this.gpr_a          = item.gpr_a;
        this.gpr_b          = item.gpr_b;
        this.gpr_c          = item.gpr_c;
        this.SPR_h          = item.SPR_h;
        this.SPR_l          = item.SPR_l;
        this.ex_c_adr       = item.ex_c_adr;
        this.ex_c_dat       = item.ex_c_dat;
        this.ex_c_val       = item.ex_c_val;
        this.ex_h_dat       = item.ex_h_dat;
        this.ex_h_val       = item.ex_h_val;
        this.ex_l_dat       = item.ex_l_dat;
        this.ex_l_val       = item.ex_l_val;
        this.ex_o_val       = item.ex_o_val;
        this.ex_z_val       = item.ex_z_val;
    end
    endfunction : do_copy
    
    // Description: The do_compare() is used to compare each property of the alu_sequence_item 
    // object. The do_compare() returns 1 if the comparison succeeds, and returns 0 if the 
    // comparison fails.
    virtual function bit do_compare;
    input uvm_object   rhs;
    input uvm_comparer comparer;
    //---------------------------------------------------------------------------------------------
    // Local Function Variables
    alu_sequence_item    item;
    begin
        do_compare = super.do_compare(rhs, comparer);
        if (!$cast(item,rhs)) begin
            `uvm_fatal("COMPARE", "$cast failed...")
            return FAILURE;
        end
        else begin
            do_compare &= comparer.compare_field_int("ex_c_adr", this.ex_c_adr, item.ex_c_adr, $clog2(32));
            do_compare &= comparer.compare_field_int("ex_c_dat", this.ex_c_dat, item.ex_c_dat, 32);
            do_compare &= comparer.compare_field_int("ex_c_val", this.ex_c_val, item.ex_c_val,  1);
            do_compare &= comparer.compare_field_int("ex_h_dat", this.ex_h_dat, item.ex_h_dat, 32);
            do_compare &= comparer.compare_field_int("ex_h_val", this.ex_h_val, item.ex_h_val,  1);
            do_compare &= comparer.compare_field_int("ex_l_dat", this.ex_l_dat, item.ex_l_dat, 32);
            do_compare &= comparer.compare_field_int("ex_l_val", this.ex_l_val, item.ex_l_val,  1);
            do_compare &= comparer.compare_field_int("ex_o_val", this.ex_o_val, item.ex_o_val,  1);
            do_compare &= comparer.compare_field_int("ex_z_val", this.ex_z_val, item.ex_z_val,  1);
        end
    end
    endfunction : do_compare

    virtual function string convert2string();
    //---------------------------------------------------------------------------------------------
    // Local Function Variables
    string returnString;
    begin
        returnString = super.convert2string();
        returnString = {returnString, $sformatf("\n")};
        returnString = {returnString, $sformatf("%s\n", get_full_name())};
        returnString = {returnString, $sformatf(".----------------------------------.\n")};
        casez({instruction[OpCodeSiz + OpCodeLoc - 1:OpCodeLoc], instruction[FunctionCodeSiz + FunctionCodeLoc -1:FunctionCodeLoc]})
            {SPECIAL_OP,  ADD_FUNC}:  returnString = {returnString, $sformatf("|               ADD                |\n")};
            {ADDI_OP,     6'b??????}: returnString = {returnString, $sformatf("|               ADDI               |\n")};
            {ADDIU_OP,    6'b??????}: returnString = {returnString, $sformatf("|               ADDIU              |\n")};
            {ANDI_OP,     6'b??????}: returnString = {returnString, $sformatf("|               ANDI               |\n")};
            {SPECIAL_OP,  ADDU_FUNC}: returnString = {returnString, $sformatf("|               ADDU               |\n")};
            {SPECIAL_OP,  AND_FUNC}:  returnString = {returnString, $sformatf("|               AND                |\n")};
            {SPECIAL2_OP, CLO_FUNC}:  returnString = {returnString, $sformatf("|               CLO                |\n")};
            {SPECIAL2_OP, CLZ_FUNC}:  returnString = {returnString, $sformatf("|               CLZ                |\n")};
            {SPECIAL_OP,  NOR_FUNC}:  returnString = {returnString, $sformatf("|               NOR                |\n")};
            {SPECIAL_OP,  OR_FUNC}:   returnString = {returnString, $sformatf("|               OR                 |\n")};
            {ORI_OP,      6'b??????}: returnString = {returnString, $sformatf("|               ORI                |\n")};
            {SPECIAL_OP,  SLT_FUNC}:  returnString = {returnString, $sformatf("|               SLT                |\n")};
            {SLTI_OP,     6'b??????}: returnString = {returnString, $sformatf("|               SLTI               |\n")};
            {SLTIU_OP,    6'b??????}: returnString = {returnString, $sformatf("|               SLTIU              |\n")};
            {SPECIAL_OP,  SLTU_FUNC}: returnString = {returnString, $sformatf("|               SLTU               |\n")};
            {SPECIAL_OP,  SUB_FUNC}:  returnString = {returnString, $sformatf("|               SUB                |\n")};
            {SPECIAL_OP,  SUBU_FUNC}: returnString = {returnString, $sformatf("|               SUBU               |\n")};
            {SPECIAL_OP,  XOR_FUNC}:  returnString = {returnString, $sformatf("|               XOR                |\n")};
            {XORI_OP,     6'b??????}: returnString = {returnString, $sformatf("|               XORI               |\n")};
        endcase
        returnString = {returnString, $sformatf(".--------------.-------------------.\n")};
        returnString = {returnString, $sformatf("| instruction  |  Program counter  |\n")};
        returnString = {returnString, $sformatf(".--------------+-------------------:\n")};
        returnString = {returnString, $sformatf("|   %08X   |     %08X      |\n", this.instruction, this.program_counter)};
        returnString = {returnString, $sformatf(":----------.---'-------.-----------:\n")};
        returnString = {returnString, $sformatf("| Register |    Pre    |   Post    |\n")};
        returnString = {returnString, $sformatf(":----------+-----------+-----------:\n")};
        returnString = {returnString, $sformatf("| gpr_a    | %08Xh ", this.gpr_a)};
        returnString = {returnString, $sformatf("| %08Xh |\n", this.gpr_a)};
        returnString = {returnString, $sformatf("| gpr_b    | %08Xh ", this.gpr_b)};
        returnString = {returnString, $sformatf("| %08Xh |\n", this.gpr_b)};
        returnString = {returnString, $sformatf("| gpr_c    | %08Xh ", this.gpr_c)};
        returnString = {returnString, $sformatf("| %08Xh |\n", this.gpr_c)};
        returnString = {returnString, $sformatf("| SPR_h    | %08Xh ", this.SPR_h)};
        returnString = {returnString, $sformatf("| %08Xh |\n", this.SPR_h)};
        returnString = {returnString, $sformatf("| SPR_l    | %08Xh ", this.SPR_l)};
        returnString = {returnString, $sformatf("| %08Xh |\n", this.SPR_l)};
        returnString = {returnString, $sformatf(":----------'-------.---'-----------:\n")};
        returnString = {returnString, $sformatf("|    Output    |  Value  | Valid  |\n")};
        returnString = {returnString, $sformatf(":--------------+---------+--------:\n")};
        returnString = {returnString, $sformatf("| ex_c[%02d]     | %08Xh |   %01b    |\n", this.ex_c_adr, this.ex_c_dat, this.ex_c_val)};
        returnString = {returnString, $sformatf("| ex_h         | %08Xh |   %01b    |\n", this.ex_h_dat, this.ex_h_val)};
        returnString = {returnString, $sformatf("| ex_l         | %08Xh |   %01b    |\n", this.ex_l_dat, this.ex_l_val)};
        returnString = {returnString, $sformatf(":--------------'---------'--------:\n")};
        returnString = {returnString, $sformatf("|     OverFlow     |      zero     |\n")};
        returnString = {returnString, $sformatf(":------------------+---------------:\n")};
        returnString = {returnString, $sformatf("|         %01b        |      %01b        |\n", this.ex_o_val, this.ex_z_val)};
        returnString = {returnString, $sformatf("'------------------'---------------'\n")};
        return returnString;
    end
    endfunction : convert2string

    virtual function void do_pack(uvm_packer packer);
    begin
        super.do_pack(packer);
        packer.pack_field_int(instruction,    32);
        packer.pack_field_int(program_counter, 32);
        packer.pack_field_int(gpr_a,          32);
        packer.pack_field_int(gpr_b,          32);
        packer.pack_field_int(gpr_c,          32);
        packer.pack_field_int(SPR_h,          32);
        packer.pack_field_int(SPR_l,          32);
        packer.pack_field_int(ex_c_adr,   $clog2(32));
        packer.pack_field_int(ex_c_dat,   32);
        packer.pack_field_int(ex_c_val,   1);
        packer.pack_field_int(ex_h_dat,   32);
        packer.pack_field_int(ex_h_val,   1);
        packer.pack_field_int(ex_l_dat,   32);
        packer.pack_field_int(ex_l_val,   1);
        packer.pack_field_int(ex_o_val,   1);
        packer.pack_field_int(ex_z_val,   1);
    end
    endfunction : do_pack
    
    virtual function void do_unpack(uvm_packer packer);
    begin
        instruction    = packer.unpack_field_int(32);
        program_counter = packer.unpack_field_int(32);
        gpr_a          = packer.unpack_field_int(32);
        gpr_b          = packer.unpack_field_int(32);
        gpr_c          = packer.unpack_field_int(32);
        SPR_h          = packer.unpack_field_int(32);
        SPR_l          = packer.unpack_field_int(32);
        ex_c_adr       = packer.unpack_field_int($clog2(32));
        ex_c_dat       = packer.unpack_field_int(32);
        ex_c_val       = packer.unpack_field_int(1);
        ex_h_dat       = packer.unpack_field_int(32);
        ex_h_val       = packer.unpack_field_int(1);
        ex_l_dat       = packer.unpack_field_int(32);
        ex_l_val       = packer.unpack_field_int(1);
        ex_o_val       = packer.unpack_field_int(1);
        ex_z_val       = packer.unpack_field_int(1);
    end
    endfunction : do_unpack

    // Description: do_record function is the user-definable hook called by the record function of
    // uvm_object which records the object properties
    virtual function void do_record(uvm_recorder recorder);
        super.do_record(recorder);
        `uvm_record_int("instruction",    instruction, 32, UVM_NORADIX)
        `uvm_record_int("program_counter", instruction, 32, UVM_NORADIX)
        `uvm_record_int("gpr_a",          gpr_a,       32, UVM_NORADIX)
        `uvm_record_int("gpr_b",          gpr_b,       32, UVM_NORADIX)
        `uvm_record_int("gpr_c",          gpr_c,       32, UVM_NORADIX)
        `uvm_record_int("SPR_h",          SPR_h,       32, UVM_NORADIX)
        `uvm_record_int("SPR_l",          SPR_l,       32, UVM_NORADIX)
        `uvm_record_int("ex_c_adr",       ex_c_adr,    $clog2(32), UVM_NORADIX)
        `uvm_record_int("ex_c_dat",       ex_c_dat,    32, UVM_NORADIX)
        `uvm_record_int("ex_c_val",       ex_c_val,     1, UVM_NORADIX)
        `uvm_record_int("ex_h_dat",       ex_h_dat,    32, UVM_NORADIX)
        `uvm_record_int("ex_h_val",       ex_h_val,     1, UVM_NORADIX)
        `uvm_record_int("ex_l_dat",       ex_l_dat,    32, UVM_NORADIX)
        `uvm_record_int("ex_l_val",       ex_l_val,     1, UVM_NORADIX)
        `uvm_record_int("ex_o_val",       ex_o_val,     1, UVM_NORADIX)
        `uvm_record_int("ex_z_val",       ex_z_val,     1, UVM_NORADIX)
    endfunction : do_record

    // sprint() calls do_print() and returns the string.
    // print() calls do_print() and then prints with $display().
    virtual function void do_print(uvm_printer printer);
        printer.m_string = this.convert2string();
    endfunction : do_print

endclass :  alu_sequence_item
`endif // __ALU_SEQUENCEITEM__SVH
