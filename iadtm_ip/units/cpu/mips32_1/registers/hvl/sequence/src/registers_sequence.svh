//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_sequence
// Description:  UVM Sequence for registers verification. Includes
//               sub-sequence files for each verification category.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_SEQUENCE__SVH
    `define __REGISTERS_SEQUENCE__SVH
class registers_sequence extends uvm_sequence #(registers_sequence_item);
    typedef registers_sequence this_type_t;
    `uvm_object_utils(registers_sequence)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;           // Bit-width
    parameter T = 10;           // Number of random iterations per category

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "registers_sequence");
        super.new(name);
    endfunction : new

    task body();
    registers_sequence_item item;
    begin
        // No super.body(): uvm_sequence_base::body() only prints the
        // "Body definition undefined" warning (VER-040).
        item = registers_sequence_item::type_id::create("item");

        `include "registers_sequence_gpr_write_read.svh"
        `include "registers_sequence_hi_lo_write_read.svh"
        `include "registers_sequence_register_zero.svh"
        `include "registers_sequence_byte_select.svh"
        `include "registers_sequence_pipeline.svh"
        `include "registers_sequence_stall_flush.svh"
        `include "registers_sequence_random.svh"
    end
    endtask : body

endclass : registers_sequence
`endif // __REGISTERS_SEQUENCE__SVH
