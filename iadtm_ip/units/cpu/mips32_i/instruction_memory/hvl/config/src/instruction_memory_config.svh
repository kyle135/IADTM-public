`ifndef __INSTRUCTION_MEMORYCONFIG__SVH
    `define __INSTRUCTION_MEMORYCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM configuration object for the instruction_memory testbench.
//              Stores DUT parameters and test iteration counts.
//-----------------------------------------------------------------------------
class instruction_memory_config extends uvm_object;
    typedef instruction_memory_config this_type_t;
    `uvm_object_utils(instruction_memory_config)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string       DUT;
    int unsigned A;                    // Address width
    int unsigned D;                    // Data width (instruction width)
    int unsigned num_directed_tests;   // Number of directed test transactions
    int unsigned num_random_tests;     // Number of random test transactions
    int unsigned num_stress_tests;     // Number of stress test transactions
    int unsigned max_ahb_wait_cycles;  // Maximum AHB wait states to insert

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_memory_config");
        super.new(name);
        DUT                 = "instruction_memory";
        A                   = 32;
        D                   = 32;
        num_directed_tests  = 50;
        num_random_tests    = 200;
        num_stress_tests    = 100;
        max_ahb_wait_cycles = 3;
    endfunction : new

endclass : instruction_memory_config
`endif // __INSTRUCTION_MEMORYCONFIG__SVH
