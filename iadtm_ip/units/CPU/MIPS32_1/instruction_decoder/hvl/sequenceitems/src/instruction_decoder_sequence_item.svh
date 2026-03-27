//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_sequence_item
//----------------------------------------------------------------------------- 
`ifndef __INSTRUCTION_DECODER_SEQUENCE_ITEM__SVH
    `define __INSTRUCTION_DECODER_SEQUENCE_ITEM__SVH
import MIPS32_1_hdl_pkg::*;
class instruction_decoder_sequence_item extends uvm_sequence_item;
    typedef instruction_decoder_sequence_item this_type_t;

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
        logic [D-1:0] instruction;
        struct packed {
            logic [5:0] opcode;
            logic [4:0] register_address_a;
            logic [4:0] register_address_b;
            logic [4:0] register_address_c;
            logic [4:0] shift_amount;
            logic [5:0] func_code;
        } instruction_fields;
    } instruction_r_t;

    typedef union packed {                  // Immediate (I-Type) CPU Instruction Format
        logic [D-1:0] instruction;
        struct packed {
            logic [ 5:0] opcode;
            logic [ 4:0] register_address_a;
            logic [ 4:0] register_address_b;
            logic [15:0] immediate;
        } instruction_fields;
    } instruction_i_t;

    typedef union packed {                  // Jump (J-Type) CPU Instruction Format
        logic [D-1:0] instruction;
        struct packed {
            logic [ 5:0] opcode;
            logic [25:0] target_address;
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
    rand instruction_t instruction;
    rand logic         instruction_valid;
    rand logic [A-1:0] program_counter;
    rand logic         rd_stall;
    rand logic         rd_flush;

    //---------------------------------------------------------------------------------------------
    // Output Fields (captured from DUT)
    //---------------------------------------------------------------------------------------------
    logic [D-1:0] id_instruction;
    logic         id_instruction_valid;
    logic [O-1:0] id_a_adr;
    logic [O-1:0] id_b_adr;
    logic [O-1:0] id_c_adr;
    logic [I-1:0] id_immediate;
    logic [A-1:0] id_program_counter;
    logic         id_zero;
    logic         id_jump;
    logic [T-1:0] id_target;
    logic         id_branch;
    logic         id_if_stall;
    logic         id_if_flush;

    `uvm_object_utils_begin(instruction_decoder_sequence_item)
        `uvm_field_int(instruction,        UVM_ALL_ON)
        `uvm_field_int(instruction_valid,   UVM_ALL_ON)
        `uvm_field_int(program_counter,     UVM_ALL_ON)
        `uvm_field_int(rd_stall,           UVM_ALL_ON)
        `uvm_field_int(rd_flush,           UVM_ALL_ON)
        `uvm_field_int(id_instruction,     UVM_ALL_ON)
        `uvm_field_int(id_instruction_valid,UVM_ALL_ON)
        `uvm_field_int(id_a_adr,           UVM_ALL_ON)
        `uvm_field_int(id_b_adr,           UVM_ALL_ON)
        `uvm_field_int(id_c_adr,           UVM_ALL_ON)
        `uvm_field_int(id_immediate,       UVM_ALL_ON)
        `uvm_field_int(id_program_counter,  UVM_ALL_ON)
        `uvm_field_int(id_zero,            UVM_ALL_ON)
        `uvm_field_int(id_jump,            UVM_ALL_ON)
        `uvm_field_int(id_target,          UVM_ALL_ON)
        `uvm_field_int(id_branch,          UVM_ALL_ON)
        `uvm_field_int(id_if_stall,        UVM_ALL_ON)
        `uvm_field_int(id_if_flush,        UVM_ALL_ON)
    `uvm_object_utils_end

    //---------------------------------------------------------------------------------------------
    // Constraints
    //---------------------------------------------------------------------------------------------
    constraint c_valid_instruction {
        instruction_valid == 1'b1;
    }
    constraint c_no_stall_flush {
        soft rd_stall == 1'b0;
        soft rd_flush == 1'b0;
    }

    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    function new(string name = "instruction_decoder_sequence_item");
        super.new(name);
    endfunction : new

    //---------------------------------------------------------------------------------------------
    // UVM Utility Functions
    //---------------------------------------------------------------------------------------------
    virtual function void do_copy(uvm_object rhs);
    instruction_decoder_sequence_item item;
    begin
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        this.instruction        = item.instruction;
        this.instruction_valid   = item.instruction_valid;
        this.program_counter     = item.program_counter;
        this.rd_stall           = item.rd_stall;
        this.rd_flush           = item.rd_flush;
        this.id_instruction     = item.id_instruction;
        this.id_instruction_valid= item.id_instruction_valid;
        this.id_a_adr           = item.id_a_adr;
        this.id_b_adr           = item.id_b_adr;
        this.id_c_adr           = item.id_c_adr;
        this.id_immediate       = item.id_immediate;
        this.id_program_counter  = item.id_program_counter;
        this.id_zero            = item.id_zero;
        this.id_jump            = item.id_jump;
        this.id_target          = item.id_target;
        this.id_branch          = item.id_branch;
        this.id_if_stall        = item.id_if_stall;
        this.id_if_flush        = item.id_if_flush;
    end
    endfunction : do_copy

    virtual function bit do_compare;
    input uvm_object   rhs;
    input uvm_comparer comparer;
    instruction_decoder_sequence_item item;
    begin
        do_compare = super.do_compare(rhs, comparer);
        if (!$cast(item, rhs)) begin
            `uvm_fatal("COMPARE", "$cast failed...")
            return 1'b0;
        end else begin
            do_compare &= comparer.compare_field_int("id_instruction",      this.id_instruction,      item.id_instruction,      D);
            do_compare &= comparer.compare_field_int("id_instruction_valid", this.id_instruction_valid, item.id_instruction_valid, 1);
            do_compare &= comparer.compare_field_int("id_a_adr",            this.id_a_adr,            item.id_a_adr,            O);
            do_compare &= comparer.compare_field_int("id_b_adr",            this.id_b_adr,            item.id_b_adr,            O);
            do_compare &= comparer.compare_field_int("id_c_adr",            this.id_c_adr,            item.id_c_adr,            O);
            do_compare &= comparer.compare_field_int("id_immediate",        this.id_immediate,        item.id_immediate,        I);
            do_compare &= comparer.compare_field_int("id_program_counter",   this.id_program_counter,   item.id_program_counter,   A);
            do_compare &= comparer.compare_field_int("id_zero",             this.id_zero,             item.id_zero,             1);
            do_compare &= comparer.compare_field_int("id_jump",             this.id_jump,             item.id_jump,             1);
            do_compare &= comparer.compare_field_int("id_target",           this.id_target,           item.id_target,           T);
            do_compare &= comparer.compare_field_int("id_branch",           this.id_branch,           item.id_branch,           1);
            do_compare &= comparer.compare_field_int("id_if_stall",         this.id_if_stall,         item.id_if_stall,         1);
            do_compare &= comparer.compare_field_int("id_if_flush",         this.id_if_flush,         item.id_if_flush,         1);
        end
    end
    endfunction : do_compare

    virtual function string convert2string();
    string return_string;
    begin
        return_string = super.convert2string();
        return_string = {return_string, $sformatf("\n")};
        return_string = {return_string, $sformatf("%s\n", get_full_name())};
        return_string = {return_string, $sformatf(".--------------------------------------------------.\n")};
        return_string = {return_string, $sformatf("|          instruction_decoder transaction           |\n")};
        return_string = {return_string, $sformatf(":--------------------------------------------------:\n")};
        return_string = {return_string, $sformatf("| instruction       | %08Xh                     |\n", this.instruction)};
        return_string = {return_string, $sformatf("| instruction_valid  | %01b                            |\n", this.instruction_valid)};
        return_string = {return_string, $sformatf("| program_counter    | %08Xh                     |\n", this.program_counter)};
        return_string = {return_string, $sformatf("| rd_stall          | %01b                            |\n", this.rd_stall)};
        return_string = {return_string, $sformatf("| rd_flush          | %01b                            |\n", this.rd_flush)};
        return_string = {return_string, $sformatf(":--------------------------------------------------:\n")};
        return_string = {return_string, $sformatf("|           Output            |       Value         |\n")};
        return_string = {return_string, $sformatf(":-----------------------------+---------------------:\n")};
        return_string = {return_string, $sformatf("| id_instruction              | %08Xh           |\n", this.id_instruction)};
        return_string = {return_string, $sformatf("| id_instruction_valid         | %01b                   |\n", this.id_instruction_valid)};
        return_string = {return_string, $sformatf("| id_a_adr (rs)               | %02d                  |\n", this.id_a_adr)};
        return_string = {return_string, $sformatf("| id_b_adr (rt)               | %02d                  |\n", this.id_b_adr)};
        return_string = {return_string, $sformatf("| id_c_adr (rd)               | %02d                  |\n", this.id_c_adr)};
        return_string = {return_string, $sformatf("| id_immediate                | %04Xh               |\n", this.id_immediate)};
        return_string = {return_string, $sformatf("| id_program_counter           | %08Xh           |\n", this.id_program_counter)};
        return_string = {return_string, $sformatf("| id_zero                     | %01b                   |\n", this.id_zero)};
        return_string = {return_string, $sformatf("| id_jump                     | %01b                   |\n", this.id_jump)};
        return_string = {return_string, $sformatf("| id_target                   | %07Xh            |\n", this.id_target)};
        return_string = {return_string, $sformatf("| id_branch                   | %01b                   |\n", this.id_branch)};
        return_string = {return_string, $sformatf("| if_stall                    | %01b                   |\n", this.id_if_stall)};
        return_string = {return_string, $sformatf("| if_flush                    | %01b                   |\n", this.id_if_flush)};
        return_string = {return_string, $sformatf("'-----------------------------'---------------------'\n")};
        return return_string;
    end
    endfunction : convert2string

    virtual function void do_pack(uvm_packer packer);
    begin
        super.do_pack(packer);
        packer.pack_field_int(instruction,       D);
        packer.pack_field_int(instruction_valid,   1);
        packer.pack_field_int(program_counter,    A);
        packer.pack_field_int(rd_stall,           1);
        packer.pack_field_int(rd_flush,           1);
        packer.pack_field_int(id_instruction,    D);
        packer.pack_field_int(id_instruction_valid, 1);
        packer.pack_field_int(id_a_adr,          O);
        packer.pack_field_int(id_b_adr,          O);
        packer.pack_field_int(id_c_adr,          O);
        packer.pack_field_int(id_immediate,      I);
        packer.pack_field_int(id_program_counter, A);
        packer.pack_field_int(id_zero,            1);
        packer.pack_field_int(id_jump,            1);
        packer.pack_field_int(id_target,         T);
        packer.pack_field_int(id_branch,          1);
        packer.pack_field_int(id_if_stall,        1);
        packer.pack_field_int(id_if_flush,        1);
    end
    endfunction : do_pack

    virtual function void do_unpack(uvm_packer packer);
    begin
        instruction        = packer.unpack_field_int(D);
        instruction_valid   = packer.unpack_field_int(1);
        program_counter     = packer.unpack_field_int(A);
        rd_stall           = packer.unpack_field_int(1);
        rd_flush           = packer.unpack_field_int(1);
        id_instruction     = packer.unpack_field_int(D);
        id_instruction_valid= packer.unpack_field_int(1);
        id_a_adr           = packer.unpack_field_int(O);
        id_b_adr           = packer.unpack_field_int(O);
        id_c_adr           = packer.unpack_field_int(O);
        id_immediate       = packer.unpack_field_int(I);
        id_program_counter  = packer.unpack_field_int(A);
        id_zero            = packer.unpack_field_int(1);
        id_jump            = packer.unpack_field_int(1);
        id_target          = packer.unpack_field_int(T);
        id_branch          = packer.unpack_field_int(1);
        id_if_stall        = packer.unpack_field_int(1);
        id_if_flush        = packer.unpack_field_int(1);
    end
    endfunction : do_unpack

    virtual function void do_record(uvm_recorder recorder);
        super.do_record(recorder);
        `uvm_record_int("instruction",        instruction,       D,  UVM_NORADIX)
        `uvm_record_int("instruction_valid",   instruction_valid,   1,  UVM_NORADIX)
        `uvm_record_int("program_counter",     program_counter,    A,  UVM_NORADIX)
        `uvm_record_int("rd_stall",           rd_stall,           1,  UVM_NORADIX)
        `uvm_record_int("rd_flush",           rd_flush,           1,  UVM_NORADIX)
        `uvm_record_int("id_instruction",     id_instruction,    D,  UVM_NORADIX)
        `uvm_record_int("id_instruction_valid",id_instruction_valid, 1, UVM_NORADIX)
        `uvm_record_int("id_a_adr",           id_a_adr,          O,  UVM_NORADIX)
        `uvm_record_int("id_b_adr",           id_b_adr,          O,  UVM_NORADIX)
        `uvm_record_int("id_c_adr",           id_c_adr,          O,  UVM_NORADIX)
        `uvm_record_int("id_immediate",       id_immediate,      I,  UVM_NORADIX)
        `uvm_record_int("id_program_counter",  id_program_counter, A,  UVM_NORADIX)
        `uvm_record_int("id_zero",            id_zero,            1,  UVM_NORADIX)
        `uvm_record_int("id_jump",            id_jump,            1,  UVM_NORADIX)
        `uvm_record_int("id_target",          id_target,         T,  UVM_NORADIX)
        `uvm_record_int("id_branch",          id_branch,          1,  UVM_NORADIX)
        `uvm_record_int("id_if_stall",        id_if_stall,        1,  UVM_NORADIX)
        `uvm_record_int("id_if_flush",        id_if_flush,        1,  UVM_NORADIX)
    endfunction : do_record

    virtual function void do_print(uvm_printer printer);
        printer.m_string = this.convert2string();
    endfunction : do_print

endclass : instruction_decoder_sequence_item
`endif // __INSTRUCTION_DECODER_SEQUENCE_ITEM__SVH
