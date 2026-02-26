//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_SequenceItem
// Description:  UVM Sequence Item for ProgramCounter verification.
//-----------------------------------------------------------------------------
`ifndef __PROGRAMCOUNTER_SEQUENCEITEM__SVH
    `define __PROGRAMCOUNTER_SEQUENCEITEM__SVH
import MIPS32_1_hdl_pkg::*;
class ProgramCounter_SequenceItem extends uvm_sequence_item;
    typedef ProgramCounter_SequenceItem this_type_t;

    //---------------------------------------------------------------------------------------------
    // Class Parameters
    //---------------------------------------------------------------------------------------------
    parameter integer A = 32;

    //---------------------------------------------------------------------------------------------
    // Rand Input Fields
    //---------------------------------------------------------------------------------------------
    rand logic [A-1:0] Instruction;
    rand logic         Zero;
    rand logic         Jump;
    rand logic         Branch;
    rand logic [A-1:0] JumpTarget;

    //---------------------------------------------------------------------------------------------
    // Output Fields (captured from DUT)
    //---------------------------------------------------------------------------------------------
    logic [A-1:0] pc_out;

    `uvm_object_utils_begin(ProgramCounter_SequenceItem)
        `uvm_field_int(Instruction, UVM_ALL_ON)
        `uvm_field_int(Zero,        UVM_ALL_ON)
        `uvm_field_int(Jump,        UVM_ALL_ON)
        `uvm_field_int(Branch,      UVM_ALL_ON)
        `uvm_field_int(JumpTarget,  UVM_ALL_ON)
        `uvm_field_int(pc_out,      UVM_ALL_ON)
    `uvm_object_utils_end

    //---------------------------------------------------------------------------------------------
    // Constraints
    //---------------------------------------------------------------------------------------------
    constraint c_default_no_jump {
        soft Jump   == 1'b0;
        soft Branch == 1'b0;
        soft Zero   == 1'b0;
        soft JumpTarget == '0;
    }

    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    function new(string name = "ProgramCounter_SequenceItem");
        super.new(name);
    endfunction : new

    //---------------------------------------------------------------------------------------------
    // UVM Utility Functions
    //---------------------------------------------------------------------------------------------
    virtual function void do_copy(uvm_object rhs);
    ProgramCounter_SequenceItem item;
    begin
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        this.Instruction = item.Instruction;
        this.Zero        = item.Zero;
        this.Jump        = item.Jump;
        this.Branch      = item.Branch;
        this.JumpTarget  = item.JumpTarget;
        this.pc_out      = item.pc_out;
    end
    endfunction : do_copy

    virtual function bit do_compare;
    input uvm_object   rhs;
    input uvm_comparer comparer;
    ProgramCounter_SequenceItem item;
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
        returnString = {returnString, $sformatf("|          ProgramCounter Transaction              |\n")};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("| Instruction       | %08Xh                     |\n", this.Instruction)};
        returnString = {returnString, $sformatf("| Zero              | %01b                            |\n", this.Zero)};
        returnString = {returnString, $sformatf("| Jump              | %01b                            |\n", this.Jump)};
        returnString = {returnString, $sformatf("| Branch            | %01b                            |\n", this.Branch)};
        returnString = {returnString, $sformatf("| JumpTarget        | %08Xh                     |\n", this.JumpTarget)};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("|           Output            |       Value         |\n")};
        returnString = {returnString, $sformatf(":-----------------------------+---------------------:\n")};
        returnString = {returnString, $sformatf("| ProgramCounter              | %08Xh           |\n", this.pc_out)};
        returnString = {returnString, $sformatf("'-----------------------------'---------------------'\n")};
        return returnString;
    end
    endfunction : convert2string

    virtual function void do_pack(uvm_packer packer);
    begin
        super.do_pack(packer);
        packer.pack_field_int(Instruction, A);
        packer.pack_field_int(Zero,        1);
        packer.pack_field_int(Jump,        1);
        packer.pack_field_int(Branch,      1);
        packer.pack_field_int(JumpTarget,  A);
        packer.pack_field_int(pc_out,      A);
    end
    endfunction : do_pack

    virtual function void do_unpack(uvm_packer packer);
    begin
        Instruction = packer.unpack_field_int(A);
        Zero        = packer.unpack_field_int(1);
        Jump        = packer.unpack_field_int(1);
        Branch      = packer.unpack_field_int(1);
        JumpTarget  = packer.unpack_field_int(A);
        pc_out      = packer.unpack_field_int(A);
    end
    endfunction : do_unpack

    virtual function void do_record(uvm_recorder recorder);
        super.do_record(recorder);
        `uvm_record_int("Instruction", Instruction, A, UVM_NORADIX)
        `uvm_record_int("Zero",        Zero,        1, UVM_NORADIX)
        `uvm_record_int("Jump",        Jump,        1, UVM_NORADIX)
        `uvm_record_int("Branch",      Branch,      1, UVM_NORADIX)
        `uvm_record_int("JumpTarget",  JumpTarget,  A, UVM_NORADIX)
        `uvm_record_int("pc_out",      pc_out,      A, UVM_NORADIX)
    endfunction : do_record

    virtual function void do_print(uvm_printer printer);
        printer.m_string = this.convert2string();
    endfunction : do_print

endclass : ProgramCounter_SequenceItem
`endif // __PROGRAMCOUNTER_SEQUENCEITEM__SVH
