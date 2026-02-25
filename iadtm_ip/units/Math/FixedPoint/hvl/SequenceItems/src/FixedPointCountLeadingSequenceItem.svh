`ifndef __FIXEDPOINTCOUNTLEADINGSEQUENCEITEM__SVH
    `define __FIXEDPOINTCOUNTLEADINGSEQUENCEITEM__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingSequenceItem                            ║
// ║ Description : Sequence item that carries both stimulus (a) and results      ║
// ║               from FixedPointCountLeadingZeros (c_clz) and                  ║
// ║               FixedPointCountLeadingOnes (c_clo). Stimulus fields are       ║
// ║               randomisable; result fields are filled by the monitor after   ║
// ║               combinational propagation.                                    ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointCountLeadingSequenceItem extends uvm_sequence_item;
    typedef FixedPointCountLeadingSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] a;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor)
    //-------------------------------------------------------------------------
    bit [4:0] c_clz;    // FixedPointCountLeadingZeros result
    bit [4:0] c_clo;    // FixedPointCountLeadingOnes  result

    `uvm_object_utils_begin(FixedPointCountLeadingSequenceItem)
        `uvm_field_int(a,     UVM_ALL_ON)
        `uvm_field_int(c_clz, UVM_ALL_ON)
        `uvm_field_int(c_clo, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "FixedPointCountLeadingSequenceItem");
        super.new(name);
    endfunction : new

endclass : FixedPointCountLeadingSequenceItem
`endif // __FIXEDPOINTCOUNTLEADINGSEQUENCEITEM__SVH
