`ifndef __FIXEDPOINTADDSUBTRACTSEQUENCEITEM__SVH
    `define __FIXEDPOINTADDSUBTRACTSEQUENCEITEM__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointAddSubtractSequenceItem                             ║
// ║ Description : Sequence item carrying both stimulus (subtract, a, b, ci,     ║
// ║               signed_unsigned) and the DUT result (c, co).                  ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointAddSubtractSequenceItem extends uvm_sequence_item;
    typedef FixedPointAddSubtractSequenceItem this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit         subtract;
    rand bit [31:0]  a;
    rand bit [31:0]  b;
    rand bit         ci;
    rand bit         signed_unsigned;

    //-------------------------------------------------------------------------
    // DUT Result (filled by monitor)
    //-------------------------------------------------------------------------
    bit [31:0] c;
    bit        co;

    `uvm_object_utils_begin(FixedPointAddSubtractSequenceItem)
        `uvm_field_int(subtract,        UVM_ALL_ON)
        `uvm_field_int(a,               UVM_ALL_ON)
        `uvm_field_int(b,               UVM_ALL_ON)
        `uvm_field_int(ci,              UVM_ALL_ON)
        `uvm_field_int(signed_unsigned, UVM_ALL_ON)
        `uvm_field_int(c,               UVM_ALL_ON)
        `uvm_field_int(co,              UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "FixedPointAddSubtractSequenceItem");
        super.new(name);
    endfunction : new

endclass : FixedPointAddSubtractSequenceItem
`endif // __FIXEDPOINTADDSUBTRACTSEQUENCEITEM__SVH
