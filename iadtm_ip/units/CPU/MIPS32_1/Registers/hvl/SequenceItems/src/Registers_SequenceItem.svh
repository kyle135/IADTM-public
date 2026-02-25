//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_SequenceItem
// Description:  UVM Sequence Item for Registers (MIPS32 GPR) verification.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_SEQUENCEITEM__SVH
    `define __REGISTERS_SEQUENCEITEM__SVH
class Registers_SequenceItem extends uvm_sequence_item;
    typedef Registers_SequenceItem this_type_t;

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
    // Rand Input Fields (stimulus driven to DUT)
    //---------------------------------------------------------------------------------------------
    // Pipeline Control
    rand logic         rd_Stall;
    rand logic         rd_Flush;
    // Decoded Instruction Inputs
    rand logic [D-1:0] id_Instruction;
    rand logic         id_InstructionValid;
    rand logic [O-1:0] id_a_adr;
    rand logic [O-1:0] id_b_adr;
    rand logic [O-1:0] id_c_adr;
    rand logic [I-1:0] id_Immediate;
    rand logic [A-1:0] id_ProgramCounter;
    rand logic         id_Zero;
    rand logic         id_Jump;
    rand logic [T-1:0] id_Target;
    rand logic         id_Branch;
    // Write-Back
    rand logic [O-1:0] wb_c_adr;
    rand logic [D-1:0] wb_c_dat;
    rand logic         wb_c_val;
    rand logic [  3:0] wb_c_sel;
    rand logic [D-1:0] wb_h_dat;
    rand logic         wb_h_val;
    rand logic [D-1:0] wb_l_dat;
    rand logic         wb_l_val;

    //---------------------------------------------------------------------------------------------
    // Output Fields (captured from DUT)
    //---------------------------------------------------------------------------------------------
    // Pipeline Control Outputs
    logic         out_id_Stall;
    logic         out_id_Flush;
    // Pipeline Register Outputs
    logic [D-1:0] out_rd_Instruction;
    logic         out_rd_InstructionValid;
    logic [O-1:0] out_rd_a_adr;
    logic [O-1:0] out_rd_b_adr;
    logic [O-1:0] out_rd_c_adr;
    logic [I-1:0] out_rd_Immediate;
    logic [A-1:0] out_rd_ProgramCounter;
    logic         out_rd_Zero;
    logic         out_rd_Jump;
    logic [T-1:0] out_rd_Target;
    logic         out_rd_Branch;
    // Register Read Outputs
    logic [D-1:0] out_rd_a_dat;
    logic [D-1:0] out_rd_b_dat;
    logic [D-1:0] out_rd_c_dat;
    logic [D-1:0] out_rd_h_dat;
    logic [D-1:0] out_rd_l_dat;

    `uvm_object_utils_begin(Registers_SequenceItem)
        // Inputs
        `uvm_field_int(rd_Stall,            UVM_ALL_ON)
        `uvm_field_int(rd_Flush,            UVM_ALL_ON)
        `uvm_field_int(id_Instruction,      UVM_ALL_ON)
        `uvm_field_int(id_InstructionValid, UVM_ALL_ON)
        `uvm_field_int(id_a_adr,            UVM_ALL_ON)
        `uvm_field_int(id_b_adr,            UVM_ALL_ON)
        `uvm_field_int(id_c_adr,            UVM_ALL_ON)
        `uvm_field_int(id_Immediate,        UVM_ALL_ON)
        `uvm_field_int(id_ProgramCounter,   UVM_ALL_ON)
        `uvm_field_int(id_Zero,             UVM_ALL_ON)
        `uvm_field_int(id_Jump,             UVM_ALL_ON)
        `uvm_field_int(id_Target,           UVM_ALL_ON)
        `uvm_field_int(id_Branch,           UVM_ALL_ON)
        `uvm_field_int(wb_c_adr,            UVM_ALL_ON)
        `uvm_field_int(wb_c_dat,            UVM_ALL_ON)
        `uvm_field_int(wb_c_val,            UVM_ALL_ON)
        `uvm_field_int(wb_c_sel,            UVM_ALL_ON)
        `uvm_field_int(wb_h_dat,            UVM_ALL_ON)
        `uvm_field_int(wb_h_val,            UVM_ALL_ON)
        `uvm_field_int(wb_l_dat,            UVM_ALL_ON)
        `uvm_field_int(wb_l_val,            UVM_ALL_ON)
        // Outputs
        `uvm_field_int(out_id_Stall,            UVM_ALL_ON)
        `uvm_field_int(out_id_Flush,            UVM_ALL_ON)
        `uvm_field_int(out_rd_Instruction,      UVM_ALL_ON)
        `uvm_field_int(out_rd_InstructionValid, UVM_ALL_ON)
        `uvm_field_int(out_rd_a_adr,            UVM_ALL_ON)
        `uvm_field_int(out_rd_b_adr,            UVM_ALL_ON)
        `uvm_field_int(out_rd_c_adr,            UVM_ALL_ON)
        `uvm_field_int(out_rd_Immediate,        UVM_ALL_ON)
        `uvm_field_int(out_rd_ProgramCounter,   UVM_ALL_ON)
        `uvm_field_int(out_rd_Zero,             UVM_ALL_ON)
        `uvm_field_int(out_rd_Jump,             UVM_ALL_ON)
        `uvm_field_int(out_rd_Target,           UVM_ALL_ON)
        `uvm_field_int(out_rd_Branch,           UVM_ALL_ON)
        `uvm_field_int(out_rd_a_dat,            UVM_ALL_ON)
        `uvm_field_int(out_rd_b_dat,            UVM_ALL_ON)
        `uvm_field_int(out_rd_c_dat,            UVM_ALL_ON)
        `uvm_field_int(out_rd_h_dat,            UVM_ALL_ON)
        `uvm_field_int(out_rd_l_dat,            UVM_ALL_ON)
    `uvm_object_utils_end

    //---------------------------------------------------------------------------------------------
    // Constraints
    //---------------------------------------------------------------------------------------------
    constraint c_default {
        soft rd_Stall            == 1'b0;
        soft rd_Flush            == 1'b0;
        soft wb_c_val            == 1'b0;
        soft wb_h_val            == 1'b0;
        soft wb_l_val            == 1'b0;
        soft id_InstructionValid == 1'b1;
        soft wb_c_sel            == 4'hF;
    }

    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    function new(string name = "Registers_SequenceItem");
        super.new(name);
    endfunction : new

    //---------------------------------------------------------------------------------------------
    // UVM Utility Functions
    //---------------------------------------------------------------------------------------------
    virtual function void do_copy(uvm_object rhs);
    Registers_SequenceItem item;
    begin
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        // Inputs
        this.rd_Stall            = item.rd_Stall;
        this.rd_Flush            = item.rd_Flush;
        this.id_Instruction      = item.id_Instruction;
        this.id_InstructionValid = item.id_InstructionValid;
        this.id_a_adr            = item.id_a_adr;
        this.id_b_adr            = item.id_b_adr;
        this.id_c_adr            = item.id_c_adr;
        this.id_Immediate        = item.id_Immediate;
        this.id_ProgramCounter   = item.id_ProgramCounter;
        this.id_Zero             = item.id_Zero;
        this.id_Jump             = item.id_Jump;
        this.id_Target           = item.id_Target;
        this.id_Branch           = item.id_Branch;
        this.wb_c_adr            = item.wb_c_adr;
        this.wb_c_dat            = item.wb_c_dat;
        this.wb_c_val            = item.wb_c_val;
        this.wb_c_sel            = item.wb_c_sel;
        this.wb_h_dat            = item.wb_h_dat;
        this.wb_h_val            = item.wb_h_val;
        this.wb_l_dat            = item.wb_l_dat;
        this.wb_l_val            = item.wb_l_val;
        // Outputs
        this.out_id_Stall            = item.out_id_Stall;
        this.out_id_Flush            = item.out_id_Flush;
        this.out_rd_Instruction      = item.out_rd_Instruction;
        this.out_rd_InstructionValid = item.out_rd_InstructionValid;
        this.out_rd_a_adr            = item.out_rd_a_adr;
        this.out_rd_b_adr            = item.out_rd_b_adr;
        this.out_rd_c_adr            = item.out_rd_c_adr;
        this.out_rd_Immediate        = item.out_rd_Immediate;
        this.out_rd_ProgramCounter   = item.out_rd_ProgramCounter;
        this.out_rd_Zero             = item.out_rd_Zero;
        this.out_rd_Jump             = item.out_rd_Jump;
        this.out_rd_Target           = item.out_rd_Target;
        this.out_rd_Branch           = item.out_rd_Branch;
        this.out_rd_a_dat            = item.out_rd_a_dat;
        this.out_rd_b_dat            = item.out_rd_b_dat;
        this.out_rd_c_dat            = item.out_rd_c_dat;
        this.out_rd_h_dat            = item.out_rd_h_dat;
        this.out_rd_l_dat            = item.out_rd_l_dat;
    end
    endfunction : do_copy

    virtual function bit do_compare;
    input uvm_object   rhs;
    input uvm_comparer comparer;
    Registers_SequenceItem item;
    begin
        do_compare = super.do_compare(rhs, comparer);
        if (!$cast(item, rhs)) begin
            `uvm_fatal("COMPARE", "$cast failed...")
            return 1'b0;
        end else begin
            // Compare only output fields
            do_compare &= comparer.compare_field_int("out_id_Stall",            this.out_id_Stall,            item.out_id_Stall,            1);
            do_compare &= comparer.compare_field_int("out_id_Flush",            this.out_id_Flush,            item.out_id_Flush,            1);
            do_compare &= comparer.compare_field_int("out_rd_Instruction",      this.out_rd_Instruction,      item.out_rd_Instruction,      D);
            do_compare &= comparer.compare_field_int("out_rd_InstructionValid", this.out_rd_InstructionValid, item.out_rd_InstructionValid, 1);
            do_compare &= comparer.compare_field_int("out_rd_a_adr",            this.out_rd_a_adr,            item.out_rd_a_adr,            O);
            do_compare &= comparer.compare_field_int("out_rd_b_adr",            this.out_rd_b_adr,            item.out_rd_b_adr,            O);
            do_compare &= comparer.compare_field_int("out_rd_c_adr",            this.out_rd_c_adr,            item.out_rd_c_adr,            O);
            do_compare &= comparer.compare_field_int("out_rd_Immediate",        this.out_rd_Immediate,        item.out_rd_Immediate,        I);
            do_compare &= comparer.compare_field_int("out_rd_ProgramCounter",   this.out_rd_ProgramCounter,   item.out_rd_ProgramCounter,   A);
            do_compare &= comparer.compare_field_int("out_rd_Zero",             this.out_rd_Zero,             item.out_rd_Zero,             1);
            do_compare &= comparer.compare_field_int("out_rd_Jump",             this.out_rd_Jump,             item.out_rd_Jump,             1);
            do_compare &= comparer.compare_field_int("out_rd_Target",           this.out_rd_Target,           item.out_rd_Target,           T);
            do_compare &= comparer.compare_field_int("out_rd_Branch",           this.out_rd_Branch,           item.out_rd_Branch,           1);
            do_compare &= comparer.compare_field_int("out_rd_a_dat",            this.out_rd_a_dat,            item.out_rd_a_dat,            D);
            do_compare &= comparer.compare_field_int("out_rd_b_dat",            this.out_rd_b_dat,            item.out_rd_b_dat,            D);
            do_compare &= comparer.compare_field_int("out_rd_c_dat",            this.out_rd_c_dat,            item.out_rd_c_dat,            D);
            do_compare &= comparer.compare_field_int("out_rd_h_dat",            this.out_rd_h_dat,            item.out_rd_h_dat,            D);
            do_compare &= comparer.compare_field_int("out_rd_l_dat",            this.out_rd_l_dat,            item.out_rd_l_dat,            D);
        end
    end
    endfunction : do_compare

    virtual function string convert2string();
    string returnString;
    begin
        returnString = super.convert2string();
        returnString = {returnString, $sformatf("\n")};
        returnString = {returnString, $sformatf("%s\n", get_full_name())};
        returnString = {returnString, $sformatf(".--------------------------------------------------------------------.\n")};
        returnString = {returnString, $sformatf("|                      Registers Transaction                       |\n")};
        returnString = {returnString, $sformatf(":--------------------------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("|                       INPUTS (Stimulus)                          |\n")};
        returnString = {returnString, $sformatf(":--------------------------------+-----------------------------------:\n")};
        returnString = {returnString, $sformatf("| rd_Stall                       | %01b                               |\n", this.rd_Stall)};
        returnString = {returnString, $sformatf("| rd_Flush                       | %01b                               |\n", this.rd_Flush)};
        returnString = {returnString, $sformatf("| id_Instruction                 | %08Xh                         |\n", this.id_Instruction)};
        returnString = {returnString, $sformatf("| id_InstructionValid            | %01b                               |\n", this.id_InstructionValid)};
        returnString = {returnString, $sformatf("| id_a_adr                       | %02Xh                              |\n", this.id_a_adr)};
        returnString = {returnString, $sformatf("| id_b_adr                       | %02Xh                              |\n", this.id_b_adr)};
        returnString = {returnString, $sformatf("| id_c_adr                       | %02Xh                              |\n", this.id_c_adr)};
        returnString = {returnString, $sformatf("| wb_c_adr / wb_c_dat            | %02Xh / %08Xh                |\n", this.wb_c_adr, this.wb_c_dat)};
        returnString = {returnString, $sformatf("| wb_c_val / wb_c_sel            | %01b   / %01Xh                       |\n", this.wb_c_val, this.wb_c_sel)};
        returnString = {returnString, $sformatf("| wb_h_dat / wb_h_val            | %08Xh / %01b                  |\n", this.wb_h_dat, this.wb_h_val)};
        returnString = {returnString, $sformatf("| wb_l_dat / wb_l_val            | %08Xh / %01b                  |\n", this.wb_l_dat, this.wb_l_val)};
        returnString = {returnString, $sformatf(":--------------------------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("|                       OUTPUTS (Observed)                         |\n")};
        returnString = {returnString, $sformatf(":--------------------------------+-----------------------------------:\n")};
        returnString = {returnString, $sformatf("| out_id_Stall                   | %01b                               |\n", this.out_id_Stall)};
        returnString = {returnString, $sformatf("| out_id_Flush                   | %01b                               |\n", this.out_id_Flush)};
        returnString = {returnString, $sformatf("| out_rd_Instruction             | %08Xh                         |\n", this.out_rd_Instruction)};
        returnString = {returnString, $sformatf("| out_rd_InstructionValid        | %01b                               |\n", this.out_rd_InstructionValid)};
        returnString = {returnString, $sformatf("| out_rd_a_adr                   | %02Xh                              |\n", this.out_rd_a_adr)};
        returnString = {returnString, $sformatf("| out_rd_b_adr                   | %02Xh                              |\n", this.out_rd_b_adr)};
        returnString = {returnString, $sformatf("| out_rd_c_adr                   | %02Xh                              |\n", this.out_rd_c_adr)};
        returnString = {returnString, $sformatf("| out_rd_a_dat                   | %08Xh                         |\n", this.out_rd_a_dat)};
        returnString = {returnString, $sformatf("| out_rd_b_dat                   | %08Xh                         |\n", this.out_rd_b_dat)};
        returnString = {returnString, $sformatf("| out_rd_c_dat                   | %08Xh                         |\n", this.out_rd_c_dat)};
        returnString = {returnString, $sformatf("| out_rd_h_dat                   | %08Xh                         |\n", this.out_rd_h_dat)};
        returnString = {returnString, $sformatf("| out_rd_l_dat                   | %08Xh                         |\n", this.out_rd_l_dat)};
        returnString = {returnString, $sformatf("'--------------------------------------------------------------------'\n")};
        return returnString;
    end
    endfunction : convert2string

    virtual function void do_pack(uvm_packer packer);
    begin
        super.do_pack(packer);
        // Inputs
        packer.pack_field_int(rd_Stall,            1);
        packer.pack_field_int(rd_Flush,            1);
        packer.pack_field_int(id_Instruction,      D);
        packer.pack_field_int(id_InstructionValid, 1);
        packer.pack_field_int(id_a_adr,            O);
        packer.pack_field_int(id_b_adr,            O);
        packer.pack_field_int(id_c_adr,            O);
        packer.pack_field_int(id_Immediate,        I);
        packer.pack_field_int(id_ProgramCounter,   A);
        packer.pack_field_int(id_Zero,             1);
        packer.pack_field_int(id_Jump,             1);
        packer.pack_field_int(id_Target,           T);
        packer.pack_field_int(id_Branch,           1);
        packer.pack_field_int(wb_c_adr,            O);
        packer.pack_field_int(wb_c_dat,            D);
        packer.pack_field_int(wb_c_val,            1);
        packer.pack_field_int(wb_c_sel,            4);
        packer.pack_field_int(wb_h_dat,            D);
        packer.pack_field_int(wb_h_val,            1);
        packer.pack_field_int(wb_l_dat,            D);
        packer.pack_field_int(wb_l_val,            1);
        // Outputs
        packer.pack_field_int(out_id_Stall,            1);
        packer.pack_field_int(out_id_Flush,            1);
        packer.pack_field_int(out_rd_Instruction,      D);
        packer.pack_field_int(out_rd_InstructionValid, 1);
        packer.pack_field_int(out_rd_a_adr,            O);
        packer.pack_field_int(out_rd_b_adr,            O);
        packer.pack_field_int(out_rd_c_adr,            O);
        packer.pack_field_int(out_rd_Immediate,        I);
        packer.pack_field_int(out_rd_ProgramCounter,   A);
        packer.pack_field_int(out_rd_Zero,             1);
        packer.pack_field_int(out_rd_Jump,             1);
        packer.pack_field_int(out_rd_Target,           T);
        packer.pack_field_int(out_rd_Branch,           1);
        packer.pack_field_int(out_rd_a_dat,            D);
        packer.pack_field_int(out_rd_b_dat,            D);
        packer.pack_field_int(out_rd_c_dat,            D);
        packer.pack_field_int(out_rd_h_dat,            D);
        packer.pack_field_int(out_rd_l_dat,            D);
    end
    endfunction : do_pack

    virtual function void do_unpack(uvm_packer packer);
    begin
        rd_Stall            = packer.unpack_field_int(1);
        rd_Flush            = packer.unpack_field_int(1);
        id_Instruction      = packer.unpack_field_int(D);
        id_InstructionValid = packer.unpack_field_int(1);
        id_a_adr            = packer.unpack_field_int(O);
        id_b_adr            = packer.unpack_field_int(O);
        id_c_adr            = packer.unpack_field_int(O);
        id_Immediate        = packer.unpack_field_int(I);
        id_ProgramCounter   = packer.unpack_field_int(A);
        id_Zero             = packer.unpack_field_int(1);
        id_Jump             = packer.unpack_field_int(1);
        id_Target           = packer.unpack_field_int(T);
        id_Branch           = packer.unpack_field_int(1);
        wb_c_adr            = packer.unpack_field_int(O);
        wb_c_dat            = packer.unpack_field_int(D);
        wb_c_val            = packer.unpack_field_int(1);
        wb_c_sel            = packer.unpack_field_int(4);
        wb_h_dat            = packer.unpack_field_int(D);
        wb_h_val            = packer.unpack_field_int(1);
        wb_l_dat            = packer.unpack_field_int(D);
        wb_l_val            = packer.unpack_field_int(1);
        out_id_Stall            = packer.unpack_field_int(1);
        out_id_Flush            = packer.unpack_field_int(1);
        out_rd_Instruction      = packer.unpack_field_int(D);
        out_rd_InstructionValid = packer.unpack_field_int(1);
        out_rd_a_adr            = packer.unpack_field_int(O);
        out_rd_b_adr            = packer.unpack_field_int(O);
        out_rd_c_adr            = packer.unpack_field_int(O);
        out_rd_Immediate        = packer.unpack_field_int(I);
        out_rd_ProgramCounter   = packer.unpack_field_int(A);
        out_rd_Zero             = packer.unpack_field_int(1);
        out_rd_Jump             = packer.unpack_field_int(1);
        out_rd_Target           = packer.unpack_field_int(T);
        out_rd_Branch           = packer.unpack_field_int(1);
        out_rd_a_dat            = packer.unpack_field_int(D);
        out_rd_b_dat            = packer.unpack_field_int(D);
        out_rd_c_dat            = packer.unpack_field_int(D);
        out_rd_h_dat            = packer.unpack_field_int(D);
        out_rd_l_dat            = packer.unpack_field_int(D);
    end
    endfunction : do_unpack

    virtual function void do_record(uvm_recorder recorder);
        super.do_record(recorder);
        `uvm_record_int("rd_Stall",            rd_Stall,            1, UVM_NORADIX)
        `uvm_record_int("rd_Flush",            rd_Flush,            1, UVM_NORADIX)
        `uvm_record_int("id_Instruction",      id_Instruction,      D, UVM_NORADIX)
        `uvm_record_int("id_a_adr",            id_a_adr,            O, UVM_NORADIX)
        `uvm_record_int("id_b_adr",            id_b_adr,            O, UVM_NORADIX)
        `uvm_record_int("id_c_adr",            id_c_adr,            O, UVM_NORADIX)
        `uvm_record_int("wb_c_adr",            wb_c_adr,            O, UVM_NORADIX)
        `uvm_record_int("wb_c_dat",            wb_c_dat,            D, UVM_NORADIX)
        `uvm_record_int("wb_c_val",            wb_c_val,            1, UVM_NORADIX)
        `uvm_record_int("wb_c_sel",            wb_c_sel,            4, UVM_NORADIX)
        `uvm_record_int("out_rd_a_dat",        out_rd_a_dat,        D, UVM_NORADIX)
        `uvm_record_int("out_rd_b_dat",        out_rd_b_dat,        D, UVM_NORADIX)
        `uvm_record_int("out_rd_c_dat",        out_rd_c_dat,        D, UVM_NORADIX)
        `uvm_record_int("out_rd_h_dat",        out_rd_h_dat,        D, UVM_NORADIX)
        `uvm_record_int("out_rd_l_dat",        out_rd_l_dat,        D, UVM_NORADIX)
    endfunction : do_record

    virtual function void do_print(uvm_printer printer);
        printer.m_string = this.convert2string();
    endfunction : do_print

endclass : Registers_SequenceItem
`endif // __REGISTERS_SEQUENCEITEM__SVH
