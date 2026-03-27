//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  InstructionDecoder_SequenceItem
//-----------------------------------------------------------------------------
`ifndef __INSTRUCTIONDECODER_SEQUENCEITEM__SVH
    `define __INSTRUCTIONDECODER_SEQUENCEITEM__SVH
import MIPS32_1_hdl_pkg::*;
class InstructionDecoder_SequenceItem extends uvm_sequence_item;
    typedef InstructionDecoder_SequenceItem this_type_t;

    //---------------------------------------------------------------------------------------------
    // Class Parameters
    //---------------------------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer A = 32;
    parameter integer I = 16;
    parameter integer T = 26;
    parameter integer R = 32;
    parameter integer O = $clog2(R);

    //---------------------------------------------------------------------------------------------
    // Instruction Format Types
    //---------------------------------------------------------------------------------------------
    typedef union packed {                  // Register (R-Type) CPU Instruction Format
        logic [D-1:0] Instruction;
        struct packed {
            logic [5:0] OpCode;
            logic [4:0] RegisterAddress_A;
            logic [4:0] RegisterAddress_B;
            logic [4:0] RegisterAddress_C;
            logic [4:0] ShiftAmount;
            logic [5:0] FuncCode;
        } instruction_fields;
    } instruction_r_t;

    typedef union packed {                  // Immediate (I-Type) CPU Instruction Format
        logic [D-1:0] Instruction;
        struct packed {
            logic [ 5:0] OpCode;
            logic [ 4:0] RegisterAddress_A;
            logic [ 4:0] RegisterAddress_B;
            logic [15:0] Immediate;
        } instruction_fields;
    } instruction_i_t;

    typedef union packed {                  // Jump (J-Type) CPU Instruction Format
        logic [D-1:0] Instruction;
        struct packed {
            logic [ 5:0] OpCode;
            logic [25:0] TargetAddress;
        } instruction_fields;
    } instruction_j_t;

    typedef union packed {
        instruction_r_t r_instruction;
        instruction_i_t i_instruction;
        instruction_j_t j_instruction;
    } instruction_t;

    //---------------------------------------------------------------------------------------------
    // Rand Input Fields
    //---------------------------------------------------------------------------------------------
    rand instruction_t Instruction;
    rand logic         InstructionValid;
    rand logic [A-1:0] ProgramCounter;
    rand logic         rd_Stall;
    rand logic         rd_Flush;

    //---------------------------------------------------------------------------------------------
    // Output Fields (captured from DUT)
    //---------------------------------------------------------------------------------------------
    logic [D-1:0] id_Instruction;
    logic         id_InstructionValid;
    logic [O-1:0] id_a_adr;
    logic [O-1:0] id_b_adr;
    logic [O-1:0] id_c_adr;
    logic [I-1:0] id_Immediate;
    logic [A-1:0] id_ProgramCounter;
    logic         id_Zero;
    logic         id_Jump;
    logic [T-1:0] id_Target;
    logic         id_Branch;
    logic         id_if_Stall;
    logic         id_if_Flush;

    `uvm_object_utils_begin(InstructionDecoder_SequenceItem)
        `uvm_field_int(Instruction,        UVM_ALL_ON)
        `uvm_field_int(InstructionValid,   UVM_ALL_ON)
        `uvm_field_int(ProgramCounter,     UVM_ALL_ON)
        `uvm_field_int(rd_Stall,           UVM_ALL_ON)
        `uvm_field_int(rd_Flush,           UVM_ALL_ON)
        `uvm_field_int(id_Instruction,     UVM_ALL_ON)
        `uvm_field_int(id_InstructionValid,UVM_ALL_ON)
        `uvm_field_int(id_a_adr,           UVM_ALL_ON)
        `uvm_field_int(id_b_adr,           UVM_ALL_ON)
        `uvm_field_int(id_c_adr,           UVM_ALL_ON)
        `uvm_field_int(id_Immediate,       UVM_ALL_ON)
        `uvm_field_int(id_ProgramCounter,  UVM_ALL_ON)
        `uvm_field_int(id_Zero,            UVM_ALL_ON)
        `uvm_field_int(id_Jump,            UVM_ALL_ON)
        `uvm_field_int(id_Target,          UVM_ALL_ON)
        `uvm_field_int(id_Branch,          UVM_ALL_ON)
        `uvm_field_int(id_if_Stall,        UVM_ALL_ON)
        `uvm_field_int(id_if_Flush,        UVM_ALL_ON)
    `uvm_object_utils_end

    //---------------------------------------------------------------------------------------------
    // Constraints
    //---------------------------------------------------------------------------------------------
    constraint c_valid_instruction {
        InstructionValid == 1'b1;
    }
    constraint c_no_stall_flush {
        soft rd_Stall == 1'b0;
        soft rd_Flush == 1'b0;
    }

    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    function new(string name = "InstructionDecoder_SequenceItem");
        super.new(name);
    endfunction : new

    //---------------------------------------------------------------------------------------------
    // UVM Utility Functions
    //---------------------------------------------------------------------------------------------
    virtual function void do_copy(uvm_object rhs);
    InstructionDecoder_SequenceItem item;
    begin
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        this.Instruction        = item.Instruction;
        this.InstructionValid   = item.InstructionValid;
        this.ProgramCounter     = item.ProgramCounter;
        this.rd_Stall           = item.rd_Stall;
        this.rd_Flush           = item.rd_Flush;
        this.id_Instruction     = item.id_Instruction;
        this.id_InstructionValid= item.id_InstructionValid;
        this.id_a_adr           = item.id_a_adr;
        this.id_b_adr           = item.id_b_adr;
        this.id_c_adr           = item.id_c_adr;
        this.id_Immediate       = item.id_Immediate;
        this.id_ProgramCounter  = item.id_ProgramCounter;
        this.id_Zero            = item.id_Zero;
        this.id_Jump            = item.id_Jump;
        this.id_Target          = item.id_Target;
        this.id_Branch          = item.id_Branch;
        this.id_if_Stall        = item.id_if_Stall;
        this.id_if_Flush        = item.id_if_Flush;
    end
    endfunction : do_copy

    virtual function bit do_compare;
    input uvm_object   rhs;
    input uvm_comparer comparer;
    InstructionDecoder_SequenceItem item;
    begin
        do_compare = super.do_compare(rhs, comparer);
        if (!$cast(item, rhs)) begin
            `uvm_fatal("COMPARE", "$cast failed...")
            return 1'b0;
        end else begin
            do_compare &= comparer.compare_field_int("id_Instruction",      this.id_Instruction,      item.id_Instruction,      D);
            do_compare &= comparer.compare_field_int("id_InstructionValid", this.id_InstructionValid, item.id_InstructionValid, 1);
            do_compare &= comparer.compare_field_int("id_a_adr",            this.id_a_adr,            item.id_a_adr,            O);
            do_compare &= comparer.compare_field_int("id_b_adr",            this.id_b_adr,            item.id_b_adr,            O);
            do_compare &= comparer.compare_field_int("id_c_adr",            this.id_c_adr,            item.id_c_adr,            O);
            do_compare &= comparer.compare_field_int("id_Immediate",        this.id_Immediate,        item.id_Immediate,        I);
            do_compare &= comparer.compare_field_int("id_ProgramCounter",   this.id_ProgramCounter,   item.id_ProgramCounter,   A);
            do_compare &= comparer.compare_field_int("id_Zero",             this.id_Zero,             item.id_Zero,             1);
            do_compare &= comparer.compare_field_int("id_Jump",             this.id_Jump,             item.id_Jump,             1);
            do_compare &= comparer.compare_field_int("id_Target",           this.id_Target,           item.id_Target,           T);
            do_compare &= comparer.compare_field_int("id_Branch",           this.id_Branch,           item.id_Branch,           1);
            do_compare &= comparer.compare_field_int("id_if_Stall",         this.id_if_Stall,         item.id_if_Stall,         1);
            do_compare &= comparer.compare_field_int("id_if_Flush",         this.id_if_Flush,         item.id_if_Flush,         1);
        end
    end
    endfunction : do_compare

    virtual function string convert2string();
    string returnString;
    begin
        returnString = super.convert2string();
        returnString = {returnString, $sformatf("\n")};
        returnString = {returnString, $sformatf("%s\n", get_full_name())};
        returnString = {returnString, $sformatf(".--------------------------------------------------.\n")};
        returnString = {returnString, $sformatf("|          InstructionDecoder Transaction           |\n")};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("| Instruction       | %08Xh                     |\n", this.Instruction)};
        returnString = {returnString, $sformatf("| InstructionValid  | %01b                            |\n", this.InstructionValid)};
        returnString = {returnString, $sformatf("| ProgramCounter    | %08Xh                     |\n", this.ProgramCounter)};
        returnString = {returnString, $sformatf("| rd_Stall          | %01b                            |\n", this.rd_Stall)};
        returnString = {returnString, $sformatf("| rd_Flush          | %01b                            |\n", this.rd_Flush)};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("|           Output            |       Value         |\n")};
        returnString = {returnString, $sformatf(":-----------------------------+---------------------:\n")};
        returnString = {returnString, $sformatf("| id_Instruction              | %08Xh           |\n", this.id_Instruction)};
        returnString = {returnString, $sformatf("| id_InstructionValid         | %01b                   |\n", this.id_InstructionValid)};
        returnString = {returnString, $sformatf("| id_a_adr (rs)               | %02d                  |\n", this.id_a_adr)};
        returnString = {returnString, $sformatf("| id_b_adr (rt)               | %02d                  |\n", this.id_b_adr)};
        returnString = {returnString, $sformatf("| id_c_adr (rd)               | %02d                  |\n", this.id_c_adr)};
        returnString = {returnString, $sformatf("| id_Immediate                | %04Xh               |\n", this.id_Immediate)};
        returnString = {returnString, $sformatf("| id_ProgramCounter           | %08Xh           |\n", this.id_ProgramCounter)};
        returnString = {returnString, $sformatf("| id_Zero                     | %01b                   |\n", this.id_Zero)};
        returnString = {returnString, $sformatf("| id_Jump                     | %01b                   |\n", this.id_Jump)};
        returnString = {returnString, $sformatf("| id_Target                   | %07Xh            |\n", this.id_Target)};
        returnString = {returnString, $sformatf("| id_Branch                   | %01b                   |\n", this.id_Branch)};
        returnString = {returnString, $sformatf("| if_Stall                    | %01b                   |\n", this.id_if_Stall)};
        returnString = {returnString, $sformatf("| if_Flush                    | %01b                   |\n", this.id_if_Flush)};
        returnString = {returnString, $sformatf("'-----------------------------'---------------------'\n")};
        return returnString;
    end
    endfunction : convert2string

    virtual function void do_pack(uvm_packer packer);
    begin
        super.do_pack(packer);
        packer.pack_field_int(Instruction,       D);
        packer.pack_field_int(InstructionValid,   1);
        packer.pack_field_int(ProgramCounter,    A);
        packer.pack_field_int(rd_Stall,           1);
        packer.pack_field_int(rd_Flush,           1);
        packer.pack_field_int(id_Instruction,    D);
        packer.pack_field_int(id_InstructionValid, 1);
        packer.pack_field_int(id_a_adr,          O);
        packer.pack_field_int(id_b_adr,          O);
        packer.pack_field_int(id_c_adr,          O);
        packer.pack_field_int(id_Immediate,      I);
        packer.pack_field_int(id_ProgramCounter, A);
        packer.pack_field_int(id_Zero,            1);
        packer.pack_field_int(id_Jump,            1);
        packer.pack_field_int(id_Target,         T);
        packer.pack_field_int(id_Branch,          1);
        packer.pack_field_int(id_if_Stall,        1);
        packer.pack_field_int(id_if_Flush,        1);
    end
    endfunction : do_pack

    virtual function void do_unpack(uvm_packer packer);
    begin
        Instruction        = packer.unpack_field_int(D);
        InstructionValid   = packer.unpack_field_int(1);
        ProgramCounter     = packer.unpack_field_int(A);
        rd_Stall           = packer.unpack_field_int(1);
        rd_Flush           = packer.unpack_field_int(1);
        id_Instruction     = packer.unpack_field_int(D);
        id_InstructionValid= packer.unpack_field_int(1);
        id_a_adr           = packer.unpack_field_int(O);
        id_b_adr           = packer.unpack_field_int(O);
        id_c_adr           = packer.unpack_field_int(O);
        id_Immediate       = packer.unpack_field_int(I);
        id_ProgramCounter  = packer.unpack_field_int(A);
        id_Zero            = packer.unpack_field_int(1);
        id_Jump            = packer.unpack_field_int(1);
        id_Target          = packer.unpack_field_int(T);
        id_Branch          = packer.unpack_field_int(1);
        id_if_Stall        = packer.unpack_field_int(1);
        id_if_Flush        = packer.unpack_field_int(1);
    end
    endfunction : do_unpack

    virtual function void do_record(uvm_recorder recorder);
        super.do_record(recorder);
        `uvm_record_int("Instruction",        Instruction,       D,  UVM_NORADIX)
        `uvm_record_int("InstructionValid",   InstructionValid,   1,  UVM_NORADIX)
        `uvm_record_int("ProgramCounter",     ProgramCounter,    A,  UVM_NORADIX)
        `uvm_record_int("rd_Stall",           rd_Stall,           1,  UVM_NORADIX)
        `uvm_record_int("rd_Flush",           rd_Flush,           1,  UVM_NORADIX)
        `uvm_record_int("id_Instruction",     id_Instruction,    D,  UVM_NORADIX)
        `uvm_record_int("id_InstructionValid",id_InstructionValid, 1, UVM_NORADIX)
        `uvm_record_int("id_a_adr",           id_a_adr,          O,  UVM_NORADIX)
        `uvm_record_int("id_b_adr",           id_b_adr,          O,  UVM_NORADIX)
        `uvm_record_int("id_c_adr",           id_c_adr,          O,  UVM_NORADIX)
        `uvm_record_int("id_Immediate",       id_Immediate,      I,  UVM_NORADIX)
        `uvm_record_int("id_ProgramCounter",  id_ProgramCounter, A,  UVM_NORADIX)
        `uvm_record_int("id_Zero",            id_Zero,            1,  UVM_NORADIX)
        `uvm_record_int("id_Jump",            id_Jump,            1,  UVM_NORADIX)
        `uvm_record_int("id_Target",          id_Target,         T,  UVM_NORADIX)
        `uvm_record_int("id_Branch",          id_Branch,          1,  UVM_NORADIX)
        `uvm_record_int("id_if_Stall",        id_if_Stall,        1,  UVM_NORADIX)
        `uvm_record_int("id_if_Flush",        id_if_Flush,        1,  UVM_NORADIX)
    endfunction : do_record

    virtual function void do_print(uvm_printer printer);
        printer.m_string = this.convert2string();
    endfunction : do_print

endclass : InstructionDecoder_SequenceItem
`endif // __INSTRUCTIONDECODER_SEQUENCEITEM__SVH
