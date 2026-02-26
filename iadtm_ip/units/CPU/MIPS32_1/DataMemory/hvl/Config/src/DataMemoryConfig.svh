`ifndef __DATAMEMORYCONFIG__SVH
    `define __DATAMEMORYCONFIG__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM configuration object for the DataMemory testbench.
//              Stores DUT parameters and test iteration counts.
//-----------------------------------------------------------------------------
class DataMemoryConfig extends uvm_object;
    typedef DataMemoryConfig this_type_t;
    `uvm_object_utils(DataMemoryConfig)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    string       DUT;
    int unsigned A;                    // Address width
    int unsigned D;                    // Data width
    int unsigned num_directed_tests;   // Number of directed test transactions
    int unsigned num_random_tests;     // Number of random test transactions
    int unsigned num_stress_tests;     // Number of stress test transactions
    int unsigned max_ahb_wait_cycles;  // Maximum AHB wait states to insert

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "DataMemoryConfig");
        super.new(name);
        DUT                = "DataMemory";
        A                  = 32;
        D                  = 32;
        num_directed_tests = 50;
        num_random_tests   = 200;
        num_stress_tests   = 100;
        max_ahb_wait_cycles = 3;
    endfunction : new

endclass : DataMemoryConfig
`endif // __DATAMEMORYCONFIG__SVH
