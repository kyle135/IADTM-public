`ifndef __COPROCESSOR_1_SEQUENCEITEM__SVH
    `define __COPROCESSOR_1_SEQUENCEITEM__SVH
//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_sequence_item
// Description:  UVM Sequence Item for coprocessor_1 verification.
//---------------------------------------------------------------------------
import mips32_1_hdl_pkg::*;
class coprocessor_1_sequence_item extends uvm_sequence_item;
    typedef coprocessor_1_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer O = 5;

    //-------------------------------------------------------------------------
    // Rand Input Fields
    //-------------------------------------------------------------------------
    rand logic         cp1_en;
    rand logic         cp1_we;
    rand logic [O-1:0] cp1_addr;
    rand logic [D-1:0] cp1_wdata;
    rand logic         cp1_ctrl_we;
    rand logic [O-1:0] cp1_ctrl_addr;
    rand logic [D-1:0] cp1_ctrl_wdata;

    //-------------------------------------------------------------------------
    // Output Fields (captured from DUT)
    //-------------------------------------------------------------------------
    logic [D-1:0] cp1_rdata;
    logic         cp1_ready;
    logic         cp1_usable;
    logic [D-1:0] cp1_ctrl_rdata;
    logic         cp1_hold;
    logic [7:0]   cp1_fcc;
    logic         cp1_fp_except;

    `uvm_object_utils_begin(coprocessor_1_sequence_item)
        `uvm_field_int(cp1_en,         UVM_ALL_ON)
        `uvm_field_int(cp1_we,         UVM_ALL_ON)
        `uvm_field_int(cp1_addr,       UVM_ALL_ON)
        `uvm_field_int(cp1_wdata,      UVM_ALL_ON)
        `uvm_field_int(cp1_ctrl_we,    UVM_ALL_ON)
        `uvm_field_int(cp1_ctrl_addr,  UVM_ALL_ON)
        `uvm_field_int(cp1_ctrl_wdata, UVM_ALL_ON)
        `uvm_field_int(cp1_rdata,      UVM_ALL_ON)
        `uvm_field_int(cp1_ready,      UVM_ALL_ON)
        `uvm_field_int(cp1_usable,     UVM_ALL_ON)
        `uvm_field_int(cp1_ctrl_rdata, UVM_ALL_ON)
        `uvm_field_int(cp1_hold,       UVM_ALL_ON)
        `uvm_field_int(cp1_fcc,        UVM_ALL_ON)
        `uvm_field_int(cp1_fp_except,  UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    constraint c_default_idle {
        soft cp1_en      == 1'b0;
        soft cp1_we      == 1'b0;
        soft cp1_ctrl_we == 1'b0;
    }

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_sequence_item");
        super.new(name);
    endfunction : new

    virtual function string convert2string();
    string returnString;
    begin
        returnString = super.convert2string();
        returnString = {returnString, $sformatf("\n")};
        returnString = {returnString, $sformatf("%s\n", get_full_name())};
        returnString = {returnString, $sformatf(".--------------------------------------------------.\n")};
        returnString = {returnString, $sformatf("|          coprocessor_1 Transaction               |\n")};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("| cp1_en            | %01b                            |\n", this.cp1_en)};
        returnString = {returnString, $sformatf("| cp1_we            | %01b                            |\n", this.cp1_we)};
        returnString = {returnString, $sformatf("| cp1_addr          | %02d                           |\n", this.cp1_addr)};
        returnString = {returnString, $sformatf("| cp1_wdata         | %08Xh                     |\n", this.cp1_wdata)};
        returnString = {returnString, $sformatf("| cp1_ctrl_we       | %01b                            |\n", this.cp1_ctrl_we)};
        returnString = {returnString, $sformatf("| cp1_ctrl_addr     | %02d                           |\n", this.cp1_ctrl_addr)};
        returnString = {returnString, $sformatf("| cp1_ctrl_wdata    | %08Xh                     |\n", this.cp1_ctrl_wdata)};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("|           Output            |       Value         |\n")};
        returnString = {returnString, $sformatf(":-----------------------------+---------------------:\n")};
        returnString = {returnString, $sformatf("| cp1_rdata         | %08Xh                     |\n", this.cp1_rdata)};
        returnString = {returnString, $sformatf("| cp1_ready         | %01b                            |\n", this.cp1_ready)};
        returnString = {returnString, $sformatf("| cp1_usable        | %01b                            |\n", this.cp1_usable)};
        returnString = {returnString, $sformatf("| cp1_ctrl_rdata    | %08Xh                     |\n", this.cp1_ctrl_rdata)};
        returnString = {returnString, $sformatf("| cp1_hold          | %01b                            |\n", this.cp1_hold)};
        returnString = {returnString, $sformatf("| cp1_fcc           | %02Xh                          |\n", this.cp1_fcc)};
        returnString = {returnString, $sformatf("| cp1_fp_except     | %01b                            |\n", this.cp1_fp_except)};
        returnString = {returnString, $sformatf("'-----------------------------'---------------------'\n")};
        return returnString;
    end
    endfunction : convert2string

endclass : coprocessor_1_sequence_item
`endif // __COPROCESSOR_1_SEQUENCEITEM__SVH
