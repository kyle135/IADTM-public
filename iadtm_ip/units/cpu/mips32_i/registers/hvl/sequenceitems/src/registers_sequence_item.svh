//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_sequence_item
// Description:  UVM Sequence Item for registers (MIPS32 GPR) verification.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_SEQUENCEITEM__SVH
    `define __REGISTERS_SEQUENCEITEM__SVH
class registers_sequence_item extends uvm_sequence_item;
    typedef registers_sequence_item this_type_t;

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
    rand logic         rd_stall;
    rand logic         rd_flush;
    // Decoded instruction Inputs
    rand logic [D-1:0] id_instruction;
    rand logic         id_instruction_valid;
    rand logic [O-1:0] id_a_adr;
    rand logic [O-1:0] id_b_adr;
    rand logic [O-1:0] id_c_adr;
    rand logic [I-1:0] id_immediate;
    rand logic [A-1:0] id_program_counter;
    rand logic         id_zero;
    rand logic         id_jump;
    rand logic [T-1:0] id_target;
    rand logic         id_branch;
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
    logic         out_id_stall;
    logic         out_id_flush;
    // Pipeline Register Outputs
    logic [D-1:0] out_rd_instruction;
    logic         out_rd_instruction_valid;
    logic [O-1:0] out_rd_a_adr;
    logic [O-1:0] out_rd_b_adr;
    logic [O-1:0] out_rd_c_adr;
    logic [I-1:0] out_rd_immediate;
    logic [A-1:0] out_rd_program_counter;
    logic         out_rd_zero;
    logic         out_rd_jump;
    logic [T-1:0] out_rd_target;
    logic         out_rd_branch;
    // Register Read Outputs
    logic [D-1:0] out_rd_a_dat;
    logic [D-1:0] out_rd_b_dat;
    logic [D-1:0] out_rd_c_dat;
    logic [D-1:0] out_rd_h_dat;
    logic [D-1:0] out_rd_l_dat;

    `uvm_object_utils_begin(registers_sequence_item)
        // Inputs
        `uvm_field_int(rd_stall,            UVM_ALL_ON)
        `uvm_field_int(rd_flush,            UVM_ALL_ON)
        `uvm_field_int(id_instruction,      UVM_ALL_ON)
        `uvm_field_int(id_instruction_valid, UVM_ALL_ON)
        `uvm_field_int(id_a_adr,            UVM_ALL_ON)
        `uvm_field_int(id_b_adr,            UVM_ALL_ON)
        `uvm_field_int(id_c_adr,            UVM_ALL_ON)
        `uvm_field_int(id_immediate,        UVM_ALL_ON)
        `uvm_field_int(id_program_counter,   UVM_ALL_ON)
        `uvm_field_int(id_zero,             UVM_ALL_ON)
        `uvm_field_int(id_jump,             UVM_ALL_ON)
        `uvm_field_int(id_target,           UVM_ALL_ON)
        `uvm_field_int(id_branch,           UVM_ALL_ON)
        `uvm_field_int(wb_c_adr,            UVM_ALL_ON)
        `uvm_field_int(wb_c_dat,            UVM_ALL_ON)
        `uvm_field_int(wb_c_val,            UVM_ALL_ON)
        `uvm_field_int(wb_c_sel,            UVM_ALL_ON)
        `uvm_field_int(wb_h_dat,            UVM_ALL_ON)
        `uvm_field_int(wb_h_val,            UVM_ALL_ON)
        `uvm_field_int(wb_l_dat,            UVM_ALL_ON)
        `uvm_field_int(wb_l_val,            UVM_ALL_ON)
        // Outputs
        `uvm_field_int(out_id_stall,            UVM_ALL_ON)
        `uvm_field_int(out_id_flush,            UVM_ALL_ON)
        `uvm_field_int(out_rd_instruction,      UVM_ALL_ON)
        `uvm_field_int(out_rd_instruction_valid, UVM_ALL_ON)
        `uvm_field_int(out_rd_a_adr,            UVM_ALL_ON)
        `uvm_field_int(out_rd_b_adr,            UVM_ALL_ON)
        `uvm_field_int(out_rd_c_adr,            UVM_ALL_ON)
        `uvm_field_int(out_rd_immediate,        UVM_ALL_ON)
        `uvm_field_int(out_rd_program_counter,   UVM_ALL_ON)
        `uvm_field_int(out_rd_zero,             UVM_ALL_ON)
        `uvm_field_int(out_rd_jump,             UVM_ALL_ON)
        `uvm_field_int(out_rd_target,           UVM_ALL_ON)
        `uvm_field_int(out_rd_branch,           UVM_ALL_ON)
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
        soft rd_stall            == 1'b0;
        soft rd_flush            == 1'b0;
        soft wb_c_val            == 1'b0;
        soft wb_h_val            == 1'b0;
        soft wb_l_val            == 1'b0;
        soft id_instruction_valid == 1'b1;
        soft wb_c_sel            == 4'hF;
    }

    //---------------------------------------------------------------------------------------------
    // Class Methods
    //---------------------------------------------------------------------------------------------
    function new(string name = "registers_sequence_item");
        super.new(name);
    endfunction : new

    //---------------------------------------------------------------------------------------------
    // UVM Utility Functions
    //---------------------------------------------------------------------------------------------
    virtual function void do_copy(uvm_object rhs);
    registers_sequence_item item;
    begin
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        // Inputs
        this.rd_stall            = item.rd_stall;
        this.rd_flush            = item.rd_flush;
        this.id_instruction      = item.id_instruction;
        this.id_instruction_valid = item.id_instruction_valid;
        this.id_a_adr            = item.id_a_adr;
        this.id_b_adr            = item.id_b_adr;
        this.id_c_adr            = item.id_c_adr;
        this.id_immediate        = item.id_immediate;
        this.id_program_counter   = item.id_program_counter;
        this.id_zero             = item.id_zero;
        this.id_jump             = item.id_jump;
        this.id_target           = item.id_target;
        this.id_branch           = item.id_branch;
        this.wb_c_adr            = item.wb_c_adr;
        this.wb_c_dat            = item.wb_c_dat;
        this.wb_c_val            = item.wb_c_val;
        this.wb_c_sel            = item.wb_c_sel;
        this.wb_h_dat            = item.wb_h_dat;
        this.wb_h_val            = item.wb_h_val;
        this.wb_l_dat            = item.wb_l_dat;
        this.wb_l_val            = item.wb_l_val;
        // Outputs
        this.out_id_stall            = item.out_id_stall;
        this.out_id_flush            = item.out_id_flush;
        this.out_rd_instruction      = item.out_rd_instruction;
        this.out_rd_instruction_valid = item.out_rd_instruction_valid;
        this.out_rd_a_adr            = item.out_rd_a_adr;
        this.out_rd_b_adr            = item.out_rd_b_adr;
        this.out_rd_c_adr            = item.out_rd_c_adr;
        this.out_rd_immediate        = item.out_rd_immediate;
        this.out_rd_program_counter   = item.out_rd_program_counter;
        this.out_rd_zero             = item.out_rd_zero;
        this.out_rd_jump             = item.out_rd_jump;
        this.out_rd_target           = item.out_rd_target;
        this.out_rd_branch           = item.out_rd_branch;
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
    registers_sequence_item item;
    begin
        do_compare = super.do_compare(rhs, comparer);
        if (!$cast(item, rhs)) begin
            `uvm_fatal("COMPARE", "$cast failed...")
            return 1'b0;
        end else begin
            // compare only output fields
            do_compare &= comparer.compare_field_int("out_id_stall",            this.out_id_stall,            item.out_id_stall,            1);
            do_compare &= comparer.compare_field_int("out_id_flush",            this.out_id_flush,            item.out_id_flush,            1);
            do_compare &= comparer.compare_field_int("out_rd_instruction",      this.out_rd_instruction,      item.out_rd_instruction,      D);
            do_compare &= comparer.compare_field_int("out_rd_instruction_valid", this.out_rd_instruction_valid, item.out_rd_instruction_valid, 1);
            do_compare &= comparer.compare_field_int("out_rd_a_adr",            this.out_rd_a_adr,            item.out_rd_a_adr,            O);
            do_compare &= comparer.compare_field_int("out_rd_b_adr",            this.out_rd_b_adr,            item.out_rd_b_adr,            O);
            do_compare &= comparer.compare_field_int("out_rd_c_adr",            this.out_rd_c_adr,            item.out_rd_c_adr,            O);
            do_compare &= comparer.compare_field_int("out_rd_immediate",        this.out_rd_immediate,        item.out_rd_immediate,        I);
            do_compare &= comparer.compare_field_int("out_rd_program_counter",   this.out_rd_program_counter,   item.out_rd_program_counter,   A);
            do_compare &= comparer.compare_field_int("out_rd_zero",             this.out_rd_zero,             item.out_rd_zero,             1);
            do_compare &= comparer.compare_field_int("out_rd_jump",             this.out_rd_jump,             item.out_rd_jump,             1);
            do_compare &= comparer.compare_field_int("out_rd_target",           this.out_rd_target,           item.out_rd_target,           T);
            do_compare &= comparer.compare_field_int("out_rd_branch",           this.out_rd_branch,           item.out_rd_branch,           1);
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
        returnString = {returnString, $sformatf("|                      registers Transaction                       |\n")};
        returnString = {returnString, $sformatf(":--------------------------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("|                       INPUTS (Stimulus)                          |\n")};
        returnString = {returnString, $sformatf(":--------------------------------+-----------------------------------:\n")};
        returnString = {returnString, $sformatf("| rd_stall                       | %01b                               |\n", this.rd_stall)};
        returnString = {returnString, $sformatf("| rd_flush                       | %01b                               |\n", this.rd_flush)};
        returnString = {returnString, $sformatf("| id_instruction                 | %08Xh                         |\n", this.id_instruction)};
        returnString = {returnString, $sformatf("| id_instruction_valid            | %01b                               |\n", this.id_instruction_valid)};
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
        returnString = {returnString, $sformatf("| out_id_stall                   | %01b                               |\n", this.out_id_stall)};
        returnString = {returnString, $sformatf("| out_id_flush                   | %01b                               |\n", this.out_id_flush)};
        returnString = {returnString, $sformatf("| out_rd_instruction             | %08Xh                         |\n", this.out_rd_instruction)};
        returnString = {returnString, $sformatf("| out_rd_instruction_valid        | %01b                               |\n", this.out_rd_instruction_valid)};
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
        packer.pack_field_int(rd_stall,            1);
        packer.pack_field_int(rd_flush,            1);
        packer.pack_field_int(id_instruction,      D);
        packer.pack_field_int(id_instruction_valid, 1);
        packer.pack_field_int(id_a_adr,            O);
        packer.pack_field_int(id_b_adr,            O);
        packer.pack_field_int(id_c_adr,            O);
        packer.pack_field_int(id_immediate,        I);
        packer.pack_field_int(id_program_counter,   A);
        packer.pack_field_int(id_zero,             1);
        packer.pack_field_int(id_jump,             1);
        packer.pack_field_int(id_target,           T);
        packer.pack_field_int(id_branch,           1);
        packer.pack_field_int(wb_c_adr,            O);
        packer.pack_field_int(wb_c_dat,            D);
        packer.pack_field_int(wb_c_val,            1);
        packer.pack_field_int(wb_c_sel,            4);
        packer.pack_field_int(wb_h_dat,            D);
        packer.pack_field_int(wb_h_val,            1);
        packer.pack_field_int(wb_l_dat,            D);
        packer.pack_field_int(wb_l_val,            1);
        // Outputs
        packer.pack_field_int(out_id_stall,            1);
        packer.pack_field_int(out_id_flush,            1);
        packer.pack_field_int(out_rd_instruction,      D);
        packer.pack_field_int(out_rd_instruction_valid, 1);
        packer.pack_field_int(out_rd_a_adr,            O);
        packer.pack_field_int(out_rd_b_adr,            O);
        packer.pack_field_int(out_rd_c_adr,            O);
        packer.pack_field_int(out_rd_immediate,        I);
        packer.pack_field_int(out_rd_program_counter,   A);
        packer.pack_field_int(out_rd_zero,             1);
        packer.pack_field_int(out_rd_jump,             1);
        packer.pack_field_int(out_rd_target,           T);
        packer.pack_field_int(out_rd_branch,           1);
        packer.pack_field_int(out_rd_a_dat,            D);
        packer.pack_field_int(out_rd_b_dat,            D);
        packer.pack_field_int(out_rd_c_dat,            D);
        packer.pack_field_int(out_rd_h_dat,            D);
        packer.pack_field_int(out_rd_l_dat,            D);
    end
    endfunction : do_pack

    virtual function void do_unpack(uvm_packer packer);
    begin
        rd_stall            = packer.unpack_field_int(1);
        rd_flush            = packer.unpack_field_int(1);
        id_instruction      = packer.unpack_field_int(D);
        id_instruction_valid = packer.unpack_field_int(1);
        id_a_adr            = packer.unpack_field_int(O);
        id_b_adr            = packer.unpack_field_int(O);
        id_c_adr            = packer.unpack_field_int(O);
        id_immediate        = packer.unpack_field_int(I);
        id_program_counter   = packer.unpack_field_int(A);
        id_zero             = packer.unpack_field_int(1);
        id_jump             = packer.unpack_field_int(1);
        id_target           = packer.unpack_field_int(T);
        id_branch           = packer.unpack_field_int(1);
        wb_c_adr            = packer.unpack_field_int(O);
        wb_c_dat            = packer.unpack_field_int(D);
        wb_c_val            = packer.unpack_field_int(1);
        wb_c_sel            = packer.unpack_field_int(4);
        wb_h_dat            = packer.unpack_field_int(D);
        wb_h_val            = packer.unpack_field_int(1);
        wb_l_dat            = packer.unpack_field_int(D);
        wb_l_val            = packer.unpack_field_int(1);
        out_id_stall            = packer.unpack_field_int(1);
        out_id_flush            = packer.unpack_field_int(1);
        out_rd_instruction      = packer.unpack_field_int(D);
        out_rd_instruction_valid = packer.unpack_field_int(1);
        out_rd_a_adr            = packer.unpack_field_int(O);
        out_rd_b_adr            = packer.unpack_field_int(O);
        out_rd_c_adr            = packer.unpack_field_int(O);
        out_rd_immediate        = packer.unpack_field_int(I);
        out_rd_program_counter   = packer.unpack_field_int(A);
        out_rd_zero             = packer.unpack_field_int(1);
        out_rd_jump             = packer.unpack_field_int(1);
        out_rd_target           = packer.unpack_field_int(T);
        out_rd_branch           = packer.unpack_field_int(1);
        out_rd_a_dat            = packer.unpack_field_int(D);
        out_rd_b_dat            = packer.unpack_field_int(D);
        out_rd_c_dat            = packer.unpack_field_int(D);
        out_rd_h_dat            = packer.unpack_field_int(D);
        out_rd_l_dat            = packer.unpack_field_int(D);
    end
    endfunction : do_unpack

    virtual function void do_record(uvm_recorder recorder);
        super.do_record(recorder);
        `uvm_record_int("rd_stall",            rd_stall,            1, UVM_NORADIX)
        `uvm_record_int("rd_flush",            rd_flush,            1, UVM_NORADIX)
        `uvm_record_int("id_instruction",      id_instruction,      D, UVM_NORADIX)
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

endclass : registers_sequence_item
`endif // __REGISTERS_SEQUENCEITEM__SVH
