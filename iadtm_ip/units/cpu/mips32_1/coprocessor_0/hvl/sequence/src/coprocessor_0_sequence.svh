//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_sequence.svh
// Description:  Base UVM Sequence for coprocessor_0 verification.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_SEQUENCE__SVH
    `define __COPROCESSOR_0_SEQUENCE__SVH
class coprocessor_0_sequence extends uvm_sequence #(coprocessor_0_sequence_item);
    typedef coprocessor_0_sequence this_type_t;
    `uvm_object_utils(coprocessor_0_sequence)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_sequence");
        super.new(name);
    endfunction : new

    task body();
    begin
    end
    endtask : body

endclass : coprocessor_0_sequence
`endif // __COPROCESSOR_0_SEQUENCE__SVH
