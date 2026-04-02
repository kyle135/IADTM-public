`ifndef __SHIFTROTATESEQUENCEITEM__SVH
    `define __SHIFTROTATESEQUENCEITEM__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_sequence_item                                       ║
// ║ Description : Sequence item carrying both stimulus (a, shift_direction,     ║
// ║               shift_amount, shift_type) and the DUT result (c).             ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class shift_rotate_sequence_item extends uvm_sequence_item;
    typedef shift_rotate_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] a;
    rand bit        shift_direction;
    rand bit [ 4:0] shift_amount;
    rand bit [ 1:0] shift_type;

    //-------------------------------------------------------------------------
    // DUT Result (filled by monitor)
    //-------------------------------------------------------------------------
    bit [31:0] c;

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    constraint c_valid_type { shift_type inside {2'b00, 2'b01, 2'b10}; }

    `uvm_object_utils_begin(shift_rotate_sequence_item)
        `uvm_field_int(a,               UVM_ALL_ON)
        `uvm_field_int(shift_direction, UVM_ALL_ON)
        `uvm_field_int(shift_amount,    UVM_ALL_ON)
        `uvm_field_int(shift_type,      UVM_ALL_ON)
        `uvm_field_int(c,               UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "shift_rotate_sequence_item");
        super.new(name);
    endfunction : new

endclass : shift_rotate_sequence_item
`endif // __SHIFTROTATESEQUENCEITEM__SVH
