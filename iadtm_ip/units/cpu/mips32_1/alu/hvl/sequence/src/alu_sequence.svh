//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM Sequence
// alu Sequence Class
//-----------------------------------------------------------------------------
`ifndef __ALU_SEQUENCE__SVH
    `define __ALU_SEQUENCE__SVH
class  alu_sequence extends uvm_sequence#(alu_sequence_item);
    typedef  alu_sequence this_type_t;
    `uvm_object_utils(alu_sequence)

    //-------------------------------------------------------------------------
    //  Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;           // Bit-width of the alu inputs/outputs
    parameter T = 10;           // Number of iterations for the sequence
    //-------------------------------------------------------------------------
    //  Class Methods
    //-------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "alu_sequence");
       super.new(name);
    endfunction: new


    // Task: pre_start
    // This task is a user-definable callback that is called before the optional
    // execution of <pre_body>.
    // extern virtual task pre_start();



    // Task: pre_body
    // This task is a user-definable callback that is called before the execution
    // of <body> ~only~ when the sequence is started with <start>.
    // If <start> is called with ~call_pre_post~ set to 0, ~pre_body~ is not called.
    // extern virtual task pre_body();

    // Task: pre_do
    // This task is a user-definable callback task that is called ~on the parent
    // sequence~, if any. The sequence has issued a wait_for_grant() call and after
    // the sequencer has selected this sequence, and before the item is randomized.
    //
    // Although pre_do is a task, consuming simulation cycles may result in unexpected
    // behavior on the driver.
    // extern virtual task pre_do(bit is_item);

    // Function: mid_do
    // This function is a user-definable callback function that is called after the
    // sequence item has been randomized, and just before the item is sent to the
    // driver.
    // extern virtual function void mid_do(uvm_sequence_item this_item);

    // Task: body
    // This is the user-defined task where the main sequence code resides.
    task body();
    // Local Variables for task.
    alu_sequence_item item;
    begin
        super.body();

        item =  alu_sequence_item::type_id::create("item"); // Construct the sequence item.

        `include "alu_sequence_add_subtract.svh"
        `include "alu_sequence_logic.svh"
        `include "alu_sequence_count.svh"
        `include "alu_sequence_compare.svh"
        `include "alu_sequence_multiply_divide.svh"
        `include "alu_sequence_shift.svh"
        `include "alu_sequence_bit_field.svh"
        `include "alu_sequence_move.svh"


    end
    endtask: body

    // Function: post_do
    // This function is a user-definable callback function that is called after the
    // driver has indicated that it has completed the item, using either this
    // item_done or put methods.
    // extern virtual function void post_do(uvm_sequence_item this_item);

    // Task: post_body
    // This task is a user-definable callback task that is called after the execution
    // of <body> ~only~ when the sequence is started with <start>.
    // If <start> is called with ~call_pre_post~ set to 0, ~post_body~ is not called.
    // extern virtual task post_body();

    // Task: post_start
    // This task is a user-definable callback that is called after the optional
    // execution of <post_body>.
    // extern virtual task post_start();

 endclass :  alu_sequence
`endif // __ALU_SEQUENCE__SVH
