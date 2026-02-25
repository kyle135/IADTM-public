`ifndef __COUNTLEADINGSEQUENCEITEM__SVH
    `define __COUNTLEADINGSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Sequence item that carries both stimulus (a) and results
//              from CountLeadingZeros (c_clz) and CountLeadingOnes (c_clo).
//              Stimulus fields are randomisable; result fields are filled
//              by the monitor after combinational propagation.
//-----------------------------------------------------------------------------
class CountLeadingSequenceItem extends uvm_sequence_item;
    typedef CountLeadingSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] a;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor)
    //-------------------------------------------------------------------------
    bit [4:0] c_clz;    // CountLeadingZeros result
    bit [4:0] c_clo;    // CountLeadingOnes  result

    `uvm_object_utils_begin(CountLeadingSequenceItem)
        `uvm_field_int(a,     UVM_ALL_ON)
        `uvm_field_int(c_clz, UVM_ALL_ON)
        `uvm_field_int(c_clo, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "CountLeadingSequenceItem");
        super.new(name);
    endfunction : new

endclass : CountLeadingSequenceItem
`endif // __COUNTLEADINGSEQUENCEITEM__SVH
