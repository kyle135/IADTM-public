`ifndef __COUNTLEADINGSEQUENCEITEM__SVH
    `define __COUNTLEADINGSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Sequence item that carries both stimulus (a) and results
//              from count_leading_zeros (c_clz) and count_leading_ones (c_clo).
//              Stimulus fields are randomisable; result fields are filled
//              by the monitor after combinational propagation.
//-----------------------------------------------------------------------------
class count_leading_sequence_item extends uvm_sequence_item;
    typedef count_leading_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] a;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor)
    //-------------------------------------------------------------------------
    bit [5:0] c_clz;    // count_leading_zeros result
    bit [5:0] c_clo;    // count_leading_ones  result

    `uvm_object_utils_begin(count_leading_sequence_item)
        `uvm_field_int(a,     UVM_ALL_ON)
        `uvm_field_int(c_clz, UVM_ALL_ON)
        `uvm_field_int(c_clo, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "count_leading_sequence_item");
        super.new(name);
    endfunction : new

endclass : count_leading_sequence_item
`endif // __COUNTLEADINGSEQUENCEITEM__SVH
