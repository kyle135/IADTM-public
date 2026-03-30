//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_sequence_item
// Description:  UVM Sequence Item for program_counter verification.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_SEQUENCEITEM__SVH
    `define __PROGRAM_COUNTER_SEQUENCEITEM__SVH
import mips32_1_hdl_pkg::*;
class program_counter_sequence_item extends uvm_sequence_item;
    typedef program_counter_sequence_item this_type_t;

    //---------------------------------------------------------------------------------------------
    // Class Parameters
    //---------------------------------------------------------------------------------------------
    parameter integer A = 32;

    //---------------------------------------------------------------------------------------------
    // Rand Input Fields
    //---------------------------------------------------------------------------------------------
    rand logic [A-1:0] instruction;
    rand logic         zero;
    rand logic         jump;
    rand logic         branch;
    rand logic [A-1:0] jump_target;

    //---------------------------------------------------------------------------------------------
    // Output Fields (captured from DUT)
    //---------------------------------------------------------------------------------------------
    logic [A-1:0] pc_out;

    `uvm_object_utils_begin(program_counter_sequence_item)
        `uvm_field_int(instruction, UVM_ALL_ON)
        `uvm_field_int(zero,        UVM_ALL_ON)
        `uvm_field_int(jump,        UVM_ALL_ON)
        `uvm_field_int(branch,      UVM_ALL_ON)
        `uvm_field_int(jump_target,  UVM_ALL_ON)
        `uvm_field_int(pc_out,      UVM_ALL_ON)
    `uvm_object_utils_end

    //---------------------------------------------------------------------------------------------
    // Constraints
    //---------------------------------------------------------------------------------------------
    constraint c_default_no_jump {
        soft jump   == 1'b0;
        soft branch == 1'b0;
        soft zero   == 1'b0;
        soft jump_target == '0;
    }

    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    function new(string name = "program_counter_sequence_item");
        super.new(name);
    endfunction : new

    //---------------------------------------------------------------------------------------------
    // UVM Utility Functions
    //---------------------------------------------------------------------------------------------
    virtual function void do_copy(uvm_object rhs);
    program_counter_sequence_item item;
    begin
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        this.instruction = item.instruction;
        this.zero        = item.zero;
        this.jump        = item.jump;
        this.branch      = item.branch;
        this.jump_target  = item.jump_target;
        this.pc_out      = item.pc_out;
    end
    endfunction : do_copy

    virtual function bit do_compare;
    input uvm_object   rhs;
    input uvm_comparer comparer;
    program_counter_sequence_item item;
    begin
        do_compare = super.do_compare(rhs, comparer);
        if (!$cast(item, rhs)) begin
            `uvm_fatal("COMPARE", "$cast failed...")
            return 1'b0;
        end else begin
            do_compare &= comparer.compare_field_int("pc_out", this.pc_out, item.pc_out, A);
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
        returnString = {returnString, $sformatf("|          program_counter Transaction              |\n")};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("| instruction       | %08Xh                     |\n", this.instruction)};
        returnString = {returnString, $sformatf("| zero              | %01b                            |\n", this.zero)};
        returnString = {returnString, $sformatf("| jump              | %01b                            |\n", this.jump)};
        returnString = {returnString, $sformatf("| branch            | %01b                            |\n", this.branch)};
        returnString = {returnString, $sformatf("| jump_target        | %08Xh                     |\n", this.jump_target)};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("|           Output            |       Value         |\n")};
        returnString = {returnString, $sformatf(":-----------------------------+---------------------:\n")};
        returnString = {returnString, $sformatf("| program_counter              | %08Xh           |\n", this.pc_out)};
        returnString = {returnString, $sformatf("'-----------------------------'---------------------'\n")};
        return returnString;
    end
    endfunction : convert2string

    virtual function void do_pack(uvm_packer packer);
    begin
        super.do_pack(packer);
        packer.pack_field_int(instruction, A);
        packer.pack_field_int(zero,        1);
        packer.pack_field_int(jump,        1);
        packer.pack_field_int(branch,      1);
        packer.pack_field_int(jump_target,  A);
        packer.pack_field_int(pc_out,      A);
    end
    endfunction : do_pack

    virtual function void do_unpack(uvm_packer packer);
    begin
        instruction = packer.unpack_field_int(A);
        zero        = packer.unpack_field_int(1);
        jump        = packer.unpack_field_int(1);
        branch      = packer.unpack_field_int(1);
        jump_target  = packer.unpack_field_int(A);
        pc_out      = packer.unpack_field_int(A);
    end
    endfunction : do_unpack

    virtual function void do_record(uvm_recorder recorder);
        super.do_record(recorder);
        `uvm_record_int("instruction", instruction, A, UVM_NORADIX)
        `uvm_record_int("zero",        zero,        1, UVM_NORADIX)
        `uvm_record_int("jump",        jump,        1, UVM_NORADIX)
        `uvm_record_int("branch",      branch,      1, UVM_NORADIX)
        `uvm_record_int("jump_target",  jump_target,  A, UVM_NORADIX)
        `uvm_record_int("pc_out",      pc_out,      A, UVM_NORADIX)
    endfunction : do_record

    virtual function void do_print(uvm_printer printer);
        printer.m_string = this.convert2string();
    endfunction : do_print

endclass : program_counter_sequence_item
`endif // __PROGRAM_COUNTER_SEQUENCEITEM__SVH
