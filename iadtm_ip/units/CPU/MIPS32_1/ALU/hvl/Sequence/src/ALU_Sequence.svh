//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM Sequence
// ALU Sequence Class
//-----------------------------------------------------------------------------
`ifndef __ALU_SEQUENCE__SVH
    `define __ALU_SEQUENCE__SVH
class  ALU_Sequence extends uvm_sequence#(ALU_SequenceItem);
    typedef  ALU_Sequence this_type_t;
    `uvm_object_utils(ALU_Sequence)

    //-------------------------------------------------------------------------
    //  Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;           // Bit-width of the ALU inputs/outputs
    parameter T = 10;           // Number of iterations for the sequence
    //-------------------------------------------------------------------------
    //  Class Methods
    //-------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "ALU_Sequence");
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
    ALU_SequenceItem item;
    begin
        super.body();

        item =  ALU_SequenceItem::type_id::create("item"); // Construct the sequence item.

        `include "ALU_Sequence_AddSubtract.svh"
        `include "ALU_Sequence_Logic.svh"
        // [To-Do] I need to fix the algorithm. It should start at 
        // the MSB and if the MSB isn't 0 for CLZ or 1 for CLO_O
        // we return 0. I think I minderstood the algorithm.
        // `include "ALU_Sequence_Count.svh"
        //
        `include "ALU_Sequence_Compare.svh"
        
        
        // `include "ALU_Sequence_MultiplyDivide.svh"
        // `include "ALU_Sequence_Shift.svh"
        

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

 endclass :  ALU_Sequence
`endif // __ALU_SEQUENCE__SVH
