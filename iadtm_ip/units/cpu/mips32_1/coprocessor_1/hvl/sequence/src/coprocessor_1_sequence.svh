//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_sequence
// Description:  UVM Sequence for coprocessor_1 verification.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_1_SEQUENCE__SVH
    `define __COPROCESSOR_1_SEQUENCE__SVH
class coprocessor_1_sequence extends uvm_sequence #(coprocessor_1_sequence_item);
    typedef coprocessor_1_sequence this_type_t;
    `uvm_object_utils(coprocessor_1_sequence)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_sequence");
        super.new(name);
    endfunction : new

    task body();
    begin
    end
    endtask : body

endclass : coprocessor_1_sequence
`endif // __COPROCESSOR_1_SEQUENCE__SVH
