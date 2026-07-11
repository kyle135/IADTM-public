//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_sequence_item.svh
// Description:  UVM Sequence Item for coprocessor_0 verification.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_SEQUENCE_ITEM__SVH
    `define __COPROCESSOR_0_SEQUENCE_ITEM__SVH
class coprocessor_0_sequence_item extends uvm_sequence_item;
    typedef coprocessor_0_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    // CP0 cp0_addr width — 8-bit {rd[4:0], sel[2:0]} composite per MIPS32r2.
    parameter integer O = 8;

    //-------------------------------------------------------------------------
    // Rand Input Fields
    //-------------------------------------------------------------------------
    rand logic          cp0_en;
    rand logic          cp0_we;
    rand logic [O-1:0]  cp0_addr;
    rand logic [D-1:0]  cp0_wdata;
    rand logic [  2:0]  cp0_tlbop;

    //-------------------------------------------------------------------------
    // Output Fields (captured from DUT)
    //-------------------------------------------------------------------------
    logic [D-1:0]  cp0_rdata;
    logic          cp0_ready;
    logic          cp0_usable;
    logic          tlb_we;
    logic [  4:0]  tlb_index;
    logic [ 31:0]  tlb_entry_hi;
    logic [ 31:0]  tlb_entry_lo;
    logic [  5:0]  tlb_asid;

    `uvm_object_utils_begin(coprocessor_0_sequence_item)
        `uvm_field_int(cp0_en,       UVM_ALL_ON)
        `uvm_field_int(cp0_we,       UVM_ALL_ON)
        `uvm_field_int(cp0_addr,     UVM_ALL_ON)
        `uvm_field_int(cp0_wdata,    UVM_ALL_ON)
        `uvm_field_int(cp0_tlbop,    UVM_ALL_ON)
        `uvm_field_int(cp0_rdata,    UVM_ALL_ON)
        `uvm_field_int(cp0_ready,    UVM_ALL_ON)
        `uvm_field_int(cp0_usable,   UVM_ALL_ON)
        `uvm_field_int(tlb_we,       UVM_ALL_ON)
        `uvm_field_int(tlb_index,    UVM_ALL_ON)
        `uvm_field_int(tlb_entry_hi, UVM_ALL_ON)
        `uvm_field_int(tlb_entry_lo, UVM_ALL_ON)
        `uvm_field_int(tlb_asid,     UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    constraint c_valid_op {
        soft cp0_en    == 1'b0;
        soft cp0_we    == 1'b0;
        soft cp0_tlbop == 3'b000;
    }

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_sequence_item");
        super.new(name);
    endfunction : new

    virtual function string convert2string();
    string s;
    begin
        s = $sformatf(
            "cp0_en=%0b cp0_we=%0b cp0_addr=%02Xh cp0_wdata=%08Xh cp0_tlbop=%03b | cp0_rdata=%08Xh cp0_ready=%0b cp0_usable=%0b tlb_we=%0b tlb_index=%02Xh tlb_entry_hi=%08Xh tlb_entry_lo=%08Xh tlb_asid=%02Xh",
            cp0_en, cp0_we, cp0_addr, cp0_wdata, cp0_tlbop,
            cp0_rdata, cp0_ready, cp0_usable, tlb_we, tlb_index,
            tlb_entry_hi, tlb_entry_lo, tlb_asid);
        return s;
    end
    endfunction : convert2string

endclass : coprocessor_0_sequence_item
`endif // __COPROCESSOR_0_SEQUENCE_ITEM__SVH
